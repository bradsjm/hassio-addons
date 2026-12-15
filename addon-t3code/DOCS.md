# T3 Code

This app runs a headless [T3 Code](https://github.com/pingdotgg/t3code) server. You use it from another T3 Code app (desktop, web, or mobile) as a remote environment. The app has no Home Assistant sidebar panel.

## Install and pair

Home Assistant builds the image on your machine. Allow about 1.4 GB for the image and extra space for the build. The build can take more than 10 minutes on a small machine.

1. Install and start the app.
2. Open the **Log** tab. Find `Pair URL`, not the server's internal `Connection string`.
3. Within 15 minutes, open the full URL in a browser on your network. Include the `#token=` part. In the desktop or mobile app, you can instead add the URL under **Settings > Environments**.
4. In T3 Code, open **Settings > Providers**. Set up Claude Code, Codex, or another agent.
5. Add `/homeassistant` as a project.
6. Turn off **Log pairing link** after you pair your devices. This stops new links, but does not erase old log entries or command output.

### If you cannot connect

- **Pairing token only:** The app could not determine the server address. Replace the placeholders in `http://<Home Assistant address>:<port>/pair#token=<token>` with your host address, mapped port (default `3773`), and token. Alternatively, set **Public URL** and restart the app.
- **Wrong address:** Set **Public URL** to the address that reaches T3 Code, not the Home Assistant dashboard. The hosted web app at `app.t3.codes` requires HTTPS. On a local HTTP network, use the pairing link directly or use the desktop or mobile app.
- **Missing or expired link:** Create a link from a paired client in **Settings > Sharing & access**. Otherwise, enable **Log pairing link** and restart the app. If startup took more than 3 minutes, check the server log before you restart.

## T3 Connect

T3 Connect gives devices on your T3 account remote access without port forwarding. It works independently of **Log pairing link** and **Public URL**. Allow outbound HTTPS and TCP and UDP port 7844. The app includes the cloudflared relay client.

**Keep the log private.** Anyone who uses the sign-in code can link this server to their account and control Home Assistant. Only start setup if you trust everyone who can read the log. In T3 Code, enable **Settings > Sharing & access > Require approval for new devices**.

1. Set **T3 Connect** to `link`, save, and restart the app.
2. Open **Log**. Use the T3 Connect URL and code to sign in on another device. If T3 already has a valid sign-in, it can skip this step. Local access remains available during setup.
3. After authorization, set **T3 Connect** to `unchanged` and restart the app. Sign in to the same account on your other devices. Check **Settings > Environments** to confirm the connection.

If the code expires, restart with `link` to retry. Each start requests at most one code. Leaving `link` selected can enable remote access again after a disconnect.

To disconnect, choose `unlink` and restart. This keeps the CLI sign-in. If the command fails, the app stops before the server can reopen the tunnel. Check the log and retry. If T3 cannot remove the remote record, deregister the host in your T3 account. Return the option to `unchanged` after disconnection.

## Access that the agents have

Agents run as root inside the app container. They have:

| Access | Path or API |
|---|---|
| Home Assistant configuration, read and write | `/homeassistant` |
| Configuration folders of all apps, read and write | `/app_configs` |
| Local apps folder, read and write | `/local_apps` |
| Shared folder, read and write | `/share` |
| Certificates, read only | `/ssl` |
| Home Assistant Core API as an administrator | `http://supervisor/core/api` |
| Supervisor API with the `manager` role | `http://supervisor` |

Both APIs use the token in the `SUPERVISOR_TOKEN` environment variable. With this access, an agent can change or delete your configuration, restart Home Assistant, and manage other apps. The app needs this access because its purpose is to let agents work on Home Assistant.

Anyone who pairs with the server gets the same access. Treat a pairing link as a password.

## Options

| Option | Default | Description |
|---|---|---|
| **Log pairing link** | on | Requests one link at each start. If the address is unknown, the log shows a token instead. Both expire after 15 minutes. |
| **Public URL** | empty | The HTTP or HTTPS address for pairing, for example `https://t3.example.com`. Do not include a path. Leave blank to use the host IPv4 address and mapped port. |
| **T3 Connect** | `unchanged` | Keep the current state, request remote access with `link`, or disconnect with `unlink`. |
| **Server log level** | `info` | The minimum level for server logs: `trace`, `debug`, `info`, `warn`, or `error`. This does not hide pairing links. |
| **Send usage data** | on | Allows T3 Code to send usage events and relay connection diagnostics. See [T3 Code telemetry](https://github.com/pingdotgg/t3code/blob/main/docs/user/telemetry.md) for independent opt-outs. |
| **Environment variables** | empty | Variables for T3 Code, its agents, and init commands. Home Assistant stores the values as plain text. |
| **Debian packages** | empty | Packages to install at each start, for example `build-essential`. Use one package name per entry. |
| **Init commands** | empty | Shell commands that run as root in `/data/home` after package installation, before the server starts. |

Notes:

- **Environment variables** cannot override `PATH`, `HOME`, `T3CODE_HOME`, `T3CODE_HOST`, `T3CODE_PORT`, `T3CODE_IMAGE_VERSION`, `T3CODE_LOG_LEVEL`, `T3CODE_TELEMETRY_ENABLED`, `SUPERVISOR_TOKEN`, or `HASSIO_TOKEN`. The app logs a warning and ignores these entries.
- If provider checks time out on a slow machine, add an environment variable such as `T3CODE_CODEX_PROBE_TIMEOUT_MS` with the value `60000`.
- If package installation or an init command fails, startup continues. A command that never exits blocks startup. The log identifies commands by number. Check their output for sensitive data before you share logs.
- Each start creates a new container. To reduce startup time, install tools in the persistent home directory when possible. See [Data and backups](#data-and-backups).

To change the port, use the **Network** section of the app configuration.

## Included tools

- Node.js 24 with npm and npx, and Python 3 with pip, venv, and uv
- Git, git-lfs, the GitHub CLI (`gh`), OpenSSH client, and patch
- ripgrep (`rg`), fd, jq, yq, curl, wget, unzip, zip, and less

The agent CLIs (Claude Code, Codex, and others) are not in the image. T3 Code installs and updates them in the home directory.

## Updates

The app version is the T3 Code release in the image. A T3 Code client and its servers must use compatible versions.

- If your client is newer than the server, select **Update server** under **Settings > Environments**. The server downloads the new release to its data folder and restarts.
- An app update selects a newer bundled release unless T3 Code already tried that release and the update failed. In that case, the app keeps the previous release. If it is missing, restore a backup with that release or install a newer app release.
- If a client update is in progress, the launcher finishes that update or restores the previous database first. After a restore, the app can stop if the old image supplied the previous release. Start the app again to select the newer bundled release. The app will not retry a release that failed.
- If a newer active release is missing or incomplete, startup stops to avoid a downgrade. Restore a backup with that release or install an app image with the same or a newer release.

## Data and backups

The app backs up these data folders except for the `t3/caches`, `home/.cache`, and `home/.npm` caches:

- `/data/t3`: T3 Code database, settings, secrets, worktrees, and releases that a client installed.
- `/data/home`: the home directory. It holds agent logins, git and SSH configuration, and tools that agents install with `npm install -g`, `uv tool install`, or their own installers.

Home Assistant stops the app during a backup, so the database copy is consistent. T3 Code continues active threads after the restart.

After a restore, use the T3 Code release that last opened the database or a newer release. An older release might not support the database.

## Known limits

- **Memory:** agents share the memory of the container with the server. If an agent uses too much memory, the system can stop the whole app. The Supervisor watchdog starts the app again if you enabled it.
- **Addresses:** T3 Code can show the internal Docker address of the container as a connection address. Use the address of your Home Assistant machine.
- **Preview browser:** it runs without the Chrome sandbox, because the server runs as root.
- **Image build:** the app is built on your machine. There is no pre-built image.
- **AppArmor:** the app uses the default Docker profile, not a custom profile.

## Support

Report problems with this app at <https://github.com/bradsjm/hassio-addons/issues>. Report problems with T3 Code itself at <https://github.com/pingdotgg/t3code/issues>.

This app is not supported or endorsed by T3 Tools. T3 Code is MIT licensed. This app is MIT licensed.
