# Changelog

## 0.4.0-1

- Adds the Signalbox icon to the add-on store.
- Automatically derives `public_url` from the Home Assistant hostname and mapped `8080/tcp` port when blank.

## [0.4.0](https://github.com/bradsjm/signalbox/releases/tag/v0.4.0)

- Initial release of the Signalbox Home Assistant add-on (`slug: signalbox`) for `amd64` and `aarch64`.
- Bundles the static Signalbox `v0.4.0` binary and web UI on port `8080/tcp` for both the web UI and `/mcp` endpoint.
- Runs as unprivileged user `65532` with required host Docker socket access (`/run/docker.sock`) for local `stdio` MCP servers.
- Requires `public_url` and first-start `admin_password` configuration, storing database and encryption key state in `/data/signalbox`.
