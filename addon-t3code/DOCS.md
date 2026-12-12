# T3 Code

This app runs a headless [T3 Code](https://github.com/pingdotgg/t3code) server. You use it from another T3 Code app (desktop, web, or mobile) as a remote environment. The app has no Home Assistant sidebar panel.

## Install and pair

1. Install the app. Home Assistant builds the image on your machine. The image uses about 1 GB of disk space, and the build can take more than 10 minutes on a small machine.
2. Start the app.
3. Open the **Log** tab of the app. Wait for the line `Pair URL: http://...`.
4. Open the pair URL in a browser on your network within 15 minutes. Or, in a T3 Code desktop or mobile app, open **Settings > Environments**, add an environment, and enter the URL.
5. In the T3 Code app, open **Settings > Providers** and set up Claude Code, Codex, or another agent. T3 Code installs the agent on the server and starts its sign-in.
6. Add `/homeassistant` as a project.

To pair another device later, restart the app for a new link, or create a link from a paired client in **Settings > Sharing & access**.

After you paired your devices, turn off the **Log pairing link** option. Then the app log does not contain pairing links, and you can share the log safely.

The hosted web app at `app.t3.codes` requires HTTPS. Over plain HTTP on your network, use the pair URL directly, or the desktop or mobile app.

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
| **Log pairing link** | on | Writes a pairing link to the app log at each start. The link expires after 15 minutes. |
| **Public URL** | empty | The address in the pairing link, for example `https://t3.example.com`. Empty uses the Home Assistant host address and the mapped port. |
| **Log level** | `info` | The minimum level of server log entries: `trace`, `debug`, `info`, `warn`, or `error`. |
| **Usage data** | on | T3 Code sends product usage events to T3 Tools. Turn this off to stop them. See the [T3 Code telemetry documentation](https://github.com/pingdotgg/t3code/blob/main/docs/user/telemetry.md). |
| **Environment variables** | empty | Variables for the T3 Code server, its agents, and the init commands. Values are stored in the app options as plain text. |
| **Packages** | empty | Debian packages to install at each start, for example `build-essential`. |
| **Init commands** | empty | Shell commands to run as root at each start, after the packages and before the server starts. |

Notes:

- The app sets `PATH`, `HOME`, `T3CODE_HOME`, `T3CODE_HOST`, `T3CODE_PORT`, `T3CODE_IMAGE_VERSION`, `SUPERVISOR_TOKEN`, and `HASSIO_TOKEN`. An **Environment variables** entry with one of these names is ignored, and the log shows a warning.
- If provider checks time out on a slow machine, add an environment variable such as `T3CODE_CODEX_PROBE_TIMEOUT_MS` with the value `60000`.
- A failed package installation or init command writes an error to the log. The server still starts.
- An init command that does not exit blocks the start of the server.
- The container is new at each start. Packages are installed again each time, so many packages make the start slower. Tools that agents install in the home directory stay installed, see [Data and backups](#data-and-backups).

To change the port, use the **Network** section of the app configuration.

## Included tools

Node.js 24 with npm and npx, Python 3 with pip, venv, and uv, git, git-lfs, the GitHub CLI (`gh`), OpenSSH client, ripgrep (`rg`), fd, jq, yq, curl, wget, unzip, zip, less, and patch.

The agent CLIs (Claude Code, Codex, and others) are not in the image. T3 Code installs and updates them in the home directory.

## Updates

The app version is the T3 Code release in the image. A T3 Code client and its servers must use compatible versions.

- When your T3 Code app is newer than the server, use **Update server** in **Settings > Environments** of the T3 Code app. The server downloads the new release to its data folder and restarts.
- An update of this app moves the server to the release in the new image. It never moves the server to an older release than the one that is active.

## Data and backups

All state is in the data folder of the app and is part of its backups:

- `/data/t3`: T3 Code database, settings, secrets, worktrees, and releases that a client installed.
- `/data/home`: the home directory. It holds agent logins, git and SSH configuration, and tools that agents install with `npm install -g`, `uv tool install`, or their own installers.

Home Assistant stops the app during a backup, so the database copy is consistent. T3 Code continues active threads after the restart.

If you restore a backup that is older than the T3 Code release that last used the database, the server can fail to start or behave incorrectly. Update the server to that release or a newer one.

## Known limits

- **Memory:** agents share the memory of the container with the server. If an agent uses too much memory, the system can stop the whole app. The Supervisor watchdog starts the app again if you enabled it.
- **Addresses:** T3 Code can show the internal Docker address of the container as a connection address. Use the address of your Home Assistant machine.
- **Preview browser:** it runs without the Chrome sandbox, because the server runs as root.
- **Image build:** the app is built on your machine. There is no pre-built image.
- **AppArmor:** the app uses the default Docker profile, not a custom profile.

## Support

Report problems with this app at <https://github.com/bradsjm/hassio-addons/issues>. Report problems with T3 Code itself at <https://github.com/pingdotgg/t3code/issues>.

This app is not supported or endorsed by T3 Tools. T3 Code is MIT licensed. This app is MIT licensed.
