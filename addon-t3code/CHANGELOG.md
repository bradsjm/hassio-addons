# Changelog

## 1.0.0

- Initial experimental release of the T3 Code Home Assistant add-on (`slug: t3code`, `docker.io/bradsjm/addon-t3code`) for `amd64` and `aarch64`, seeded with T3 Code `0.1.18`.
- Runs T3 and startup commands as container `root` under s6-overlay with direct Web UI access on `3773/tcp` (no Ingress), read-write `/homeassistant` mount, and `backup: cold` with cache exclusions.
- Adds optional single-key SSH with a separate non-root home (`22223/tcp`), userspace Tailscale Serve HTTPS, T3 Connect relay approval, and Docker CLI access.
- Supports independent T3 server upgrades and persistent provider CLI installations under `/data`.
- Verification status: local ARM64 contract, smoke, and upgrade checks passed (T3 `0.1.17` to `0.1.18`, Pi `1.11.0` to `1.12.0`, OpenCode `2.6.6` to `2.6.7`). Native `amd64` tests, live Home Assistant OS validation, live T3 Connect and Tailscale account checks, and final critical review remain pending.
