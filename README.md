# images
Several custom docker images for various different use cases.

## Coder workspace images

Built from `coder/Dockerfile` by `docker-bake.hcl`, and published to
`ghcr.io/nekoshinobi/<image>:main` on every push to `main` and once a week.

| Image | Adds to the shared base | For |
| --- | --- | --- |
| `coder-base` | nothing | websites, and anything without a toolchain |
| `coder-rust` | Rust stable and nightly (clippy, rustfmt, rust-analyzer; stable also has the musl target); bacon, cargo-audit; cmake, OpenSSL, dav1d, musl-tools | the Rust projects |
| `coder-dotnet` | .NET 10 SDK, the .NET 9 runtimes for net9.0 projects' tests, Node.js LTS | Jellyfin plugins |
| `coder-qmk` | QMK CLI | keyboard firmware |

Every image starts from Coder's Ubuntu image and ends with the same tools, all
installed for every user in `/usr/local/bin`: Claude Code, Codex, the Multica
CLI, bun, just and uv. Claude Code's self-updater is off; it updates with the
image. Renovate keeps the tool versions current, with one pull request a week,
and takes a release only once it is three days old.

Nothing is installed under `/home/coder`, since the workspace's home volume
covers it. In the Rust image `CARGO_HOME` is `~/.cargo`, so the registry cache
and `cargo install` survive restarts, while the toolchains stay in the image.
Multica also cleans up `target/` there, 12 hours after a task finishes.

Build locally with `docker buildx bake coder`, or one image with
`docker buildx bake coder-rust`.

### Tests

`coder/test` checks a built image from the inside, as its own user, in a few
seconds (the Rust image takes about 15):

- Every tool runs, `/usr/local` belongs to root, and the user isn't root.
- Codex and Claude Code each run a shell command for a model. `fake_model.py`
  stands in for the OpenAI and Anthropic APIs, so no account is needed, and a
  part of Codex that's missing shows up here, as `codex-code-mode-host` once did.
- Base: Vite's dev server proxies a WebSocket on the image's bun, and survives
  a backend that refuses one. Bun before 1.4.5 failed both.
- Rust: a crate that links OpenSSL passes fmt, clippy, its tests and a run on
  stable and on nightly; a musl build is static; bacon, cargo-audit, dav1d.
- .NET: a new console app runs on .NET 10 and on .NET 9, and Node.js runs a
  test. QMK: the CLI runs.

```sh
TAG=test docker buildx bake --load coder-rust
coder/test/test.sh ghcr.io/nekoshinobi/coder-rust:test rust
```

CI runs them on every image for each pull request and before every publish:
nothing is published unless all four pass. Renovate merges its own minor and
patch updates to the images once they pass. Major versions, GitHub Actions and
the Multica CLI still wait for a person; the CLI must match the Multica
server's version.
