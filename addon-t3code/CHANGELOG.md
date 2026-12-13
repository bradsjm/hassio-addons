# Changelog

## Unreleased

- Check for stable or nightly updates at startup.
- Add CPU affinity and a memory stop threshold.
- Stop the app if the launcher dies unexpectedly.

## 0.1.15

- First release, with T3 Code 0.1.15.
- Headless T3 Code server on port 3773, paired from another T3 Code app.
- Agents run as root with read and write access to the Home Assistant configuration and the Home Assistant APIs.
- Options for the pairing link, log level, usage data, environment variables, packages, and init commands.
