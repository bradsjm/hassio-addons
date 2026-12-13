# T3 Code

[T3 Code](https://github.com/pingdotgg/t3code) is an app for coding agents such as Claude Code and Codex. This app runs a headless T3 Code server inside Home Assistant. Add it as a remote environment in the T3 Code desktop, web, or mobile app, and your agents work on the Home Assistant machine.

The agents run as root with read and write access to the Home Assistant configuration, the app configuration folders, and the Home Assistant APIs. Install this app only if you want coding agents to have that access.

This app is not supported or endorsed by T3 Tools.

Each start checks for a newer stable release by default. You can select nightly builds, restrict CPU use and stop T3 Code when memory use stays high.

See [DOCS.md](DOCS.md) for setup, options, and limits.
