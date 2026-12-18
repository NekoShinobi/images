#!/usr/bin/env bash
# Runs inside a workspace image, as the image's own user: bash run.sh <base|rust|dotnet|qmk>.
# Each check prints "ok" or "FAIL"; the script exits non-zero if any failed. test.sh starts it.
set -uo pipefail

image="${1:?usage: run.sh <base|rust|dotnet|qmk>}"
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
failed=0

check() {
  local name="$1" out
  shift
  if out="$("$@" 2>&1)"; then
    echo "ok    $name"
  else
    echo "FAIL  $name"
    printf '%s\n' "$out" | tail -n 20 | sed 's/^/      /'
    failed=1
  fi
}

# Every image ---------------------------------------------------------------

tools() {
  local tool
  for tool in claude codex multica bun bunx just uv uvx; do
    "$tool" --version > /dev/null || { echo "$tool does not run"; return 1; }
  done
}

owned_by_root() {
  local others
  others="$(find /usr/local/bin /usr/local/lib/codex ! -user root)"
  [ -z "$others" ] || { echo "not owned by root:"; echo "$others"; return 1; }
}

not_root() {
  [ "$(id -u)" != 0 ] || { echo "the image runs as root"; return 1; }
}

# Starts the fake model server, runs one agent against it, and expects the agent to have
# run the command the server asked for: its output comes back in the next request.
agent_runs_a_command() {
  local agent="$1" expect="$2" dir port pid status
  dir="$work/$agent"
  mkdir -p "$dir/home" "$dir/project"
  port=$((20000 + RANDOM % 20000))
  python3 -I "$here/fake_model.py" "$port" "$dir/log" & pid=$!
  sleep 1
  cd "$dir/project" || return 1
  case "$agent" in
    codex)
      CODEX_HOME="$dir/home" FAKE_KEY=test timeout 120 codex exec \
        --skip-git-repo-check --dangerously-bypass-approvals-and-sandbox \
        --enable code_mode --enable code_mode_only -m test-model -c model_provider=fake \
        -c "model_providers.fake={name=\"fake\",base_url=\"http://127.0.0.1:$port/v1\",env_key=\"FAKE_KEY\",wire_api=\"responses\"}" \
        "Run the test command." < /dev/null > "$dir/out" 2>&1
      ;;
    claude)
      HOME="$dir/home" ANTHROPIC_BASE_URL="http://127.0.0.1:$port" ANTHROPIC_API_KEY=test \
        CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 timeout 120 claude -p "Run the test command." \
        --dangerously-skip-permissions < /dev/null > "$dir/out" 2>&1
      ;;
  esac
  status=$?
  cd "$work" || return 1
  kill "$pid" 2> /dev/null
  if grep -q "$expect" "$dir/log" 2> /dev/null; then
    return 0
  fi
  echo "$agent exited $status without running the command. Its output:"
  tail -n 15 "$dir/out"
  return 1
}

# The bun the image ships, proxying a WebSocket through Vite's dev server as the SvelteKit
# projects do. Bun before 1.4.5 dropped the messages, and crashed when the backend refused.
vite_websocket_proxy() {
  local dir="$work/vite" backend=$((20000 + RANDOM % 10000)) vite=$((30000 + RANDOM % 10000))
  local backend_pid vite_pid got failed_vite=""
  cp -R "$here/vite" "$dir"
  cd "$dir" || return 1
  bun install --silent || return 1
  BACKEND_PORT=$backend bun backend.ts & backend_pid=$!
  BACKEND_PORT=$backend bun --bun node_modules/vite/bin/vite.js --host 127.0.0.1 --port "$vite" --strictPort \
    > vite.log 2>&1 & vite_pid=$!
  for _ in $(seq 60); do
    curl -s -o /dev/null "http://127.0.0.1:$vite/" && break
    sleep 0.5
  done
  got="$(bun client.ts "$vite" /api/ok)"
  [ "$got" = "hello|echo:ping" ] || { echo "through the proxy: $got"; failed_vite=1; }
  bun client.ts "$vite" /api/deny > /dev/null
  sleep 1
  curl -s -o /dev/null "http://127.0.0.1:$vite/" || { echo "the dev server died after a refused upgrade:"; tail -n 8 vite.log; failed_vite=1; }
  kill "$vite_pid" "$backend_pid" 2> /dev/null
  cd "$work" || return 1
  [ -z "$failed_vite" ]
}

check "the tools run" tools
check "/usr/local is owned by root" owned_by_root
check "the workspace user is not root" not_root
check "Codex runs a command" agent_runs_a_command codex CODEX_42
check "Claude Code runs a command" agent_runs_a_command claude CLAUDE_42

# Each image's own toolchain ------------------------------------------------

rust_project() {
  local dir="$work/linked" toolchain
  cargo new --quiet --vcs none --name image_test "$dir" || return 1
  cd "$dir" || return 1
  # openssl-sys links the system's libssl through pkg-config, as several projects do.
  cargo add --quiet openssl-sys@0.9 || return 1
  cat > src/main.rs <<'RUST'
fn main() {
    let version = unsafe { openssl_sys::OpenSSL_version_num() };
    assert!(version > 0);
    println!("linked");
}

#[test]
fn runs() {}
RUST
  for toolchain in stable nightly; do
    cargo "+$toolchain" fmt --check || { echo "cargo +$toolchain fmt failed"; return 1; }
    cargo "+$toolchain" clippy --quiet -- -D warnings || { echo "cargo +$toolchain clippy failed"; return 1; }
    cargo "+$toolchain" test --quiet > /dev/null || { echo "cargo +$toolchain test failed"; return 1; }
    [ "$(cargo "+$toolchain" run --quiet)" = linked ] || { echo "cargo +$toolchain run did not link OpenSSL"; return 1; }
  done
  cd "$work" || return 1
}

rust_static() {
  local dir="$work/static"
  cargo new --quiet --vcs none --name static_test "$dir" || return 1
  cd "$dir" || return 1
  cargo +stable build --quiet --target x86_64-unknown-linux-musl || return 1
  grep -qE 'statically linked|not a dynamic' <<< "$(ldd target/x86_64-unknown-linux-musl/debug/static_test 2>&1)" \
    || { echo "the musl build is not static"; return 1; }
}

rust_tools() {
  bacon --version > /dev/null || return 1
  pkg-config --exists dav1d openssl || { echo "dav1d or openssl development files are missing"; return 1; }
  cd "$work/linked" || { echo "needs the crate from the test before"; return 1; }
  cargo audit --quiet > /dev/null || { cargo audit 2>&1 | tail -n 5; return 1; }
}

dotnet_project() {
  dotnet new console --output "$work/hello" > /dev/null || return 1
  [ "$(dotnet run --project "$work/hello")" = "Hello, World!" ]
}

# Projects that still target net9.0, such as a Jellyfin 10.11 plugin, need the .NET 9
# runtimes to run their tests; the SDK alone only builds them.
dotnet9_project() {
  dotnet new console --output "$work/hello9" > /dev/null || return 1
  sed -i 's#<TargetFramework>[^<]*</TargetFramework>#<TargetFramework>net9.0</TargetFramework>#' "$work/hello9/hello9.csproj"
  [ "$(dotnet run --project "$work/hello9" 2>&1)" = "Hello, World!" ] || { echo "a net9.0 app did not run:"; dotnet run --project "$work/hello9" 2>&1 | tail -n 3; return 1; }
  grep -q '^Microsoft.AspNetCore.App 9\.' <<< "$(dotnet --list-runtimes)" || { echo "no ASP.NET Core 9 runtime"; return 1; }
}

# Node.js, which the Jellyfin plugins use to check and test their scripts.
node_tools() {
  local dir="$work/node"
  mkdir -p "$dir"
  npm --version > /dev/null && npx --version > /dev/null || { echo "npm or npx does not run"; return 1; }
  printf "import test from 'node:test';\nimport assert from 'node:assert';\ntest('adds', () => assert.equal(1 + 1, 2));\n" > "$dir/add.test.mjs"
  node --check "$dir/add.test.mjs" || return 1
  node --test "$dir/add.test.mjs" > /dev/null || { echo "node --test failed"; return 1; }
}

case "$image" in
  base)
    check "Vite's WebSocket proxy works on bun" vite_websocket_proxy
    ;;
  rust)
    check "a crate builds, lints and tests on stable and nightly" rust_project
    check "a static musl build" rust_static
    check "bacon, cargo audit and the native libraries" rust_tools
    ;;
  dotnet)
    check "a .NET app builds and runs" dotnet_project
    check "a net9.0 app runs on the .NET 9 runtime" dotnet9_project
    check "Node.js runs its tests" node_tools
    ;;
  qmk)
    check "the QMK CLI runs" qmk --version
    ;;
  *)
    echo "unknown image: $image"
    exit 2
    ;;
esac

rm -rf "$work"
exit "$failed"
