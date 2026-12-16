# images
Several custom docker images for various different use cases.

## Coder workspace images

Built from `coder/Dockerfile` by `docker-bake.hcl`, and published to
`ghcr.io/nekoshinobi/<image>:main` on every push to `main` and once a week.

| Image | Adds to the shared base | For |
| --- | --- | --- |
| `coder-base` | nothing | websites, and anything without a toolchain |
| `coder-rust` | Rust stable and nightly (clippy, rustfmt, rust-analyzer; stable also has the musl target); bacon, cargo-audit; cmake, OpenSSL, dav1d, musl-tools | the Rust projects |
| `coder-dotnet` | .NET 10 SDK | Jellyfin plugins |
| `coder-qmk` | QMK CLI | keyboard firmware |

Every image starts from Coder's Ubuntu image and ends with the same tools, all
installed for every user in `/usr/local/bin`: Claude Code, Codex, the Multica
CLI, bun, just and uv. Claude Code's self-updater is off; it updates with the
image. Renovate keeps the tool versions current, with one pull request a week.

Nothing is installed under `/home/coder`, since the workspace's home volume
covers it. In the Rust image `CARGO_HOME` is `~/.cargo`, so the registry cache
and `cargo install` survive restarts, while the toolchains stay in the image.
Multica also cleans up `target/` there, 12 hours after a task finishes.

Build locally with `docker buildx bake coder`, or one image with
`docker buildx bake coder-rust`.
