#!/usr/bin/env bash
# Tests a built workspace image: coder/test/test.sh <image reference> <base|rust|dotnet|qmk>
# For example, after `TAG=test docker buildx bake --load coder-rust`:
#   coder/test/test.sh ghcr.io/nekoshinobi/coder-rust:test rust
set -euo pipefail

ref="${1:?usage: test.sh <image reference> <base|rust|dotnet|qmk>}"
image="${2:?usage: test.sh <image reference> <base|rust|dotnet|qmk>}"
here="$(cd "$(dirname "$0")" && pwd)"

# Copied in rather than mounted, so the image's user can run it whatever the checkout's owner.
container="$(docker create --entrypoint bash "$ref" /tmp/test/run.sh "$image")"
trap 'docker rm -f "$container" > /dev/null' EXIT
docker cp --quiet "$here" "$container:/tmp/test"
docker start --attach "$container"
