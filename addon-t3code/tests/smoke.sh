#!/usr/bin/env bash
# ==============================================================================
# Smoke test for the T3 Code app image.
# Usage: tests/smoke.sh <image-ref>
#
# Contract: s6 starts the server as root, applies options, and logs one usable
# pairing link without a Supervisor. Init commands run in order despite failure.
# Defects: user tools or proxies break startup or pairing, variables lose data
# or override app settings, command text leaks, or an included tool is missing.
# Only this test checks server and launcher loss with real startup options.
# A detached server must not survive the launcher or lose workspace data.
# ==============================================================================

set -euo pipefail

image=${1:?usage: smoke.sh <image-ref>}
volume=$(docker volume create)
container=""

# Do not print the container log on failure. It contains the pairing credential.
fail() {
  echo "FAIL: $*" >&2
  exit 1
}

cleanup() {
  [[ -z "${container}" ]] || docker rm -f "${container}" > /dev/null
  docker volume rm "${volume}" > /dev/null
}
trap cleanup EXIT

# UID is read-only in bash. The app must not apply user variables to the setup
# shell. A shadow t3 and an unreachable proxy must not affect local pairing.
docker run --rm -i -v "${volume}:/data" --entrypoint sh "${image}" -c 'cat > /data/options.json' << 'JSON'
{
  "log_pairing_link": true,
  "public_url": "http://smoke.invalid:3773/",
  "log_level": "info",
  "telemetry": false,
  "env_vars": [
    {"name": "UID", "value": "5"},
    {"name": "count", "value": "0"},
    {"name": "SMOKE_VAR", "value": "smoke value"},
    {"name": "SMOKE_EMPTY", "value": ""},
    {"name": "SMOKE_NEWLINE", "value": "line\n\n"},
    {"name": "http_proxy", "value": "http://127.0.0.1:1"},
    {"name": "T3CODE_LOG_LEVEL", "value": "invalid"},
    {"name": "T3CODE_TELEMETRY_ENABLED", "value": "true"},
    {"name": "T3CODE_PORT", "value": "1"}
  ],
  "packages": ["tree"],
  "init_commands": [
    "ln -s /bin/false \"$HOME/.local/bin/t3\"",
    "echo first > /data/init-order; : smoke-secret-7c48; exit 7",
    "echo second >> /data/init-order",
    "printf '%s\\0' \"$SMOKE_VAR\" \"${SMOKE_EMPTY-unset}\" \"$SMOKE_NEWLINE\" > /data/init-env"
  ]
}
JSON

container=$(docker run -d --add-host api.github.com:127.0.0.1 -v "${volume}:/data" "${image}")

# Follow startup once. The pairing event comes after package installation,
# migrations and server readiness. Docker closes the stream if the app stops.
deadline=$((SECONDS + 420))
pairing_pattern='http://smoke\.invalid:3773/pair#token=([^[:space:][:cntrl:]]+)'
token=""
while ((SECONDS < deadline)) && IFS= read -r -t "$((deadline - SECONDS))" line; do
  [[ "${line}" != *smoke-secret-7c48* ]] || fail "init command text leaked into the log"
  if [[ "${line}" =~ ${pairing_pattern} ]]; then
    token=${BASH_REMATCH[1]}
    break
  fi
done < <(exec docker logs --follow "${container}" 2>&1)
[[ -n "${token}" ]] || fail "no pairing link with the public URL before exit or timeout"

# Run the checks together so the environment never leaves the container.
docker exec -i "${container}" bash -seu << 'CHECK'
fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# A server that listens on loopback only does not answer on this address.
curl --fail --silent --output /dev/null --max-time 5 "http://$(hostname -i):3773/" \
  || fail "the server did not answer on port 3773"
[[ "$(command -v t3)" == "${HOME}/.local/bin/t3" ]] || fail "no shadow t3 on PATH"
[[ "$(cat /data/init-order)" == $'first\nsecond' ]] || fail "init commands did not continue in order"
mapfile -d '' -t init_env < /data/init-env
[[ ${#init_env[@]} -eq 3 && "${init_env[0]}" == "smoke value" &&
   "${init_env[1]}" == "" && "${init_env[2]}" == $'line\n\n' ]] \
  || fail "init commands did not receive the exact environment values"

tree --version > /dev/null || fail "the configured package is missing"
[[ "$(node --version)" == v24.* ]] || fail "Node.js 24 is not installed"
for tool in npm npx rg fd git git-lfs gh jq uv uvx yq python3 ssh curl unzip ps; do
  command -v "${tool}" > /dev/null || fail "missing tool: ${tool}"
done

# Match the server, not the launcher. Keep the NUL delimiters between values.
for cmdline in /proc/[0-9]*/cmdline; do
  mapfile -d '' -t args 2>/dev/null < "${cmdline}" || continue
  [[ "${args[0]:-}" == */t3 && "${args[1]:-}" == serve && ${#args[@]} -eq 2 ]] || continue
  [[ "$(stat -c %u "${cmdline%/cmdline}")" == 0 ]] || fail "the server does not run as root"
  mapfile -d '' -t server_env < "${cmdline%cmdline}environ"
  for expected in 'SMOKE_VAR=smoke value' 'SMOKE_EMPTY=' $'SMOKE_NEWLINE=line\n\n' \
    'http_proxy=http://127.0.0.1:1' 'T3CODE_LOG_LEVEL=Info' \
    'T3CODE_TELEMETRY_ENABLED=false' 'T3CODE_PORT=3773'; do
    for entry in "${server_env[@]}"; do
      [[ "${entry}" != "${expected}" ]] || continue 2
    done
    fail "wrong server environment: ${expected%%=*}"
  done
  exit 0
done
fail "no T3 Code server process found"
CHECK

# Check all startup output, including lines after the link. Do not pass the
# token to another process or print the log if it contains a duplicate.
startup_log=$(docker logs "${container}" 2>&1)
[[ "${startup_log}" == *"/pair#token=${token}"* &&
   "${startup_log#*'/pair#token='}" != *'/pair#token='* &&
   "${startup_log#*"${token}"}" != *"${token}"* ]] || fail "expected one pairing link and no extra copy of the token"

inside() { docker exec "${container}" "$@"; }
identity=$(inside cat /data/t3/userdata/environment-id)
[[ -n "$identity" ]] || fail 'empty environment identity'
inside sh -ec '
  echo retained > /data/home/workspace-probe
  jq ".log_pairing_link=false | .packages=[] | .init_commands=[]" /data/options.json > /data/next
  mv /data/next /data/options.json
'

# Synchronize with the final sleep after the pairing service finishes logging.
docker exec -i "$container" sh -e <<'PREPARE'
mkfifo /data/pairing-done
cat > /data/home/.local/bin/sleep <<'SLEEP'
#!/bin/sh
if [ "$1" = infinity ]; then echo done > /data/pairing-done; fi
exec /bin/sleep "$@"
SLEEP
chmod +x /data/home/.local/bin/sleep
PREPARE

# Simulate a Supervisor restart after an abnormal container exit.
for victim in server launcher; do
  inside bash -ec '
    pid=$(jq -er .pid /data/t3/userdata/server-runtime.json)
    if [[ $1 == launcher ]]; then pid=$(ps -o ppid= -p "$pid" | tr -d " "); fi
    [[ $pid -gt 1 ]] && kill -KILL "$pid"
  ' bash "$victim"
  # The emulated engine can lose a wait notification during rapid shutdown.
  if ! status=$(timeout -k 2 30 docker wait "$container"); then
    [[ $(docker inspect -f '{{.State.Status}}' "$container") == exited ]] || fail "$victim loss left the app running"
    status=$(docker inspect -f '{{.State.ExitCode}}' "$container")
  fi
  [[ $status != 0 ]] || fail "$victim loss reported success"
  docker start "$container" >/dev/null
  inside timeout 90 curl -qfs --max-time 3 --retry 90 --retry-all-errors --retry-delay 1 http://127.0.0.1:3773/ >/dev/null || fail 'restart failed'
  inside bash -ec '
    pid=$(jq -er .pid /data/t3/userdata/server-runtime.json)
    launcher=$(pgrep -f "[/]t3 __service-launcher$")
    [[ $launcher =~ ^[0-9]+$ && $(pgrep -P "$launcher" -x t3) == "$pid" ]]
    [[ $(cat /data/home/workspace-probe) == retained ]]
  ' || fail 'wrong server ownership or workspace lost'
  [[ $(inside cat /data/t3/userdata/environment-id) == "$identity" ]] || fail 'identity changed'
  inside timeout 20 cat /data/pairing-done >/dev/null || fail 'pairing service did not finish'
  since=$(docker inspect -f '{{.State.StartedAt}}' "$container")
  restart_log=$(docker logs --since "$since" "$container" 2>&1)
  [[ $restart_log != *'token='* && $restart_log != *'Pairing token'* ]] || fail 'pairing credential logged on restart'
done
echo 'PASS: options, pairing, crash recovery and persistence'
