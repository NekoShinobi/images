# Builds the Coder workspace images (coder/Dockerfile) in one go, so they share
# the foundation's layers. Locally: `docker buildx bake coder`, or name one
# image, e.g. `docker buildx bake coder-rust`.

# Not REGISTRY: the workflow sets that to plain "ghcr.io" for its other jobs,
# and Bake reads an environment variable of the same name.
variable "IMAGE_PREFIX" {
  default = "ghcr.io/nekoshinobi"
}

variable "TAG" {
  default = "main"
}

# Set to "gha" in GitHub Actions. Each image gets its own cache scope: images
# that share one overwrite each other's cache.
variable "CACHE" {
  default = ""
}

variable "GITHUB_SHA" {
  default = ""
}

target "coder" {
  name       = "coder-${image}"
  matrix     = { image = ["base", "rust", "dotnet", "qmk"] }
  context    = "coder"
  dockerfile = "Dockerfile"
  target     = image
  tags       = ["${IMAGE_PREFIX}/coder-${image}:${TAG}"]
  labels = {
    "org.opencontainers.image.source"   = "https://github.com/NekoShinobi/images"
    "org.opencontainers.image.revision" = GITHUB_SHA
  }
  cache-from = CACHE == "gha" ? ["type=gha,scope=coder-${image}"] : []
  cache-to   = CACHE == "gha" ? ["type=gha,scope=coder-${image},mode=max"] : []
}
