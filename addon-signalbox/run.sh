#!/usr/bin/with-contenv bashio
set -euo pipefail

# An explicit browser origin takes precedence over the local network address.
SIGNALBOX_PUBLIC_URL=$(bashio::config public_url)
if [[ -z $SIGNALBOX_PUBLIC_URL || $SIGNALBOX_PUBLIC_URL == null ]]; then
  # Supervisor supplies the host name and the external port, not the container port.
  if ! host=$(bashio::info.hostname) || ! port=$(bashio::app.port 8080) ||
     [[ -z $host || $host == null || -z $port || $port == null ]]; then
    bashio::log.error 'Could not detect public_url because the Home Assistant hostname or mapped host port for 8080/tcp is unavailable. Map port 8080/tcp in the Network tab or set public_url in the add-on configuration, then restart the add-on.'
    exit 1
  fi
  if [[ $host != *.* ]]; then
    host+=.local
  fi
  SIGNALBOX_PUBLIC_URL="http://$host:$port"
  bashio::log.info "public_url is not set; using automatic URL: ${SIGNALBOX_PUBLIC_URL}"
fi

# Match DNS labels or a bracketed IPv6 host and an optional decimal port.
label='[[:alnum:]]([[:alnum:]-]{0,61}[[:alnum:]])?'
# Keep the port as the last capture for range validation.
origin="^https?://($label(\\.$label)*|\\[[[:xdigit:]:.]+\\])(:([0-9]{1,5}))?$"
if [[ ! $SIGNALBOX_PUBLIC_URL =~ $origin ]] ||
   { [[ -n ${BASH_REMATCH[6]:-} ]] && (( 10#${BASH_REMATCH[6]} < 1 || 10#${BASH_REMATCH[6]} > 65535 )); }; then
  bashio::log.error 'public_url must be an HTTP or HTTPS origin with a hostname and optional port, without credentials, path, query, or fragment. Update public_url and restart the add-on.'
  exit 1
fi

# Reject missing options before Signalbox can open its first-run setup page.
SIGNALBOX_ADMIN_PASSWORD=$(bashio::config admin_password)
if [[ -z $SIGNALBOX_ADMIN_PASSWORD || $SIGNALBOX_ADMIN_PASSWORD == null ]]; then
  bashio::log.error 'admin_password is required. Set a non-empty admin_password in the add-on configuration and restart the add-on.'
  exit 1
fi

# Supervisor mounts this socket only outside Protection Mode.
socket=/run/docker.sock
if [[ ! -S $socket ]]; then
  bashio::log.error 'Docker socket /run/docker.sock is not available. Disable Protection Mode for Signalbox, verify Docker API access is enabled, and restart the add-on.'
  exit 1
fi
# Use the mounted socket's numeric group without changing host permissions.
if ! gid=$(stat -c %g "$socket"); then
  bashio::log.error 'Could not read the group ID of /run/docker.sock. Check Protection Mode and Docker socket permissions, then restart the add-on.'
  exit 1
fi
# Run the probe and the gateway with identical credentials.
as_signalbox=(setpriv --reuid=65532 --regid=65532 --groups="$gid" --no-new-privs)
# Check the response body as well as the HTTP status.
if ! reply=$("${as_signalbox[@]}" curl -fsS --max-time 5 --unix-socket "$socket" http://localhost/_ping); then
  bashio::log.error 'Could not reach the Home Assistant Docker daemon at /run/docker.sock as user 65532. Disable Protection Mode for Signalbox, verify Docker is running and accessible, and restart the add-on.'
  exit 1
fi
if [[ $reply != OK ]]; then
  bashio::log.error 'Home Assistant Docker daemon ping at /run/docker.sock did not return OK. Check Protection Mode and Docker daemon health, then restart the add-on.'
  exit 1
fi

# Keep the database and key separate from Supervisor's options file.
export SIGNALBOX_DATA_DIR=/data/signalbox
install -d -m 0700 -o 65532 -g 65532 "$SIGNALBOX_DATA_DIR"
# Use the same daemon that passed the startup check.
export DOCKER_HOST="unix://$socket"
# Serve both endpoints on the configured container port.
export SIGNALBOX_PORT=8080
# Read the validated severity before exporting the bootstrap password.
SIGNALBOX_LOG_LEVEL=$(bashio::config log_level)
export SIGNALBOX_LOG_LEVEL SIGNALBOX_PUBLIC_URL SIGNALBOX_ADMIN_PASSWORD
exec "${as_signalbox[@]}" signalbox serve
