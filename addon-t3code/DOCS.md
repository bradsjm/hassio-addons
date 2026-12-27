# T3 Code Add-on

T3 Code runs a coding server for Home Assistant configuration and scripts in `/homeassistant`. It runs as container `root` under s6-overlay and uses direct Web UI access (`[PROTO:ssl]://[HOST]:[PORT:3773]`) without Ingress because T3 Code denies iframe framing.

## Status

This add-on is in the `experimental` stage. Local ARM64 contract, smoke, and upgrade checks passed, including T3 server updates (`0.1.17` to `0.1.18`) and managed provider updates (Pi `1.11.0` to `1.12.0` and OpenCode `2.6.6` to `2.6.7`). Native `amd64` tests, live Home Assistant OS validation, live T3 Connect and Tailscale account checks, and final critical review remain pending.

## Security and permissions

### LAN HTTP and optional HTTPS

`LAN access` (`lan_access`) defaults to `true` and binds T3 Code to `0.0.0.0:3773` over plain HTTP. Run direct HTTP only on a trusted local network.

Tailscale Serve HTTPS is still the preferred encrypted option: set `LAN access` to `false` and enable `Tailscale mode`, or connect through T3 Connect. If you need direct LAN HTTPS, enable `SSL` (`ssl: true`) while `LAN access` is `true`. An internal nginx TLS proxy then listens on `0.0.0.0:3773` and forwards traffic to T3 Code on `127.0.0.1:3774`. There is no HTTP fallback on port `3773/tcp`, and you must provide a trusted certificate matching the hostname you connect to; otherwise, keep the direct HTTP default.

### Shared `/ssl` directory access

The add-on mounts Home Assistant's `/ssl` directory read-only at all times, even when `SSL` is disabled. Because T3 Code, providers, and startup commands run as container `root`, all certificates and private keys in `/ssl` are readable by T3 Code and installed providers. The SSH user `t3` can also read them with `sudo`.

### Pairing log access

On startup, the add-on prints a one-time pairing link in the **Log** tab when a direct route is available. The link expires after five minutes and grants full access to T3 Code and `/homeassistant`. Restrict access to Home Assistant add-on logs.

### Docker access

The add-on declares `docker_api: true` and keeps **Protection Mode** on by default. Home Assistant Supervisor mounts `/run/docker.sock` only when **Protection Mode** is off.

**Warning:** Access to `/run/docker.sock` can grant root-equivalent control over the Home Assistant host, even when the socket is mounted read-only or accessed by a non-root user. Keep **Protection Mode** on unless you explicitly need Docker commands from T3 Code.

If `/run/docker.sock` is absent or inaccessible, startup logs `Docker access unavailable. Continuing without Docker.` and continues normally. Docker is accessed only over `unix:///run/docker.sock` and is never exposed over TCP.

### Container root and `/homeassistant` permissions

T3, providers, and startup commands run as container root so they can edit root-owned configuration files. Startup does not change permissions or ownership under `/homeassistant`. Keep Protection Mode and AppArmor enabled. Only use trusted providers and commands.

### Monitoring without systemd

The add-on runs inside a Home Assistant container without systemd. T3 Code reports container CPU, memory, and disk limits, but systemd agent scopes and host-level systemd memory protection are unavailable.

## Installation and first pairing

1. Install **T3 Code** from the **Add-on store**.
2. Start the add-on. A fresh install needs no configuration options.
3. Wait up to 180 seconds for T3 Code to become ready. On first start, the add-on registers `/homeassistant` as the `Home Assistant` project and preserves later workspace changes.
4. Open the **Log** tab and find the line starting with `Pair within five minutes. This link grants full access:`.
5. Open that link in your browser within five minutes to pair your client.

The pairing helper prefers the Tailscale Serve HTTPS origin when ready, then falls back to `https://<hostname>:<mapped-port>` (when `SSL` is enabled) or `http://<hostname>:<mapped-port>` when `LAN access` is enabled and port `3773/tcp` is mapped. Set `Pairing hostname` to override the LAN pairing host; otherwise the helper uses the Home Assistant hostname automatically. It never advertises loopback, disabled port mappings, or container addresses. If no direct route exists, startup logs `No direct network route. No T3 pairing link issued.`

## Configuration

### `LAN access` (`lan_access`, default `true`)

Exposes the T3 Code web UI on `0.0.0.0:3773` over plain HTTP by default, or over HTTPS via nginx (proxying T3 Code on `127.0.0.1:3774`) when `SSL` is also `true`. Set to `false` to bind T3 Code to `127.0.0.1:3773` for Tailscale Serve HTTPS or T3 Connect access.

### `SSL` (`ssl`, default `false`)

Enables HTTPS on `0.0.0.0:3773` through an internal nginx TLS proxy that forwards to T3 Code on `127.0.0.1:3774` when `LAN access` is also `true`.

- There is no HTTP fallback on port `3773/tcp`. Provide a trusted certificate matching your hostname, or keep the direct HTTP default (`ssl: false`). Tailscale Serve HTTPS remains preferred.
- Has no effect when `LAN access` is `false`.
- Restart the add-on after certificate renewal so nginx loads the new files from `/ssl`.

### `Certificate file` (`certfile`, default `"fullchain.pem"`)

Plain filename under `/ssl` (no path separators or subdirectories) for the TLS certificate chain used when `SSL` and `LAN access` are `true`.

### `Private key file` (`keyfile`, default `"privkey.pem"`)

Plain filename under `/ssl` (no path separators or subdirectories) for the TLS private key used when `SSL` and `LAN access` are `true`.

### `Pairing hostname` (`pairing_hostname`, default `""`)

Optional hostname override for the LAN pairing link printed in the **Log** tab (for example, `homeassistant.iot`). Leave blank to detect the Home Assistant hostname automatically. This setting overrides only the LAN pairing host; **Open Web UI** uses Home Assistant's `[PROTO:ssl]://[HOST]:[PORT:3773]` template with the dashboard host.

### `T3 Connect email` (`t3_connect_email`, default `""`)

Requests a T3 Connect relay link on startup when the server is not already linked and no request is pending. Startup prints `Approve T3 Connect only if the code matches: <code>` in the **Log** tab. Approve the request in T3 Connect only if the code matches.

- Restarts do not repeat approval requests once linked or while a request is pending.
- Clearing `T3 Connect email` stops new requests without unlinking an existing connection.
- To unlink an existing connection, run `t3 connect unlink` in a T3 terminal, clear `T3 Connect email`, and restart the add-on.
- A T3 Connect relay failure does not block local LAN, Tailscale, or SSH access.

### `Tailscale mode` (`tailscale`, default `disabled`)

Runs an isolated userspace Tailscale node (`--tun=userspace-networking`, without TUN or host networking) and publishes T3 Code over Tailscale Serve HTTPS (proxying `http://127.0.0.1:3773`, or `http://127.0.0.1:3774` when `SSL` and `LAN access` are enabled). Funnel is not enabled.

- `disabled`: Does not start `tailscaled` or `tailscale-serve`.
- `persistent`: Stores node state in `/data/tailscale/tailscaled.state` and reuses the enrolled identity across restarts.
- `ephemeral`: Stores state in memory (`--state=mem:`) and `/run/t3-tailscale`. Requires a reusable ephemeral `Tailscale auth key` for unattended startup. Logs out on graceful shutdown.

Tailscale enrollment, key expiry, HTTPS, or Tailscale SSH failures are logged without blocking T3 Code or OpenSSH.

### `Tailscale auth key` (`tailscale_auth_key`, default `""`)

Optional pre-authentication key for unattended Tailscale login.

- In `persistent` mode, leave this blank to enroll through the interactive login link in the **Log** tab (5-minute timeout). Supply a pre-auth key for unattended login instead.
- In `ephemeral` mode, supply a reusable ephemeral pre-auth key.
- **Key rotation:** Pre-auth keys expire. In `persistent` mode, an enrolled node reuses its saved state. If the node key expires or you re-enroll, replace `Tailscale auth key` or clear it for interactive login, then restart. In `ephemeral` mode, replace `Tailscale auth key` before expiry so restarts enroll again.

### `Tailscale SSH` (`tailscale_ssh`, default `false`)

Enables native Tailscale SSH on the embedded userspace Tailscale node in both `persistent` and `ephemeral` modes.

- **Security:** Restrict [Tailscale SSH rules](https://tailscale.com/kb/1193/tailscale-ssh) for this node to `users: ["t3"]`. User `t3` can run any command as container `root` with `sudo` and no password. Give Tailscale SSH access only to people you trust with container `root`.
- Allow TCP port `22` to this node in your tailnet network policy. No host port mapping or SSH key is required.
- Enable `Tailscale SSH`, restart the add-on, and connect with `ssh t3@<node>` using the node's Tailscale name or IP address.
- The add-on reapplies `Tailscale SSH` when `tailscaled` restarts. Tailscale SSH sessions use the account's login shell and home directory (`/bin/bash` and `/data/ssh-home` for `t3`) instead of starting in `/homeassistant`.

### `SSH authorized key` (`ssh_authorized_key`, default `""`)

Enables OpenSSH for user `t3` on port `22223/tcp` when set to one valid single-line OpenSSH public key (`ssh-ed25519`, `ssh-rsa`, `ecdsa-sha2-nistp256/384/521`, `sk-ssh-ed25519@openssh.com`, or `sk-ecdsa-sha2-nistp256@openssh.com`) without key options.

- Leave blank to keep OpenSSH disabled. This setting is independent of `Tailscale SSH`.
- Private keys, multiple lines, and key options are rejected and leave OpenSSH stopped without blocking T3 Code.
- Root login, password authentication, keyboard-interactive authentication, and port forwarding are disabled.
- The OpenSSH host key persists at `/data/ssh/host_ed25519`.
- OpenSSH sessions start in `/homeassistant` as non-root user `t3` with persistent home `/data/ssh-home`. They do not inherit the T3 environment, installed providers, or Supervisor token.
- **Security:** User `t3` can run any command as container `root` with `sudo` and no password. Anyone with the matching private key can read all add-on secrets, change `/homeassistant`, and use the Docker socket when Protection Mode is off.
- To run a command as `root` in `/homeassistant` with the T3 environment, providers, and Supervisor token, use `sudo t3-user <command>`.
- Clearing `SSH authorized key` and restarting stops OpenSSH access.

### `APT packages` (`packages`, default `[]`)

Debian package names installed with `apt-get install --no-install-recommends` on startup before `Init commands` run. Provide one package name per entry without flags or shell syntax. Invalid or failing entries log by position and do not block startup.

### `Init commands` (`init_commands`, default `[]`)

Bash commands run in order as container `root` in `/homeassistant` after `APT packages` install. Failed commands log by position without printing secrets and do not block startup.

### `Environment variables` (`env_vars`, default `[]`)

Literal `name` and `value` pairs exported to T3 Code, providers, and T3 terminals (not SSH sessions). Reserved add-on and Supervisor variables (`HOME`, `PATH`, `USER`, `LOGNAME`, `SHELL`, `LANG`, `LC_ALL`, `EDITOR`, `NPM_CONFIG_PREFIX`, `T3*`, `SUPERVISOR*`, `HASSIO*`, `DOCKER*`, `BASH*`, `LD_*`) cannot be overridden.

## Network ports

| Port | Default host port | Description |
| --- | --- | --- |
| `3773/tcp` | `3773` | T3 Code web UI (HTTP or HTTPS) |
| `22223/tcp` | `22223` | OpenSSH server (requires `SSH authorized key`) |

Change host port mappings in the **Network** tab and restart the add-on. **Open Web UI** (`[PROTO:ssl]://[HOST]:[PORT:3773]`) uses the Home Assistant dashboard host and mapped host port for `3773/tcp`; `Pairing hostname` overrides only the LAN pairing link host.

## Independent server and provider upgrades

Home Assistant manages the add-on container image (`1.3.0`, seeded with T3 Code `0.1.18`). On first boot, the launcher copies the bundled seed runtime into `/data/t3/runtime/versions/`.

- **T3 server upgrades:** T3 Code manages its own server updates inside `/data/t3/runtime/versions/`. Updating or recreating the add-on container keeps the active T3 runtime version instead of reverting to the image seed.
- **Provider installations:** Install provider CLIs from a T3 terminal. Global npm packages install into `/data/home/.npm-global` and persist across container replacements:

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
- Bundled CLI tools available in T3 terminals include `ha`, `yq`, `jq`, `rg`, `fd`, `git`, `gh`, `python3` (`yaml`, `requests`, `jinja2`), `uv`, `node`, `npm`, `sqlite3`, `shellcheck`, `yamllint`, `mosquitto-clients`, `websocat`, `docker`, `cloudflared`, and `tailscale`.

## Backups and recovery

### Cold backups

The add-on uses `backup: cold`, which stops the add-on before backing up `/data`. Backups exclude caches (`home/.cache/*`, `home/.npm/*`, `t3/caches/*`) and preserve:

- `/data/t3`: T3 runtime versions, `runtime/service-state.json`, database, and settings
- `/data/home`: T3 home and installed provider CLIs (`/data/home/.npm-global`, `.local/bin`, `.opencode/bin`)
- `/data/ssh`: Persistent SSH host key
- `/data/ssh-home`: Persistent home for the separate SSH account
- `/data/tailscale`: Persistent Tailscale node state

### Recovery procedures

- **Damaged T3 runtime state:** If the log shows `Invalid T3 runtime state. Restore a cold backup before restarting.` or `T3 launcher failed. Check runtime state and restore a cold backup if damaged.`, the add-on stops without resetting data or silently downgrading. Restore a Home Assistant cold backup of the add-on before restarting.
- **Conflicting `service.env` override:** If the log shows `Remove the conflicting T3CODE_HOST override in service.env.` or `Remove the conflicting T3CODE_PORT override in service.env.`, remove `T3CODE_HOST` or `T3CODE_PORT` from `/data/t3/service.env` and restart.
- **Expired or missing pairing link:** Restart the add-on to print a new 5-minute pairing link in the **Log** tab. Alternatively, run `t3 auth pairing create --ttl 5m --base-url <origin>` in an existing T3 terminal.
- **Removing T3 Connect:** Run `t3 connect unlink` in a T3 terminal, clear `T3 Connect email` in **Configuration**, and restart.
- **Older non-root builds:** Startup rejects non-root-owned runtime directories. Back up the old installation and start with fresh data.
