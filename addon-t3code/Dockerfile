# https://developers.home-assistant.io/docs/apps/dockerfile
ARG NODE_VERSION=24.24.0
ARG UV_VERSION=0.13.14
ARG YQ_VERSION=4.54.3

# T3 Connect needs a relay client before headless sign-in.
FROM cloudflare/cloudflared:2026.12.0 AS relay

# Debian trixie ships Node.js 20, which is too old for current agent CLIs.
FROM node:${NODE_VERSION}-trixie-slim AS node-runtime
FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv
FROM mikefarah/yq:${YQ_VERSION} AS yq

# T3 Code publishes glibc builds only, so the Alpine base image cannot run it.
FROM ghcr.io/home-assistant/base-debian:trixie-2026.11.1

# Home Assistant architecture: aarch64 or amd64.
ARG BUILD_ARCH
# The version in config.yaml, which is the T3 Code release to bundle.
ARG BUILD_VERSION
ARG NODE_VERSION

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# HOME and T3CODE_HOME are in /data, so logins, tools that agents install, and
# T3 Code state persist. IS_SANDBOX lets Claude Code use bypass mode as root.
# Chrome's sandbox cannot start as root, so the T3 Code preview browser runs
# without it.
ENV LANG=C.UTF-8 \
    HOME=/data/home \
    T3CODE_HOME=/data/t3 \
    T3CODE_IMAGE_VERSION=${BUILD_VERSION} \
    T3CODE_HOST=0.0.0.0 \
    T3CODE_PORT=3773 \
    T3CODE_SERVER_BROWSER_SANDBOX=0 \
    IS_SANDBOX=1 \
    NPM_CONFIG_PREFIX=/data/home/.npm-global \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    PATH=/data/home/.local/bin:/data/home/.npm-global/bin:${PATH}

# Tools that agent harnesses call: search, version control, Python, archives.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        fd-find \
        file \
        gh \
        git \
        git-lfs \
        less \
        libstdc++6 \
        openssh-client \
        patch \
        procps \
        python3 \
        python3-pip \
        python3-venv \
        ripgrep \
        unzip \
        wget \
        zip \
    && ln -s /usr/bin/fdfind /usr/local/bin/fd \
    && rm -rf /var/lib/apt/lists/*

COPY --from=relay /usr/local/bin/cloudflared /usr/local/bin/cloudflared
COPY --from=node-runtime /usr/local/bin/node /usr/local/bin/node
COPY --from=node-runtime /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
COPY --from=uv /uv /uvx /usr/local/bin/
COPY --from=yq /usr/bin/yq /usr/local/bin/yq

RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
    && test "$(node --version)" = "v${NODE_VERSION}" \
    && cloudflared version \
    && npm --version \
    && uv --version \
    && yq --version \
    && rg --version \
    && fd --version \
    && git --version \
    && gh --version

COPY download-t3code.sh /usr/local/bin/
RUN /usr/local/bin/download-t3code.sh "${BUILD_VERSION}" "${BUILD_ARCH}" /opt/t3code

COPY rootfs /

# Home Assistant mounts its configuration here. Agents start in this directory.
WORKDIR /homeassistant

EXPOSE 3773
