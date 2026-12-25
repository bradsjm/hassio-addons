#!/usr/bin/env bash
# Keep the store metadata and packaged Signalbox release in sync.
# A mismatched image or version can install the wrong server.
# Launcher tests bypass Supervisor metadata and image selection.
set -euo pipefail
cd "$(dirname "$0")/.."

require() {
  if ! grep -Fxq -- "$1" "$2"; then
    printf 'Missing %s in %s\n' "$1" "$2" >&2
    exit 1
  fi
}

bash -n run.sh
test -x run.sh
require 'slug: signalbox' config.yaml
require 'docker_api: true' config.yaml
require '  public_url: url' config.yaml
require '  admin_password: password' config.yaml
require '  8080/tcp: 8080' config.yaml
require 'image: "docker.io/bradsjm/addon-signalbox"' config.yaml
version=$(awk -F '"' '/^version:/ {print $2}' config.yaml)
test -n "$version"
require "ARG BUILD_VERSION=$version" Dockerfile
require "  VERSION: $version" ../.github/workflows/addon-signalbox.yml
require 'FROM ghcr.io/bradsjm/signalbox:${BUILD_VERSION} AS upstream' Dockerfile
require 'COPY --from=upstream /signalbox /usr/local/bin/signalbox' Dockerfile
