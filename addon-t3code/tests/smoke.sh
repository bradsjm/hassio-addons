#!/usr/bin/env bash
# ==============================================================================
# Smoke test for the T3 Code app image.
# Usage: tests/smoke.sh <image-ref>
#
# Contract: the image starts the T3 Code server as root under s6 with the app
# options applied, without a Supervisor.
# Defects this detects: the server does not start or listen, an option does not
# reach the server or the init commands, an env_vars entry overrides a variable
# the app owns or breaks the setup script, a failed init command stops the
# later ones or the server, a harness tool is missing, or no pairing link is
# logged.
# No other test covers this: the repository has no other test for this app.
# ==============================================================================

set -euo pipefail

image=${1:?usage: smoke.sh <image-ref>}
# Docker volume that takes the place of the /data folder of the app.
volume="t3code-smoke-$$"
# Container under test, set after it starts.
container=""

# Print the failure, the container log, and stop.
fail() {
  echo "FAIL: $*" >&2
  [[ -z "${container}" ]] || docker logs "${container}" 2>&1 | tail -n 60 >&2
  exit 1
}

# Remove the container and the volume.
cleanup() {
  [[ -z "${container}" ]] || docker rm -f "${container}" > /dev/null
  docker volume rm "${volume}" > /dev/null
}
trap cleanup EXIT

# Run a command in the container under test.
in_container() {
  docker exec "${container}" "$@"
}

docker volume create "${volume}" > /dev/null

# T3CODE_PORT is a variable the app owns. If the app let env_vars change it,
# the server would not listen on 3773 and the HTTP check would fail.
# UID is read-only in bash, and count is a variable of the setup script. If the
# setup script set them in its own shell, it would stop or skip SMOKE_VAR.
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
    {"name": "T3CODE_PORT", "value": "1"}
  ],
  "packages": ["tree"],
  "init_commands": [
    "echo first > /data/init-order",
    "exit 7",
    "echo second >> /data/init-order",
    "echo \"$SMOKE_VAR\" > /data/init-env"
  ]
}
JSON

container=$(docker run -d -v "${volume}:/data" "${image}")

# Request the web app on the network address of the container, as another
# device does. A server that listens on loopback only does not answer there.
server_answers() {
  in_container bash -c 'curl --fail --silent --output /dev/null --max-time 5 "http://$(hostname -i):3773/"'
}

# The first start installs a package and runs database migrations.
for _ in $(seq 150); do
  if server_answers; then
    break
  fi
  [[ "$(docker inspect -f '{{.State.Running}}' "${container}")" == "true" ]] || fail "the container stopped"
  sleep 2
done
server_answers || fail "the server did not answer on port 3773 within 300 s"

# Environment of the server process, one variable on each line. The process is
# matched by its exact arguments: the text of this probe is in the command line
# of its own shell.
server_env=$(in_container bash -c '
  for cmdline in /proc/[0-9]*/cmdline; do
    mapfile -d "" -t args < "${cmdline}" 2> /dev/null || continue
    if [[ "${args[0]:-}" == */t3 && "${args[1]:-}" == serve && ${#args[@]} -eq 2 ]]; then
      tr "\0" "\n" < "${cmdline%cmdline}environ"
      echo "SERVER_UID=$(stat -c %u "${cmdline%/cmdline}")"
      exit 0
    fi
  done
  exit 1') || fail "no T3 Code server process found"

grep -qx "SMOKE_VAR=smoke value" <<< "${server_env}" || fail "env_vars entry did not reach the server"
grep -qx "T3CODE_TELEMETRY_ENABLED=false" <<< "${server_env}" || fail "telemetry option did not reach the server"
grep -qx "T3CODE_PORT=3773" <<< "${server_env}" || fail "env_vars changed a variable the app owns"
grep -qx "SERVER_UID=0" <<< "${server_env}" || fail "the server does not run as root"

[[ "$(in_container cat /data/init-order)" == $'first\nsecond' ]] \
  || fail "init commands did not all run in order after a failed command"
[[ "$(in_container cat /data/init-env)" == "smoke value" ]] \
  || fail "env_vars entry did not reach the init commands"
in_container tree --version > /dev/null || fail "the package from the packages option is not installed"

[[ "$(in_container node --version)" == v24.* ]] || fail "Node.js 24 is not installed"
# Tools that agent harnesses call.
for tool in npm npx rg fd git git-lfs gh jq uv uvx yq python3 ssh curl unzip ps t3; do
  in_container bash -c "command -v ${tool}" > /dev/null || fail "missing tool: ${tool}"
done

# The pairing step runs after the server answers.
for _ in $(seq 60); do
  if docker logs "${container}" 2>&1 | grep -q "http://smoke.invalid:3773/pair#token="; then
    echo "PASS: T3 Code answers on port 3773 with options applied"
    exit 0
  fi
  sleep 2
done
fail "no pairing link with the public URL in the log"
