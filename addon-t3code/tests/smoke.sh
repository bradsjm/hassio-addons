#!/bin/bash
# Verify the image using only disposable configuration, credentials and state.
set -euo pipefail
cd "$(dirname "$0")"
image=${1:?Specify the local image}
mode=${2:-}
data=$(docker volume create)
container=''
cleanup() {
  if [[ -n $container ]]; then docker rm -f "$container" >/dev/null; fi
  docker volume rm "$data" >/dev/null
}
trap cleanup EXIT
fixture() {
  docker run --rm -i -v "$data:/data" --entrypoint /bin/bash "$image" -eu "$@"
}
inside() { docker exec -i "$container" "$@"; }
agent() { inside /usr/local/bin/t3-user "$@"; }
start() {
  container=$(docker run -d --cpus=1 --memory=3g --tmpfs /homeassistant:uid=1000,mode=755 \
    -v "$data:/data" -p 127.0.0.1::3773 "$image")
  for _ in {1..180}; do
    if [[ $(docker inspect -f '{{.State.Running}}' "$container") != true ]]; then
      docker inspect -f 'Container stopped: exit {{.State.ExitCode}}' "$container" >&2
      exit 1
    fi
    if inside test -e /data/t3/.project-added && inside curl -fs http://localhost:3773/ -o /dev/null; then return; fi
    sleep 1
  done
  echo 'T3 did not become ready.' >&2
  exit 1
}
stop() {
  docker stop -t 30 "$container" >/dev/null
  docker rm "$container" >/dev/null
  container=''
}
project() {
  agent sqlite3 -readonly /data/t3/userdata/statev2.sqlite "SELECT project_id FROM projection_projects WHERE workspace_root='/homeassistant'"
}
# Simulate only hostname and port discovery, never an HA account.
pair() {
  port=$(docker port "$container" 3773/tcp | cut -d: -f2)
  link=$(inside env PORT="$port" bash -ec '
    function bashio::info.hostname(){ echo smoke; }
    function bashio::app.port(){ echo "$PORT"; }
    source /etc/s6-overlay/s6-rc.d/t3code-pairing/run')
  [[ $link == *"http://smoke.local:$port/pair#token="* ]]
}
fixture <<'SETUP'
install -d -o t3 -g t3 /data/t3
runuser -u t3 -- mkdir -p /data/t3/runtime/versions/.seed.interrupted
jq -n '{lan_access:true, env_vars:[{name:"TEST_LITERAL",value:"first\n$HOME\n"}], init_commands:["echo first >order", "false", "echo last >>order"]}' >/data/options.json
SETUP
if [[ $mode == --upgrade ]]; then
  fixture <<'SEED'
case $(uname -m) in x86_64) arch=amd64 ;; aarch64) arch=aarch64 ;; esac
download-t3code.sh 0.1.17 "$arch" /data/t3/runtime/versions
chown -R t3:t3 /data/t3
SEED
fi
start
original=$(project)
[[ -n $original && $original != *$'\n'* ]]
pair
if [[ $mode == --upgrade ]]; then
  agent t3 --version | grep -Fx 't3 v0.1.17'
  docker cp upgrade.mjs "$container:/tmp/upgrade.mjs"
  printf '%s' "$link" | agent timeout 180 node /tmp/upgrade.mjs
  for _ in {1..120}; do
    if inside jq -e '.activeVersion=="0.1.18" and .pending==null' /data/t3/runtime/service-state.json >/dev/null; then break; fi
    sleep 1
  done
  inside jq -e '.activeVersion=="0.1.18" and .pending==null' /data/t3/runtime/service-state.json
  agent t3 --version | grep -Fx 't3 v0.1.18'
  agent npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.11.0
  agent npm install -g @opencode/cli@2.6.6
  pair
  printf '%s' "$link" | agent timeout 180 node /tmp/upgrade.mjs providers
  agent pi --version | grep -F 1.12.0
  agent opencode --version | grep -F 2.6.7
  agent npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.12.0
  agent npm install -g @opencode/cli@2.6.7
  agent pi --version
  agent opencode --version
  stop
  start
  [[ $(project) == "$original" ]]
  agent t3 --version | grep -Fx 't3 v0.1.18'
  agent pi --version
  agent opencode --version
  exit 0
fi
agent bash -eu <<'CHECK'
[[ $EUID != 0 && $PWD == /homeassistant && $TEST_LITERAL == $'first\n$HOME\n' ]]
[[ $(<order) == $'first\nlast' ]]
for tool in rg fd ha docker mosquitto_pub uv python yq jq gh git websocat ssh tailscale; do command -v "$tool"; done
ha core check --help >/dev/null
printf 'a: {b: 2}\n' | yq -o json '.a' | jq -e '.b==2'
python -c 'import yaml, requests, jinja2'
[[ $(sqlite3 :memory: 'SELECT 1') == 1 ]]
printf '#!/bin/bash\ntrue\n' | shellcheck -
CHECK
printf '%s' "${link##*#token=}" | docker run --rm -i --network host --entrypoint curl "$image" -fsS \
  --data-urlencode subject_token@- -d 'grant_type=urn:ietf:params:oauth:grant-type:token-exchange&subject_token_type=urn:t3:params:oauth:token-type:environment-bootstrap&requested_token_type=urn:ietf:params:oauth:token-type:access_token' \
  "http://127.0.0.1:$port/oauth/token" | jq -e '.access_token|length>0'
inside test ! -S /run/docker.sock
inside bash -ec '! pgrep -x tailscaled && ! pgrep -x sshd'
stop

# Keep known_hosts across key changes to check the server identity.
fixture <<'KEYS'
for key in first second; do ssh-keygen -q -t ed25519 -N '' -f /data/$key; done
KEYS
for key in first second invalid blank; do
  fixture -c '
    key=""
    case $1 in first|second) key=$(<"/data/$1.pub");; invalid) key=invalid;; esac
    jq -n --arg key "$key" "{lan_access:false, ssh_authorized_key:\$key}" >/data/options.json
  ' -- "$key"
  start
  inside bash -ec '! curl -fs --noproxy "*" --max-time 3 "http://$(hostname -i):3773/" -o /dev/null'
  if [[ $key == first || $key == second ]]; then
    ssh_opts=(-p 22223 -o BatchMode=yes -o UserKnownHostsFile=/data/known_hosts)
    inside ssh "${ssh_opts[@]}" -o StrictHostKeyChecking=accept-new -i "/data/$key" t3@localhost \
      'test "$PWD" = /homeassistant && test "$(npm prefix -g)" = /data/home/.npm-global'
    if [[ $key == second ]] && inside ssh "${ssh_opts[@]}" -i /data/first t3@localhost true; then exit 1; fi
  else
    inside bash -ec '! pgrep -x sshd'
  fi
  stop
done

# Exercise ownership and the socket group without the host Docker daemon.
docker run --rm --network none --tmpfs /data --tmpfs /homeassistant --entrypoint /bin/bash "$image" -ec '
chmod 755 /homeassistant
init=/etc/s6-overlay/s6-rc.d/init-t3code/run
echo "{}" >/data/options.json
if bash "$init"; then exit 1; fi
test "$(stat -c%u /homeassistant)" = 0
chown 1021 /homeassistant
bash "$init"
echo "{\"packages\":[\"invalid package\"]}" >/data/options.json
function apt-get(){ return 0; }
export -f apt-get
bash "$init"
t3-user touch test
t3-user ha core check --help >/dev/null
python3 -c "import socketserver,http.server,os
class Handler(http.server.BaseHTTPRequestHandler):
 def log_message(self,*args): pass
 def do_HEAD(self): self.send_response(200);self.end_headers()
 def do_GET(self): self.do_HEAD();self.wfile.write(b\"{}\")
s=socketserver.UnixStreamServer(\"/run/docker.sock\",Handler)
os.chown(s.server_address,0,1177)
os.chmod(s.server_address,0o660)
s.serve_forever()" &
for _ in {1..50}; do [[ -S /run/docker.sock ]] && break; sleep 0.1; done
bash "$init"
t3-user docker version >/dev/null
'
