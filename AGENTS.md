# AGENTS.md

This repository contains Home Assistant add-ons for Hyperion.NG, Signalbox, and T3 Code.
Use this file as the primary guide for agentic coding work here.

## Repo Overview

- Add-on paths: `addon-hyperion-ng/`, `addon-signalbox/`, `addon-t3code/`
- Core metadata: `repository.json`
- Hyperion config: `addon-hyperion-ng/config.yaml`
- Hyperion container definition: `addon-hyperion-ng/Dockerfile`
- Hyperion runtime entrypoint: `addon-hyperion-ng/run.sh`
- Signalbox config: `addon-signalbox/config.yaml`
- Signalbox container definition: `addon-signalbox/Dockerfile`
- Signalbox runtime entrypoint: `addon-signalbox/run.sh`
- Signalbox checks: `addon-signalbox/tests/verify.sh` and `python3 addon-signalbox/tests/test_runtime.py`
- T3 Code config and translations: `addon-t3code/config.yaml`, `addon-t3code/translations/en.yaml`
- T3 Code container definition and downloader: `addon-t3code/Dockerfile`, `addon-t3code/download-t3code.sh`
- T3 Code runtime entrypoints: `addon-t3code/rootfs/usr/local/bin/{t3,t3-user,t3-shell}`, `addon-t3code/rootfs/etc/s6-overlay/s6-rc.d/{init-t3code,t3code,t3code-pairing,t3code-connect,t3-https,tailscaled,tailscale-serve,sshd}/run`, `addon-t3code/rootfs/etc/s6-overlay/s6-rc.d/{t3code,t3code-pairing}/finish`
- T3 Code checks: `addon-t3code/tests/verify.sh`, `addon-t3code/tests/smoke.sh`, `addon-t3code/tests/upgrade.mjs`
- Helper scripts: `addon-hyperion-ng/download-hyperion.sh`, `addon-t3code/download-t3code.sh`, `.github/scripts/*`

## Build / Lint / Test Commands

There are no explicit lint or test frameworks in this repo.
Use the scripts below for validation and smoke testing.

### Build (local or CI-like)

- Build the Hyperion image for amd64:
  `docker buildx build --pull --platform linux/amd64 --build-arg BUILD_VERSION=2.2.1 --build-arg BUILD_ARCH=amd64 --load -t local/addon-hyperion-ng:2.2.1-amd64 addon-hyperion-ng`

- Validate the Hyperion aarch64 build:
  `docker buildx build --pull --platform linux/arm64 --build-arg BUILD_VERSION=2.2.1 --build-arg BUILD_ARCH=aarch64 --output type=cacheonly addon-hyperion-ng`

Notes:
- Hyperion CI uses the pinned `home-assistant/builder` composite actions to publish `docker.io/bradsjm/addon-hyperion-ng` as a multi-architecture manifest on pushes to `main`.

### Smoke Tests (single "test")

There is no formal test suite. Use the download script to validate release assets.

- Validate a single architecture download (acts like a single test):
  `./addon-hyperion-ng/download-hyperion.sh <version> <arch> /tmp/hyperion-test`

Examples:
- `mkdir -p /tmp/hyperion-test`
- `./addon-hyperion-ng/download-hyperion.sh 2.2.1 amd64 /tmp/hyperion-test`

### T3 Code Build and Tests

- Check shell syntax across all T3 Code scripts:
  `find addon-t3code -type f \( -name '*.sh' -o -name run -o -name finish -o -path '*/usr/local/bin/*' \) -exec bash -n {} \;`
- Run static manifest, translation, workflow, script, and release-asset checks:
  `addon-t3code/tests/verify.sh`
- Download and verify a single T3 Code runtime archive:
  `./addon-t3code/download-t3code.sh <version> <arch> <install_root>`
- Build a local T3 Code image (`arch=amd64` with `platform=linux/amd64`, or `arch=aarch64` with `platform=linux/arm64`):
  `docker buildx build --platform linux/arm64 --build-arg BUILD_ARCH=aarch64 --build-arg BUILD_VERSION=1.1.0 --load -t local/addon-t3code:1.1.0-aarch64 addon-t3code`
- Run the disposable startup, tools, SSH, permissions, and Docker socket smoke test:
  `addon-t3code/tests/smoke.sh local/addon-t3code:1.1.0-aarch64`
- Run the disposable HTTPS/WebSocket T3 server and managed provider upgrade test (`addon-t3code/tests/upgrade.mjs`):
  `addon-t3code/tests/smoke.sh local/addon-t3code:1.1.0-aarch64 --upgrade`

Notes:
- ARM64 `verify.sh`, `smoke.sh`, and `smoke.sh --upgrade` passed (T3 `0.1.17` to `0.1.18`, Pi `1.11.0` to `1.12.0`, OpenCode `2.6.6` to `2.6.7`). Native `amd64` runs, live HAOS validation, live T3 Connect and Tailscale account checks, and final critical review remain pending.

### Version Update Helper

- Update add-on version from GitHub releases:
  `./.github/scripts/update-hyperion-version.sh`

This script reads and atomically updates the top-level version in `addon-hyperion-ng/config.yaml`.

## Code Style Guidelines

### General Principles

- Keep changes minimal and consistent with existing patterns.
- Prefer explicit, readable shell and Dockerfile steps over cleverness.
- Do not introduce new tooling without a clear need.

### YAML (config.yaml) and JSON (repository.json)

- Use 2-space indentation.
- Keep keys sorted only if the file already uses a stable order.
- Avoid trailing commas.
- Keep long strings on a single line unless the existing file uses wrapping.

### Shell Scripts (.sh)

- Use `#!/bin/bash` or `#!/usr/bin/with-contenv bashio` as already in use.
- Start with strict mode where appropriate: `set -euo pipefail`.
- Use functions for non-trivial steps (see `download-hyperion.sh`).
- Log errors to stderr and exit non-zero on failures.
- Prefer explicit variable names: `build_arch`, `output_dir`, `download_url`.
- Quote variables unless you intentionally rely on word splitting.

### Dockerfile

- Use the explicit pinned Home Assistant Debian base and the `BUILD_VERSION` and `BUILD_ARCH` build arguments.
- Keep package install steps consolidated and clean `apt` lists in the same layer.
- Preserve existing validation steps after installation.
- Do not remove verification of `hyperiond` installation.

### Naming Conventions

- Files and directories: kebab-case (`addon-hyperion-ng`).
- Shell functions: lower_snake_case.
- Shell variables: lower_snake_case; constants in upper case.
- JSON keys and add-on fields must follow Home Assistant add-on spec.

### Imports / Dependencies

- There are no language imports beyond shell and Docker.
- Prefer existing tools: `curl`, `jq`, `tar`, `gzip`.
- Do not add new dependencies to the base image without a strong reason.

### Error Handling

- Fail fast with clear error messages.
- Validate inputs and environment before work begins.
- When downloading, keep retry logic and size checks intact.
- For scripts invoked in CI, avoid interactive prompts unless explicitly in local mode.

### Configuration & Versions

- Update `addon-hyperion-ng/config.yaml` version when bumping Hyperion.
- Ensure the release assets exist for all supported architectures.
- Ensure the pinned Dockerfile base image supports both configured architectures.

## Project-Specific Conventions

- Add-on is hardware-privileged; do not remove required permissions or devices.
- Keep `run.sh` minimal and focused on launching `hyperiond`.
- Use `/config/hyperion` for persistent configuration.

## CI / GitHub Actions

- Workflows in `.github/workflows/`: `addon-hyperion-ng.yml`, `addon-signalbox.yml`, `addon-t3code.yml`
- Hyperion CI validates the configured release assets, builds each supported architecture, and publishes a generic manifest only from `main` pushes.
- T3 Code CI runs `addon-t3code/tests/verify.sh`, builds and runs `smoke.sh` and `smoke.sh --upgrade` on native `amd64` and `aarch64` runners, and publishes `docker.io/bradsjm/addon-t3code` only on `main` pushes.
- CI uses helper scripts in `.github/scripts/`.

## Cursor / Copilot Rules

- No Cursor rules found in `.cursor/rules/` or `.cursorrules`.
- No Copilot instructions found in `.github/copilot-instructions.md`.

## Agent Workflow Tips

- Prefer reading and modifying existing files over adding new ones.
- If you add new scripts, make them executable and document usage here.
- Avoid large refactors; this repo is primarily configuration and scripts.
- Preserve ASCII-only content unless a file already uses Unicode.

## Single-File Edit Checklist

- Update only the target file unless dependencies require a change.
- Keep file formatting consistent with current style.
- Verify scripts with `bash -n` if you modify them.

## Multi-File Change Checklist

- Update `config.yaml` if version changes.
- Verify `download-hyperion.sh` still supports all architectures.
- Re-run the download smoke test for at least one arch.

## When Unsure

- Follow the patterns already established in `addon-hyperion-ng/`.
- Keep changes small and well-scoped.
