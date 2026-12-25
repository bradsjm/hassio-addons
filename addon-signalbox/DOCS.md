# Signalbox Add-on

Signalbox provides an MCP gateway and web UI for running local `stdio` MCP servers on the Home Assistant Docker daemon and calling them over HTTP at `<public_url>/mcp`.

## Security and Docker access

Signalbox requires the Home Assistant host Docker socket (`/run/docker.sock`) to start and stop local `stdio` MCP server containers. Access to the Docker socket grants root-equivalent control over the Home Assistant host.

- Run Signalbox only on a trusted network.
- Terminate HTTPS in front of Signalbox (for example, with a reverse proxy) so administrator passwords and bearer tokens are encrypted in transit.
- Configure only trusted MCP servers and issue bearer tokens only to trusted clients.

Home Assistant mounts `/run/docker.sock` only when **Protection Mode** is off. Signalbox verifies Docker daemon connectivity as unprivileged user `65532` before starting. If `/run/docker.sock` is missing or unreachable, startup fails and does not fall back to remote-only mode.

## Installation

1. Install the **Signalbox** add-on from the **Add-on store**.
2. Open the **Configuration** tab and set `public_url` and `admin_password`.
3. Save the configuration.
4. Review the **Security and Docker access** section above.
5. Open the **Info** tab and disable **Protection Mode**.
6. Start the add-on and open the web UI at your configured `public_url`.

## Configuration

### `public_url` (required)

Set `public_url` to the exact HTTP or HTTPS origin you use to open Signalbox in your browser. Include the scheme, hostname, and port if non-default. Do not include credentials, a path, a query string, or a fragment.

Examples:

- Direct LAN access on the default port: `http://homeassistant.local:8080`
- Reverse proxy over HTTPS: `https://signalbox.example.com`

If you change the host port mapping for `8080/tcp` in the **Network** tab, update `public_url` to match the new port and restart the add-on.

### `admin_password` (required)

Set a non-empty password to create the initial administrator account on first start. Signalbox enforces its own password limits.

Changing `admin_password` after the initial account exists does not reset or overwrite that account's password.

### `log_level` (default `info`)

Set the minimum log severity written to the add-on log: `debug`, `info`, `warn`, or `error`.

## Network and endpoints

Port `8080/tcp` is mapped to host port `8080` by default and serves both interfaces:

- Web UI: `<public_url>`
- MCP HTTP endpoint: `<public_url>/mcp`

Authenticate MCP clients with a bearer token in the `Authorization: Bearer <token>` header.

## Data and backups

Signalbox stores its database and generated encryption key in `/data/signalbox` with mode `0700` owned by UID/GID `65532`.

Back up the database and encryption key together using Home Assistant backups (which include the add-on `/data` directory). Do not back up or restore the database without its matching key; encrypted secrets cannot be decrypted without the key that created them.

## Migration from MCPX

Signalbox uses a separate add-on slug (`signalbox`) and does not import MCPX configuration or state automatically. Keep MCPX installed until Signalbox is verified.

1. Back up your MCPX add-on and configuration files.
2. Install, configure, and start Signalbox using the steps above.
3. Sign in to the Signalbox web UI and recreate your MCP server definitions.
4. Recreate client records and server permissions in Signalbox.
5. Issue a new bearer token for each client.
6. Update each client to connect to `<public_url>/mcp` with bearer token authentication (`Authorization: Bearer <token>`).
7. Verify at least one tool call from each client against Signalbox.
8. Stop and uninstall the MCPX add-on after all clients work with Signalbox.
