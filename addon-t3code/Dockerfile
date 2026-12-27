# Supply the relay, provider tools and client binaries without their base images.
FROM cloudflare/cloudflared:2026.12.2 AS relay
FROM node:24.24.0-trixie-slim AS node-runtime
FROM ghcr.io/astral-sh/uv:0.14.0 AS uv
FROM mikefarah/yq:4.55.1 AS yq
FROM docker:29.10.2-cli AS docker-cli
FROM ghcr.io/home-assistant/base-debian:trixie-2026.11.1

# Home Assistant architecture and add-on release.
ARG BUILD_ARCH
ARG BUILD_VERSION
# Keep the bundled server independent of the add-on version.
ARG T3_VERSION=0.1.18
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Install the administration tools without retaining host keys in the image.
# Support the locale forwarded by common SSH clients and passwordless sudo for the key-only t3 account.
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash bash-completion bc bsdextrautils bzip2 ca-certificates coreutils curl diffutils dnsutils dos2unix \
    fd-find file findutils gawk gettext-base git grep gzip iproute2 iputils-ping jq less libstdc++6 locales lsof \
    mosquitto-clients nano netcat-openbsd nginx openssh-client openssh-server openssl patch procps python-is-python3 \
    python3 python3-pip python3-venv python3-yaml python3-requests python3-jinja2 ripgrep rsync sed shellcheck \
    sqlite3 sudo tar time tmux tree unzip util-linux wget xmlstarlet xz-utils yamllint zip zstd \
    && rm -rf /var/lib/apt/lists/* /etc/ssh/ssh_host_* \
    && ln -s /usr/bin/fdfind /usr/local/bin/fd \
    && localedef -i en_US -f UTF-8 en_US.UTF-8 \
    && useradd --no-create-home --home-dir /data/ssh-home --shell /bin/bash t3 \
    && echo 't3 ALL=(ALL:ALL) NOPASSWD: ALL' >/etc/sudoers.d/t3 \
    && chmod 440 /etc/sudoers.d/t3 \
    && visudo -c

COPY --from=relay /usr/local/bin/cloudflared /usr/local/bin/cloudflared
COPY --from=node-runtime /usr/local/bin/node /usr/local/bin/node
COPY --from=node-runtime /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
COPY --from=uv /uv /uvx /usr/local/bin/
COPY --from=yq /usr/bin/yq /usr/local/bin/yq
COPY --from=docker-cli /usr/local/bin/docker /usr/local/bin/docker
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
    && node --version && npm --version && uv --version && uvx --version \
    && cloudflared version && docker --version && yq --version && fd --version

# Verify each standalone download against its published release digest.
RUN <<'BASH'
set -euo pipefail
# Select the matching release names for each project.
case "$BUILD_ARCH" in
    amd64) arch=amd64; cpu=x86_64 ;;
    aarch64) arch=arm64; cpu=aarch64 ;;
    *) exit 1 ;;
esac
# Download and verify before installing or extracting the file.
fetch() {
    curl -fsSL --retry 3 --retry-all-errors "$1" -o "$2"
    echo "$3  $2" | sha256sum --check --strict -
}
cd /tmp
# Pin the release digests for each architecture.
if [[ $arch == arm64 ]]; then
    # Verify the ARM64 Tailscale archive.
    ts_sha=76acc25127c51ea02241030e996e986144d8b9e1097140bba84bd37853ed0c28
    ha_sha=3ab09aeb4d11b359759ce298133de509eeba7e8a02193256652c3e1d6934480f
    ws_sha=cdd6b0bee24c81c537cb9ef257b433625355e0bbe002235f8df1e70acbd2c1dd
    gh_sha=46bb1b078dc84ce817b6a14dc1eeb3e1d7c7e6c16f61a84b73ed8a2f4466df02
else
    # Verify the AMD64 Tailscale archive.
    ts_sha=c5913f5e0ffe507759df6bdc318c6668b808dd798dd48ccdb085403c3b702eb7
    ha_sha=ab21ef90a4f3b1f3425a81f10555b87cb94aa6ddc00651924af02f82dd0898a6
    ws_sha=cd26f92cb507f620e2d54fe6e126f4dc191f3eee90f2b53bccf07eac0645ec84
    gh_sha=09e70fd99387e52be0194131aafbac111d3404970ccc0a936f77654bba5f691e
fi
fetch "https://github.com/home-assistant/cli/releases/download/6.2.0/ha_${BUILD_ARCH}" ha "$ha_sha"
fetch "https://github.com/vi/websocat/releases/download/v1.14.2/websocat.${cpu}-unknown-linux-musl" websocat "$ws_sha"
fetch "https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_linux_${arch}.tar.gz" gh.tar.gz "$gh_sha"
# Select the pinned Tailscale archive.
ts="https://pkgs.tailscale.com/stable/tailscale_1.106.6_${arch}.tgz"
fetch "$ts" ts.tgz "$ts_sha"
install -m 755 ha websocat /usr/local/bin/
tar -xzf gh.tar.gz --strip-components=2 -C /usr/local/bin "gh_2.108.0_linux_${arch}/bin/gh"
tar -xzf ts.tgz --strip-components=1 -C /usr/local/bin "tailscale_1.106.6_${arch}/"{tailscale,tailscaled}
rm ha websocat gh.tar.gz ts.tgz
ha core check --help >/dev/null
websocat --version
gh --version
tailscale version
tailscaled --version
BASH

COPY download-t3code.sh /usr/local/bin/download-t3code.sh
RUN download-t3code.sh "$T3_VERSION" "$BUILD_ARCH" /opt/t3code

# Identify the fallback runtime independently of the image version.
ENV T3CODE_IMAGE_VERSION=${T3_VERSION}
COPY rootfs/ /
