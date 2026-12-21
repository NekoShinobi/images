# Coder workspace images, one stage per image. docker-bake.hcl builds them in
# one go, so every image shares the foundation's layers, in the registry and on
# the Docker host.
#
#   foundation  Coder's Ubuntu image plus the apt packages every workspace uses
#   tools       downloads the single-binary tools; never published on its own
#   base        foundation + tools: websites, and anything without a toolchain
#   rust-tools  downloads bacon and cargo-audit, for the rust image only
#   rust        + Rust stable and nightly, and the libraries the Rust projects link
#   dotnet      + the .NET SDK, for the Jellyfin plugins
#   qmk         + the QMK CLI
#
# The tools are the last layer of every image. They change most often, so a new
# Claude Code or Codex replaces that one layer and leaves the toolchains alone.
#
# Everything goes outside /home/coder: the workspace mounts its home volume
# there, which hides whatever the image put in it.

FROM codercom/enterprise-base:ubuntu AS foundation

USER root

# Claude Code would otherwise install a second copy of itself into each home.
# Rebuilding the image is how it updates.
ENV DISABLE_AUTOUPDATER=1

RUN apt-get update \
    && apt-get install --yes --no-install-recommends \
        fastfetch \
        gpg-agent \
        ripgrep \
    && rm -rf /var/lib/apt/lists/*

USER coder


FROM foundation AS tools

USER root

# /out mirrors /usr/local, where each image copies it.
WORKDIR /out/bin

# Every version is pinned, so a build is repeatable. Renovate opens a pull
# request for each release (see renovate.json); merging it rebuilds the images.

COPY --from=ghcr.io/astral-sh/uv:0.13.17 /uv /uvx ./

# renovate: datasource=github-releases depName=casey/just
ARG JUST_VERSION=1.59.0
RUN set -eux; \
    file="just-${JUST_VERSION}-x86_64-unknown-linux-musl.tar.gz"; \
    url="https://github.com/casey/just/releases/download/${JUST_VERSION}"; \
    curl -fsSLO "$url/$file"; \
    curl -fsSL "$url/SHA256SUMS" | grep " $file\$" | sha256sum -c -; \
    tar --no-same-owner -xzf "$file" just; \
    rm "$file"

# renovate: datasource=github-releases depName=oven-sh/bun extractVersion=^bun-v(?<version>.+)$
ARG BUN_VERSION=1.4.5
RUN set -eux; \
    url="https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}"; \
    curl -fsSLO "$url/bun-linux-x64.zip"; \
    curl -fsSL "$url/SHASUMS256.txt" | grep " bun-linux-x64.zip\$" | sha256sum -c -; \
    unzip -j bun-linux-x64.zip bun-linux-x64/bun; \
    ln -s bun bunx; \
    rm bun-linux-x64.zip

# Match the version the Multica server runs.
# renovate: datasource=github-releases depName=multica-ai/multica extractVersion=^v(?<version>.+)$
ARG MULTICA_VERSION=0.14.3
RUN set -eux; \
    file="multica-cli-${MULTICA_VERSION}-linux-amd64.tar.gz"; \
    url="https://github.com/multica-ai/multica/releases/download/v${MULTICA_VERSION}"; \
    curl -fsSLO "$url/$file"; \
    curl -fsSL "$url/checksums.txt" | grep " $file\$" | sha256sum -c -; \
    tar --no-same-owner -xzf "$file" multica; \
    rm "$file"

# The whole package, not only the codex binary: Codex runs commands through
# codex-code-mode-host, which it looks for beside itself.
# renovate: datasource=github-releases depName=openai/codex extractVersion=^rust-v(?<version>.+)$
ARG CODEX_VERSION=0.179.0
RUN set -eux; \
    file="codex-package-x86_64-unknown-linux-musl.tar.gz"; \
    url="https://github.com/openai/codex/releases/download/rust-v${CODEX_VERSION}"; \
    curl -fsSLO "$url/$file"; \
    curl -fsSL "$url/codex-package_SHA256SUMS" | grep " $file\$" | sha256sum -c -; \
    mkdir -p ../lib/codex; \
    tar --no-same-owner -xzf "$file" -C ../lib/codex; \
    ln -s ../lib/codex/bin/codex codex; \
    test -x ../lib/codex/bin/codex-code-mode-host; \
    rm "$file"

# The binary Claude Code's own installer downloads, checked against the
# checksum in that release's manifest.
# renovate: datasource=npm depName=@anthropic-ai/claude-code
ARG CLAUDE_CODE_VERSION=2.1.352
RUN set -eux; \
    url="https://downloads.claude.ai/claude-code-releases/${CLAUDE_CODE_VERSION}"; \
    sum="$(curl -fsSL "$url/manifest.json" | jq -r '.platforms["linux-x64"].checksum')"; \
    curl -fsSL -o claude "$url/linux-x64/claude"; \
    echo "$sum  claude" | sha256sum -c -; \
    chmod 755 claude


FROM foundation AS base

COPY --from=tools /out/ /usr/local/


FROM foundation AS rust-tools

USER root

WORKDIR /out/bin

# `just dev` runs the API through bacon in nearly every Rust project.
# renovate: datasource=github-releases depName=Canop/bacon extractVersion=^v(?<version>.+)$
ARG BACON_VERSION=3.27.0
RUN set -eux; \
    name="bacon-v${BACON_VERSION}-x86_64-unknown-linux-musl"; \
    url="https://github.com/Canop/bacon/releases/download/v${BACON_VERSION}"; \
    curl -fsSLO "$url/$name.tar.gz"; \
    curl -fsSL "$url/sha256sums" | grep " $name.tar.gz\$" | sha256sum -c -; \
    tar --no-same-owner --strip-components=1 -xzf "$name.tar.gz" "$name/bacon"; \
    rm "$name.tar.gz"

# For `just deps-audit`. This project publishes no checksums.
# renovate: datasource=github-releases depName=rustsec/rustsec extractVersion=^cargo-audit/v(?<version>.+)$
ARG CARGO_AUDIT_VERSION=0.23.0
RUN set -eux; \
    name="cargo-audit-x86_64-unknown-linux-musl-v${CARGO_AUDIT_VERSION}"; \
    url="https://github.com/rustsec/rustsec/releases/download/cargo-audit/v${CARGO_AUDIT_VERSION}"; \
    curl -fsSLO "$url/$name.tgz"; \
    tar --no-same-owner --strip-components=1 -xzf "$name.tgz" "$name/cargo-audit"; \
    rm "$name.tgz"


FROM foundation AS rust

USER root

# cmake and libssl-dev for the usual -sys crates, libdav1d-dev for AVIF in
# ichiran, and musl-tools for the projects that also build a static binary.
RUN apt-get update \
    && apt-get install --yes --no-install-recommends \
        cmake \
        libdav1d-dev \
        libssl-dev \
        musl-tools \
        pkg-config \
    && rm -rf /var/lib/apt/lists/*

# The toolchains live in /opt, owned by coder so rustup can still add something
# a project asks for. Cargo's registry cache and `cargo install` go to ~/.cargo,
# which is on the home volume and survives a restart.
ENV RUSTUP_HOME=/opt/rustup \
    CARGO_HOME=/home/coder/.cargo \
    PATH=/home/coder/.cargo/bin:/opt/cargo/bin:$PATH

# Multica gives each issue its own checkout, so its own target/, which runs to
# gigabytes. This has Multica delete it 12 hours after the task, as it already
# does the first three; the setting replaces its default list.
ENV MULTICA_GC_ARTIFACT_PATTERNS=node_modules,.next,.turbo,target

# Every project pins the stable or nightly channel, so the image carries both,
# with the same components: a project on nightly also runs clippy and rustfmt.
# Renovate bumps this with each Rust release, which rebuilds the layer with the
# stable and nightly of that day.
# renovate: datasource=docker depName=rust
ARG RUST_RELEASE=1.100
RUN set -eux; \
    echo "Installing Rust ${RUST_RELEASE}"; \
    export CARGO_HOME=/opt/cargo; \
    components=clippy,rustfmt,rust-analyzer; \
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
        | sh -s -- -y --no-modify-path --profile minimal \
            --default-toolchain stable \
            --component "$components" \
            --target x86_64-unknown-linux-musl; \
    /opt/cargo/bin/rustup toolchain install nightly --profile minimal \
        --component "$components"; \
    rm -rf /opt/rustup/downloads/* /opt/rustup/tmp/*; \
    chown -R coder:coder /opt/rustup /opt/cargo

COPY --from=rust-tools /out/ /usr/local/
COPY --from=tools /out/ /usr/local/

USER coder


FROM foundation AS node-tools

USER root

WORKDIR /out

# Node.js for the .NET image: the Jellyfin plugins check and test their scripts
# with it. /out mirrors /usr/local, like the tools stage.
# renovate: datasource=node-version depName=node
ARG NODE_VERSION=26.15.1
RUN set -eux; \
    file="node-v${NODE_VERSION}-linux-x64.tar.xz"; \
    url="https://nodejs.org/dist/v${NODE_VERSION}"; \
    curl -fsSLO "$url/$file"; \
    curl -fsSL "$url/SHASUMS256.txt" | grep " $file\$" | sha256sum -c -; \
    tar --no-same-owner --strip-components=1 -xJf "$file"; \
    mv CHANGELOG.md README.md LICENSE share/doc/node/; \
    rm "$file"


FROM foundation AS dotnet

USER root

ENV DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1

# Ubuntu's own build of the SDK. It still builds net9.0 projects, fetching that
# targeting pack from NuGet.
RUN apt-get update \
    && apt-get install --yes --no-install-recommends dotnet-sdk-10.0 \
    && rm -rf /var/lib/apt/lists/*

# The .NET 9 runtimes as well, which projects that still target net9.0 need to
# run their tests (a Jellyfin 10.11 plugin, say). Ubuntu 26.04 doesn't package
# them, so they come from Microsoft's release, checked against the hash in its
# release metadata, and go beside the SDK. The ASP.NET Core download includes
# the base runtime.
# renovate: datasource=dotnet-version depName=dotnet-runtime
ARG DOTNET9_RUNTIME_VERSION=9.0.23
RUN set -eux; \
    meta="https://builds.dotnet.microsoft.com/dotnet/release-metadata/9.0/releases.json"; \
    file="$(curl -fsSL "$meta" | jq -c --arg v "$DOTNET9_RUNTIME_VERSION" \
        '.releases[] | select(."release-version" == $v) | ."aspnetcore-runtime".files[] | select(.name == "aspnetcore-runtime-linux-x64.tar.gz")')"; \
    curl -fsSL -o runtime.tar.gz "$(echo "$file" | jq -r .url)"; \
    echo "$(echo "$file" | jq -r .hash)  runtime.tar.gz" | sha512sum -c -; \
    mkdir runtime; \
    tar --no-same-owner -xzf runtime.tar.gz -C runtime; \
    cp -a runtime/shared/. /usr/lib/dotnet/shared/; \
    rm -r runtime runtime.tar.gz; \
    dotnet --list-runtimes | grep "^Microsoft.AspNetCore.App ${DOTNET9_RUNTIME_VERSION} "

COPY --from=node-tools /out/ /usr/local/
COPY --from=tools /out/ /usr/local/

USER coder


FROM foundation AS qmk

USER root

# Installed for every user, on the system Python: a Python that uv downloaded
# would land in root's home, which coder cannot read.
RUN --mount=type=bind,from=tools,source=/out/bin/uv,target=/usr/local/bin/uv \
    UV_TOOL_DIR=/opt/uv-tools UV_TOOL_BIN_DIR=/usr/local/bin \
    UV_PYTHON_PREFERENCE=only-system UV_NO_CACHE=1 \
    uv tool install qmk

COPY --from=tools /out/ /usr/local/

USER coder
