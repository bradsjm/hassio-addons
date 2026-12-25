# Home Assistant Add-on: Signalbox

## About

[Signalbox](https://github.com/bradsjm/signalbox/releases/tag/v0.4.0) is an MCP gateway with a web UI. It runs local `stdio` MCP servers as containers on the Home Assistant Docker daemon and exposes them over HTTP at `<public_url>/mcp`.

The multi-architecture add-on image is `docker.io/bradsjm/addon-signalbox`.

## Security and Docker access

Signalbox requires access to the Home Assistant host Docker socket (`/run/docker.sock`) to start local `stdio` MCP servers. Access to the Docker socket gives root-equivalent control over the Home Assistant host.

- Run Signalbox only on a trusted network.
- Use HTTPS (for example, through a reverse proxy) to protect administrator credentials and client bearer tokens in transit.
- Add only trusted MCP servers and clients.

Home Assistant Supervisor mounts `/run/docker.sock` only when **Protection Mode** is off. Signalbox checks Docker access at startup as unprivileged user `65532` and stops if the socket is unavailable. It does not fall back to remote-only mode.

## Installation

1. Add this repository to Home Assistant and install **Signalbox** from the **Add-on store**.
2. Open the **Configuration** tab and set `admin_password`. Set `public_url` only if you need to override the automatic URL.
3. Review the Docker privilege warning above, then open the **Info** tab and turn off **Protection Mode**.
4. Start the add-on and open the web UI at your `public_url` (or the automatic URL logged at startup).

## Migration from MCPX

Signalbox uses a new add-on slug (`signalbox`) and does not import MCPX files automatically. See [DOCS.md](DOCS.md) for step-by-step migration instructions.
