# Home Assistant Add-on: T3 Code

## About

T3 Code provides a local coding server for managing Home Assistant configuration and scripts in `/homeassistant`. The multi-architecture add-on image is `docker.io/bradsjm/addon-t3code` for `amd64` and `aarch64`.

T3 runs as container `root` with Protection Mode and AppArmor enabled by default. Optional OpenSSH uses a separate account (`t3`) that has passwordless `sudo` access to container `root`. Optional Tailscale SSH uses your tailnet SSH policy and must be restricted to `t3`. The add-on uses direct Web UI access (`[PROTO:ssl]://[HOST]:[PORT:3773]`) and omits Ingress and a sidebar icon because T3 Code denies iframe framing.

This add-on is in the `experimental` stage. Local ARM64 contract, smoke, and upgrade checks passed. Native `amd64` tests, live Home Assistant OS validation, live T3 Connect and Tailscale account checks, and final critical review remain pending.

## Security and access

- **LAN access and optional HTTPS:** `LAN access` is enabled by default and exposes T3 Code over plain HTTP on port `3773/tcp`. Run it only on a trusted network, enable `SSL` with a trusted matching certificate in `/ssl` for HTTPS on port `3773/tcp` (no HTTP fallback; restart after certificate renewal), or disable `LAN access` and use Tailscale Serve HTTPS (preferred) or T3 Connect.
- **Shared `/ssl` mount:** The add-on mounts `/ssl` read-only even when `SSL` is disabled. All certificates and private keys in `/ssl` are readable by container `root` (T3 Code and providers) and by the SSH user `t3` with `sudo`.
- **Pairing log access:** Startup prints a 5-minute pairing link in the add-on **Log** tab. This link grants full access to T3 Code and `/homeassistant`. Restrict access to add-on logs.
- **Docker access:** Keep **Protection Mode** on unless you need Docker access. Turning **Protection Mode** off mounts `/run/docker.sock`. Socket access can grant root-equivalent host control even when mounted read-only.

## Installation

1. Add this repository to Home Assistant and install **T3 Code** from the **Add-on store**.
2. Start the add-on. A fresh install requires no configuration options.
3. Open the **Log** tab and open the 5-minute pairing link to pair your client.
4. Install and enable your preferred AI provider CLIs inside the T3 Code environment.

## Documentation

See [DOCS.md](DOCS.md) for configuration options, optional LAN HTTPS, T3 Connect, Tailscale, SSH, provider installation, Home Assistant operating guidance, backups, and recovery.
