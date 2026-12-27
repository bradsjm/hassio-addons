# Changelog

## 1.3.0

- Adds `sudo` and lets the SSH user `t3` run any command as container `root` without a password. This applies to OpenSSH and Tailscale SSH.
- Adds the `en_US.UTF-8` locale to stop `setlocale` warnings when an SSH client sends that locale.

## 1.2.0

- Adds optional native Tailscale SSH (`tailscale_ssh`, default `false`) for both `persistent` and `ephemeral` Tailscale modes over tailnet TCP port `22` (`ssh t3@<node>`, no SSH key), independent of OpenSSH (`22223/tcp`).
- Reapplies Tailscale SSH configuration on `tailscaled` restarts and logs an error while continuing Tailscale Serve HTTPS if `tailscale set --ssh` fails.

## 1.1.0

- Adds optional LAN HTTPS (`ssl`, default `false`) using an internal nginx TLS proxy on `3773/tcp` forwarding to T3 Code on `127.0.0.1:3774` when both `ssl` and `lan_access` are enabled, with no HTTP fallback on `3773/tcp`.
- Adds `certfile` (`fullchain.pem`) and `keyfile` (`privkey.pem`) plain-filename options under the read-only `/ssl` mount, and optional `pairing_hostname` to override only the LAN pairing link host while **Open Web UI** uses `[PROTO:ssl]://[HOST]:[PORT:3773]` with the dashboard host.
- Documents read-only `/ssl` mount visibility (all keys in `/ssl` are readable by container `root` T3 Code and providers even when `ssl` is disabled, and trusted SSH users may read world-readable files) and restarting the add-on after certificate renewal.

## 1.0.0

- Initial experimental release of the T3 Code Home Assistant add-on (`slug: t3code`, `docker.io/bradsjm/addon-t3code`) for `amd64` and `aarch64`, seeded with T3 Code `0.1.18`.
- Runs T3 and startup commands as container `root` under s6-overlay with direct Web UI access on `3773/tcp` (no Ingress), read-write `/homeassistant` mount, and `backup: cold` with cache exclusions.
- Adds optional single-key SSH with a separate non-root home (`22223/tcp`), userspace Tailscale Serve HTTPS, T3 Connect relay approval, and Docker CLI access.
- Supports independent T3 server upgrades and persistent provider CLI installations under `/data`.
- Verification status: local ARM64 contract, smoke, and upgrade checks passed (T3 `0.1.17` to `0.1.18`, Pi `1.11.0` to `1.12.0`, OpenCode `2.6.6` to `2.6.7`). Native `amd64` tests, live Home Assistant OS validation, live T3 Connect and Tailscale account checks, and final critical review remain pending.
