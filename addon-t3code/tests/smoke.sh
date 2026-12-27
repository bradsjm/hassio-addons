#!/bin/bash
# Verify the image using only disposable configuration, credentials and state.
set -euo pipefail
cd "$(dirname "$0")"
image=${1:?Specify the local image}
mode=${2:-}
if (( $# > 2 )) || [[ -n $mode && $mode != --upgrade ]]; then
  echo "Usage: $0 IMAGE [--upgrade]" >&2
  exit 2
fi
data=$(docker volume create)
container=''
ssl=$(docker volume create)
cleanup() {
  if [[ -n $container ]]; then docker rm -f "$container" >/dev/null; fi
  docker volume rm "$data" "$ssl" >/dev/null
}
trap cleanup EXIT
fixture() {
  docker run --rm -i -v "$data:/data" --entrypoint /bin/bash "$image" -eu "$@"
}
inside() { docker exec -i "$container" "$@"; }
agent() { inside /usr/local/bin/t3-user "$@"; }
start() {
  container=$(docker run -d --cpus=1 --memory=3g --tmpfs /homeassistant:uid=0,mode=755 \
    --add-host smoke.invalid:127.0.0.1 -v "$ssl:/ssl:ro" -v "$data:/data" -p 127.0.0.1::3773 "$image")
  for _ in {1..180}; do
    if [[ $(docker inspect -f '{{.State.Running}}' "$container") != true ]]; then
      docker inspect -f 'Container stopped: exit {{.State.ExitCode}}' "$container" >&2
      exit 1
    fi
    if inside test -e /data/t3/.project-added && inside curl -fs "${probe[@]}" -o /dev/null; then return; fi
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
  [[ $link == *"$origin:$port/pair#token="* ]]
}
# Use the real service scripts without enrolling an account.
check_routes() {
  inside bash -eu -s "$1" <<'ROUTES'
[[ $(</run/t3-port) == "$1" ]]
target=http://127.0.0.1:$1
curl() {
  [[ ${!#} == "$target/" ]] || exit 1
  command curl "$@"
}
services=/etc/s6-overlay/s6-rc.d
echo '{"t3_connect_email":"test@example.invalid","tailscale":"ephemeral","tailscale_auth_key":"dummy"}' >/data/options.json
function /usr/bin/timeout() {
  case $5 in
    status) echo "{\"linked\":$linked,\"revoked\":${revoked:-false}}" ;;
    request)
      if [[ $status == error ]]; then echo private-response >&2; return 1; fi
      echo "{\"status\":\"$status\",\"code\":\"TEST\"}" ;;
    --for) touch /tmp/request; echo '{"code":"TEST"}' ;;
    *) exit 1 ;;
  esac
}
for status in pending approved linked rejected failed expired cancelled; do
  linked=false
  rm -f /tmp/request
  (source "$services/t3code-connect/run")
  case $status in
    pending|approved|linked) test ! -e /tmp/request ;;
    *) test -e /tmp/request ;;
  esac
done
linked=true
rm -f /tmp/request
(source "$services/t3code-connect/run")
test ! -e /tmp/request

revoked=true
notice=$(source "$services/t3code-connect/run" 2>&1)
[[ $notice == *"access was revoked"* && ! -e /tmp/request ]]
revoked=false
linked=false
status=error
if notice=$(source "$services/t3code-connect/run" 2>&1); then exit 1; fi
[[ $notice == *"request status failed"* && $notice != *private-response* && ! -e /tmp/request ]]

mkdir -m 700 /run/t3-tailscale
python -c 'import socket; socket.socket(socket.AF_UNIX).bind("/run/t3-tailscale/socket")'
function /usr/local/bin/tailscale() {
  case $2 in
    status) jq -n --arg state "$backend" '{BackendState:$state,Self:{DNSName:"smoke.invalid."}}' ;;
    up)
      if [[ $3 == --auth-key=* ]]; then
        [[ $3 == --auth-key=file:/run/t3-tailscale/key && $(</run/t3-tailscale/key) == dummy ]]
      fi
      echo "up ${!#}" >/tmp/ssh-action ;;
    set)
      echo "set $3" >/tmp/ssh-action
      [[ $reject == false ]] ;;
    serve) [[ $3 == --bg && $4 == "$target" ]] ;;
    *) exit 1 ;;
  esac
}
check_ssh() {
  rm -f /tmp/ssh-action /run/t3-serve-url
  (source "$services/tailscale-serve/run")
  grep -Fx "$1" /tmp/ssh-action
  test ! -e /run/t3-tailscale/key
  grep -Fx https://smoke.invalid /run/t3-serve-url
}
backend=NeedsLogin
reject=false
check_ssh 'up --ssh=false'
echo '{"tailscale":"ephemeral","tailscale_auth_key":"dummy","tailscale_ssh":true}' >/data/options.json
check_ssh 'up --ssh=true'
echo '{"tailscale":"persistent","tailscale_ssh":true}' >/data/options.json
check_ssh 'up --ssh=true'
backend=Running
check_ssh 'set --ssh=true'
reject=true
check_ssh 'set --ssh=true'
reject=false
echo '{"tailscale":"persistent","tailscale_ssh":false}' >/data/options.json
check_ssh 'set --ssh=false'
mv /run/t3-serve-url /tmp/delayed-origin
sleep() {
  SECONDS=$((SECONDS+1))
  if (( SECONDS >= 11 )); then mv /tmp/delayed-origin /run/t3-serve-url; fi
}
SECONDS=0
pairing=$(source "$services/t3code-pairing/run")
[[ $pairing == *"https://smoke.invalid/pair#token="* ]]
ROUTES
}
fixture <<'SETUP'
mkdir -p /data/t3/runtime/versions/.seed.interrupted
jq -n '{lan_access:true, env_vars:[{name:"TEST_LITERAL",value:"first\n$HOME\n"}], init_commands:["echo first >order", "false", "echo last >>order"]}' >/data/options.json
SETUP
if [[ $mode == --upgrade ]]; then
  docker run --rm -i -v "$ssl:/ssl" --entrypoint bash "$image" -eu <<'CERT'
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -subj /CN=smoke.invalid \
  -addext subjectAltName=DNS:smoke.invalid -keyout /ssl/privkey.pem -out /ssl/fullchain.pem
CERT
  # Never serve HTTP instead of rejecting a missing, invalid or mismatched key.
  docker run --rm --tmpfs /data --tmpfs /homeassistant -v "$ssl:/ssl" --entrypoint bash "$image" -eu -c '
    openssl genpkey -algorithm ED25519 -out /ssl/wrong.pem
    init=/etc/s6-overlay/s6-rc.d/init-t3code/run
    reject() {
      jq -n --arg cert "$1" --arg key "$2" "{ssl:true,lan_access:true,certfile:\$cert,keyfile:\$key}" >/data/options.json
      if bash "$init" 2>/dev/null; then exit 1; fi
    }
    reject fullchain.pem missing.pem
    reject fullchain.pem wrong.pem
    for name in fullchain.pem privkey.pem; do
      cp "/ssl/$name" "/$name"
      ln -s "/$name" "/ssl/link-$name"
    done
    for prefix in ../ link-; do
      reject "${prefix}fullchain.pem" privkey.pem
      reject fullchain.pem "${prefix}privkey.pem"
    done
  '
  origin=https://smoke.invalid
  probe=(--cacert /ssl/fullchain.pem "$origin:3773/")
  fixture <<'SEED'
jq -n '{lan_access:true,ssl:true,certfile:"fullchain.pem",keyfile:"privkey.pem",pairing_hostname:"smoke.invalid"}' >/data/options.json
case $(uname -m) in x86_64) arch=amd64 ;; aarch64) arch=aarch64 ;; esac
download-t3code.sh 0.1.17 "$arch" /data/t3/runtime/versions
SEED
else
  origin=http://smoke.local
  probe=(http://localhost:3773/)
fi
start
original=$(project)
[[ -n $original && $original != *$'\n'* ]]
pair
if [[ $mode == --upgrade ]]; then
  inside bash -ec '! curl -fs http://localhost:3773/ -o /dev/null'
  inside bash -ec '! curl -fs "http://$(hostname -i):3774/" -o /dev/null'
  docker run --rm --network host -v "$ssl:/ssl:ro" --entrypoint curl "$image" -fsS \
    --cacert /ssl/fullchain.pem --resolve "smoke.invalid:$port:127.0.0.1" "$origin:$port/" -o /dev/null
  agent t3 --version | grep -Fx 't3 v0.1.17'
  docker cp upgrade.mjs "$container:/tmp/upgrade.mjs"
  printf '%s' "$link" | agent env NODE_EXTRA_CA_CERTS=/ssl/fullchain.pem timeout 180 node /tmp/upgrade.mjs
  for _ in {1..120}; do
    if inside jq -e '.activeVersion=="0.1.18" and .pending==null' /data/t3/runtime/service-state.json >/dev/null; then break; fi
    sleep 1
  done
  inside jq -e '.activeVersion=="0.1.18" and .pending==null' /data/t3/runtime/service-state.json
  agent t3 --version | grep -Fx 't3 v0.1.18'
  agent npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.11.0
  agent npm install -g @opencode/cli@2.6.6
  agent pi --version | grep -Fx '1.11.0'
  agent opencode --version | grep -Fx 'opencode v2.6.6'
  pair
  printf '%s' "$link" | agent env NODE_EXTRA_CA_CERTS=/ssl/fullchain.pem timeout 360 node /tmp/upgrade.mjs providers
  pi_version=$(agent pi --version)
  opencode_version=$(agent opencode --version)
  stop
  start
  [[ $(project) == "$original" ]]
  agent t3 --version | grep -Fx 't3 v0.1.18'
  agent pi --version | grep -Fx "$pi_version"
  agent opencode --version | grep -Fx "$opencode_version"
  check_routes 3774
  exit 0
fi
agent bash -eu <<'CHECK'
[[ $EUID == 0 && $PWD == /homeassistant && $TEST_LITERAL == $'first\n$HOME\n' ]]
[[ $(<order) == $'first\nlast' ]]
for tool in rg fd ha docker mosquitto_pub uv python yq jq gh git websocat ssh tailscale; do command -v "$tool"; done
ha core check --help >/dev/null
printf 'a: {b: 2}\n' | yq -o json '.a' | jq -e '.b==2'
python -c 'import yaml, requests, jinja2'
[[ $(LC_ALL=en_US.UTF-8 bash -c true 2>&1) == '' ]]
[[ $(sqlite3 :memory: 'SELECT 1') == 1 ]]
printf '#!/bin/bash\ntrue\n' | shellcheck -
CHECK
printf '%s' "${link##*#token=}" | docker run --rm -i --network host --entrypoint curl "$image" -fsS \
  --data-urlencode subject_token@- -d 'grant_type=urn:ietf:params:oauth:grant-type:token-exchange&subject_token_type=urn:t3:params:oauth:token-type:environment-bootstrap&requested_token_type=urn:ietf:params:oauth:token-type:access_token' \
  "http://127.0.0.1:$port/oauth/token" | jq -e '.access_token|length>0'
check_routes 3773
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
    jq -n --arg key "$key" "{lan_access:false, ssl:true, ssh_authorized_key:\$key}" >/data/options.json
  ' -- "$key"
  start
  inside bash -ec '! curl -fs --noproxy "*" --max-time 3 "http://$(hostname -i):3773/" -o /dev/null'
  if [[ $key == first || $key == second ]]; then
    ssh_opts=(-p 22223 -o BatchMode=yes -o UserKnownHostsFile=/data/known_hosts)
    inside ssh "${ssh_opts[@]}" -o StrictHostKeyChecking=accept-new -i "/data/$key" t3@localhost \
      'test "$PWD" = /homeassistant && test "$(id -un)" = t3 && test "$HOME" = /data/ssh-home &&
       test -z "${SUPERVISOR_TOKEN:-}" && test -z "${T3CODE_HOME:-}" &&
       test ! -r /data/options.json && test ! -r /run/t3-environment &&
       test ! -x /data/t3 && test ! -x /data/home && test ! -w /homeassistant &&
       touch "$HOME/ssh-test" &&
       test "$(sudo -n id -u)" = 0 && sudo -n test -w /homeassistant'
    if [[ $key == second ]] && inside ssh "${ssh_opts[@]}" -i /data/first t3@localhost true; then exit 1; fi
  else
    inside bash -ec '! pgrep -x sshd'
  fi
  stop
done

# Verify the daemon guard without enrolling a node or contacting a tailnet.
docker run --rm -i --network none --tmpfs /data --entrypoint /bin/bash "$image" -eu -s <<'DAEMON'
ts() { tailscale --socket=/run/t3-tailscale/socket "$@"; }
for mode in persistent ephemeral; do
  for enabled in true false; do
    jq -n --arg mode "$mode" --argjson ssh "$enabled" '{tailscale:$mode,tailscale_ssh:$ssh}' >/data/options.json
    rm -f /run/t3-tailscale/{started,socket}
    /etc/s6-overlay/s6-rc.d/tailscaled/run >/dev/null 2>&1 &
    pid=$!
    for _ in {1..100}; do [[ -S /run/t3-tailscale/socket ]] && break; sleep .1; done
    if [[ $enabled == true ]]; then
      ts set --ssh=true
    else
      if ts set --ssh=true 2>/tmp/denied; then exit 1; fi
      grep -F 'administratively disabled' /tmp/denied
      ts set --ssh=false
    fi
    ts debug prefs | jq -e ".RunSSH == $enabled" >/dev/null
    kill "$pid"
    wait "$pid"
  done
done
DAEMON

# Exercise ownership and the socket group without the host Docker daemon.
docker run --rm --network none --tmpfs /data --tmpfs /homeassistant --entrypoint /bin/bash "$image" -ec '
chmod 755 /homeassistant
init=/etc/s6-overlay/s6-rc.d/init-t3code/run
echo "{}" >/data/options.json
install -d -o t3 /data/home
if bash "$init"; then exit 1; fi
rmdir /data/home
install -m 644 /dev/null /homeassistant/configuration.yaml
bash "$init"
echo "{\"tailscale\":\"persistent\",\"tailscale_ssh\":true}" >/data/options.json
chmod 644 /data/options.json
bash "$init"
runuser -u t3 -- test -w /data/ssh-home
test "$(runuser -u t3 -- sudo -n id -u)" = 0
if runuser -u t3 -- test -r /data/options.json; then exit 1; fi
echo "{\"packages\":[\"invalid package\"]}" >/data/options.json
function apt-get(){ return 0; }
export -f apt-get
bash "$init"
t3-user bash -ec "echo test >>configuration.yaml; touch test; mv test renamed; rm renamed"
grep -Fx test /homeassistant/configuration.yaml
test "$(stat -c%u:%a /homeassistant)" = 0:755
test "$(stat -c%u:%a /homeassistant/configuration.yaml)" = 0:644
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
