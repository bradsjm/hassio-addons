# T3 Code Add-on

T3 Code runs a coding server for Home Assistant configuration and scripts in `/homeassistant`. It runs as unprivileged user `t3` under s6-overlay and uses direct Web UI access (`http://[HOST]:[PORT:3773]`) without Ingress because T3 Code denies iframe framing.

## Status

This add-on is in the `experimental` stage. Local ARM64 contract, smoke, and upgrade checks passed, including T3 server updates (`0.1.17` to `0.1.18`) and managed provider updates (Pi `1.11.0` to `1.12.0` and OpenCode `2.6.6` to `2.6.7`). Native `amd64` tests, live Home Assistant OS validation, live T3 Connect and Tailscale account checks, and final critical review remain pending.

## Security and permissions

### LAN HTTP exposure

`LAN access` (`lan_access`) defaults to `true` and binds T3 Code to `0.0.0.0:3773` over plain HTTP. Run T3 Code only on a trusted local network. To disable LAN HTTP access, set `LAN access` to `false` and connect through Tailscale Serve HTTPS or T3 Connect.

### Pairing log access

On startup, the add-on prints a one-time pairing link in the **Log** tab when a direct route is available. The link expires after five minutes and grants full access to T3 Code and `/homeassistant`. Restrict access to Home Assistant add-on logs.

### Docker access

The add-on declares `docker_api: true` and keeps **Protection Mode** on by default. Home Assistant Supervisor mounts `/run/docker.sock` only when **Protection Mode** is off. When the socket is present, the add-on grants user `t3` the socket's numeric group without modifying the socket.

**Warning:** Access to `/run/docker.sock` can grant root-equivalent control over the Home Assistant host, even when the socket is mounted read-only or accessed by a non-root user. Keep **Protection Mode** on unless you explicitly need Docker commands from T3 Code.

If `/run/docker.sock` is absent or inaccessible, startup logs `Docker access unavailable. Continuing without Docker.` and continues normally. Docker is accessed only over `unix:///run/docker.sock` and is never exposed over TCP.

### Non-root `/homeassistant` access

The add-on never changes file ownership or permissions under `/homeassistant`. On startup, it matches a non-root `/homeassistant` owner UID or a writable mount group GID when available. If user `t3` cannot write to `/homeassistant`, startup stops with an error instead of switching to root.

### Monitoring without systemd

The add-on runs inside a Home Assistant container without systemd. T3 Code reports container CPU, memory, and disk limits, but systemd agent scopes and host-level systemd memory protection are unavailable.

## Installation and first pairing

1. Install **T3 Code** from the **Add-on store**.
2. Start the add-on. A fresh install needs no configuration options.
3. Wait up to 180 seconds for T3 Code to become ready. On first start, the add-on registers `/homeassistant` as the `Home Assistant` project and preserves later workspace changes.
4. Open the **Log** tab and find the line starting with `Pair within five minutes. This link grants full access:`.
5. Open that link in your browser within five minutes to pair your client.

The pairing helper prefers the Tailscale Serve HTTPS origin when ready, then falls back to `http://<hostname>:<mapped-port>` when `LAN access` is enabled and port `3773/tcp` is mapped. It never advertises loopback, disabled port mappings, or container addresses. If no direct route exists, startup logs `No direct network route. No T3 pairing link issued.`

## Configuration

### `LAN access` (`lan_access`, default `true`)

Exposes the T3 Code web UI over HTTP on `0.0.0.0:3773`. Set to `false` to bind only to `127.0.0.1:3773` for Tailscale Serve HTTPS or T3 Connect access.

### `T3 Connect email` (`t3_connect_email`, default `""`)

Requests a T3 Connect relay link on startup when the server is not already linked and no request is pending. Startup prints `Approve T3 Connect only if the code matches: <code>` in the **Log** tab. Approve the request in T3 Connect only if the code matches.

- Restarts do not repeat approval requests once linked or while a request is pending.
- Clearing `T3 Connect email` stops new requests without unlinking an existing connection.
- To unlink an existing connection, run `t3 connect unlink` as `t3`, clear `T3 Connect email`, and restart the add-on.
- A T3 Connect relay failure does not block local LAN, Tailscale, or SSH access.

### `Tailscale mode` (`tailscale`, default `disabled`)

Runs an isolated userspace Tailscale node (`--tun=userspace-networking`, without TUN or host networking) and publishes `http://127.0.0.1:3773` over Tailscale Serve HTTPS. Funnel is not enabled.

- `disabled`: Does not start `tailscaled` or `tailscale-serve`.
- `persistent`: Stores node state in `/data/tailscale/tailscaled.state` and reuses the enrolled identity across restarts.
- `ephemeral`: Stores state in memory (`--state=mem:`) and `/run/t3-tailscale`. Requires a reusable ephemeral `Tailscale auth key` for unattended startup. Logs out on graceful shutdown.

Tailscale enrollment, key expiry, or HTTPS failures are logged without blocking T3 Code or SSH.

### `Tailscale auth key` (`tailscale_auth_key`, default `""`)

Optional pre-authentication key for unattended Tailscale login.

- In `persistent` mode, leave this blank to enroll through the interactive login link in the **Log** tab (5-minute timeout). Supply a pre-auth key for unattended login instead.
- In `ephemeral` mode, supply a reusable ephemeral pre-auth key.
- **Key rotation:** Pre-auth keys expire. In `persistent` mode, an enrolled node reuses its saved state. If the node key expires or you re-enroll, replace `Tailscale auth key` or clear it for interactive login, then restart. In `ephemeral` mode, replace `Tailscale auth key` before expiry so restarts enroll again.

### `SSH authorized key` (`ssh_authorized_key`, default `""`)

Enables SSH for user `t3` on port `22223/tcp` when set to one valid single-line OpenSSH public key (`ssh-ed25519`, `ssh-rsa`, `ecdsa-sha2-nistp256/384/521`, `sk-ssh-ed25519@openssh.com`, or `sk-ecdsa-sha2-nistp256@openssh.com`) without key options.

- Leave blank to keep SSH disabled.
- Private keys, multiple lines, and key options are rejected and leave SSH stopped without blocking T3 Code.
- Root login, password authentication, keyboard-interactive authentication, and port forwarding are disabled.
- The SSH host key persists at `/data/ssh/host_ed25519`.
- SSH sessions start in `/homeassistant` with the same environment and PATH as T3 Code agents.
- Clearing `SSH authorized key` and restarting stops SSH access.

### `APT packages` (`packages`, default `[]`)

Debian package names installed with `apt-get install --no-install-recommends` on startup before `Init commands` run. Provide one package name per entry without flags or shell syntax. Invalid or failing entries log by position and do not block startup.

### `Init commands` (`init_commands`, default `[]`)

Bash commands run in order as user `t3` in `/homeassistant` after `APT packages` install. Failed commands log by position without printing secrets and do not block startup.

### `Environment variables` (`env_vars`, default `[]`)

Literal `name` and `value` pairs exported to T3 Code, providers, terminals, and SSH sessions. Reserved add-on and Supervisor variables (`HOME`, `PATH`, `USER`, `LOGNAME`, `SHELL`, `LANG`, `LC_ALL`, `EDITOR`, `NPM_CONFIG_PREFIX`, `T3*`, `SUPERVISOR*`, `HASSIO*`, `DOCKER*`, `BASH*`, `LD_*`) cannot be overridden.

## Network ports

| Port | Default host port | Description |
| --- | --- | --- |
| `3773/tcp` | `3773` | T3 Code web UI (HTTP) |
| `22223/tcp` | `22223` | SSH server (requires `SSH authorized key`) |

Change host port mappings in the **Network** tab and restart the add-on. **Open Web UI** and the LAN pairing link use the mapped host port for `3773/tcp`.

## Independent server and provider upgrades

Home Assistant manages the add-on container image (`1.0.0`, seeded with T3 Code `0.1.18`). On first boot, the launcher copies the bundled seed runtime into `/data/t3/runtime/versions/`.

- **T3 server upgrades:** T3 Code manages its own server updates inside `/data/t3/runtime/versions/`. Updating or recreating the add-on container keeps the active T3 runtime version instead of reverting to the image seed.
- **Provider installations:** Install provider CLIs as user `t3` from a T3 terminal or SSH session. Global npm packages install into `/data/home/.npm-global` and persist across container replacements:

```bash
npm install -g --ignore-scripts @earendil-works/pi-coding-agent
npm install -g @opencode/cli
```

- **Provider upgrades:** Enable each installed provider in T3 Code settings and use the normal **Update** action. Updated provider CLIs survive add-on restarts and container replacements.

## Home Assistant operating guidance

- Run `ha core check` after editing Home Assistant YAML files and before reloading or restarting Core.
- Create a Home Assistant backup before major configuration changes.
- Store credentials in `/homeassistant/secrets.yaml` and do not echo secrets in `Init commands`.
- Do not overwrite existing workspace or provider instruction files.
- Bundled CLI tools available to user `t3` include `ha`, `yq`, `jq`, `rg`, `fd`, `git`, `gh`, `python3` (`yaml`, `requests`, `jinja2`), `uv`, `node`, `npm`, `sqlite3`, `shellcheck`, `yamllint`, `mosquitto-clients`, `websocat`, `docker`, `cloudflared`, and `tailscale`.

## Backups and recovery

### Cold backups

The add-on uses `backup: cold`, which stops the add-on before backing up `/data`. Backups exclude caches (`home/.cache/*`, `home/.npm/*`, `t3/caches/*`) and preserve:

- `/data/t3`: T3 runtime versions, `runtime/service-state.json`, database, and settings
- `/data/home`: User home and installed provider CLIs (`/data/home/.npm-global`, `.local/bin`, `.opencode/bin`)
- `/data/ssh`: Persistent SSH host key
- `/data/tailscale`: Persistent Tailscale node state

### Recovery procedures

- **Damaged T3 runtime state:** If the log shows `Invalid T3 runtime state. Restore a cold backup before restarting.` or `T3 launcher failed. Check runtime state and restore a cold backup if damaged.`, the add-on stops without resetting data or silently downgrading. Restore a Home Assistant cold backup of the add-on before restarting.
- **Conflicting `service.env` override:** If the log shows `Remove the conflicting T3CODE_HOST override in service.env.` or `Remove the conflicting T3CODE_PORT override in service.env.`, remove `T3CODE_HOST` or `T3CODE_PORT` from `/data/t3/service.env` and restart.
- **Expired or missing pairing link:** Restart the add-on to print a new 5-minute pairing link in the **Log** tab. Alternatively, run `t3 auth pairing create --ttl 5m --base-url <origin>` over SSH as user `t3`.
- **Removing T3 Connect:** Run `t3 connect unlink` as user `t3`, clear `T3 Connect email` in **Configuration**, and restart.
- **Unwritable `/homeassistant` mount:** If startup logs `User t3 cannot write to /homeassistant. Check mount ownership and permissions.`, fix host mount ownership or permissions. The add-on does not modify `/homeassistant` permissions.
