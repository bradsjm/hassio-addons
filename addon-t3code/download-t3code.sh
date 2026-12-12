#!/bin/bash
# ==============================================================================
# Download a T3 Code release runtime, verify it, and install it.
# Usage: download-t3code.sh <version> <build_arch> <install_root>
# The runtime is installed in <install_root>/<version>.
# ==============================================================================

set -euo pipefail

# Base address of the T3 Code GitHub release assets.
readonly release_base_url="https://github.com/pingdotgg/t3code/releases/download"

# Print an error to stderr and stop.
fail() {
  echo "ERROR: $*" >&2
  exit 1
}

# Print the T3 Code release architecture name for a Home Assistant architecture.
release_arch_for() {
  case "$1" in
    amd64) echo "x64" ;;
    aarch64) echo "arm64" ;;
    *) fail "Unsupported architecture: $1 (supported: amd64, aarch64)" ;;
  esac
}

# Download one release file with retries.
download() {
  # Address of the file to download.
  local download_url=$1
  # Path that receives the file.
  local output_path=$2

  curl --fail --location --silent --show-error \
    --retry 3 --retry-all-errors --retry-delay 2 --connect-timeout 20 \
    --output "${output_path}" "${download_url}" \
    || fail "Download failed: ${download_url}"
}

main() {
  [[ $# -eq 3 ]] || fail "Usage: $0 <version> <build_arch> <install_root>"

  # T3 Code release version, without the leading "v".
  local version=$1
  # Home Assistant architecture name.
  local build_arch=$2
  # Directory that holds one runtime directory for each version.
  local install_root=$3

  # Release architecture name used in the archive file name.
  local release_arch
  release_arch=$(release_arch_for "${build_arch}")
  # File name of the release archive.
  local archive="t3-${version}-linux-${release_arch}.tar.gz"
  # Directory that receives this runtime.
  local runtime_dir="${install_root}/${version}"
  # Temporary download directory, removed on exit.
  local work_dir
  work_dir=$(mktemp -d)
  # shellcheck disable=SC2064
  trap "rm -rf '${work_dir}'" EXIT

  echo "Downloading T3 Code ${version} for ${build_arch} (${archive})"
  download "${release_base_url}/v${version}/SHA256SUMS" "${work_dir}/SHA256SUMS"
  download "${release_base_url}/v${version}/${archive}" "${work_dir}/${archive}"

  # The published checksum line for this archive.
  local checksum_line
  checksum_line=$(awk -v archive="${archive}" '$2 == archive || $2 == "*" archive' "${work_dir}/SHA256SUMS")
  [[ -n "${checksum_line}" ]] || fail "${archive} is not listed in SHA256SUMS"
  (cd "${work_dir}" && echo "${checksum_line}" | sha256sum --check --strict -) \
    || fail "Checksum mismatch for ${archive}"

  mkdir -p "${runtime_dir}"
  tar -xzf "${work_dir}/${archive}" -C "${runtime_dir}" --strip-components=1

  # Version that the installed executable reports.
  local reported_version
  reported_version=$("${runtime_dir}/t3" --version) \
    || fail "The T3 Code executable does not run on this image"
  [[ "${reported_version}" == *"v${version}" ]] \
    || fail "Expected T3 Code ${version}, the executable reports: ${reported_version}"

  # Shared libraries that the executable needs.
  local ldd_output
  ldd_output=$(ldd "${runtime_dir}/t3")
  if grep -F "not found" <<< "${ldd_output}"; then
    fail "The T3 Code executable has missing shared libraries"
  fi

  # The T3 Code launcher accepts a runtime directory only with this marker.
  echo "${version}" > "${runtime_dir}/.install-complete"
  echo "Installed ${reported_version} in ${runtime_dir}"
}

main "$@"
