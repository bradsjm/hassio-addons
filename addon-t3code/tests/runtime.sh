#!/usr/bin/env bash
# Protect startup selection, database rollback and intentional memory stops.
# A bad release must not replace user data or leave the watchdog restarting T3.
# smoke.sh exercises pairing and crashes, not release or memory transitions.
set -euo pipefail
image=${1:?usage: runtime.sh <image>}
volume=$(docker volume create)
network="t3-$volume"
app=''
cleanup() {
  [[ -z $app ]] || docker rm -f "$app" >/dev/null
  docker network rm "$network" >/dev/null
  docker volume rm "$volume" >/dev/null
}
trap cleanup EXIT
docker network create "$network" >/dev/null
helper() { docker run --rm -i -v "$volume:/data" --entrypoint bash "$image" -euo pipefail "$@"; }
start() {
  app=$(docker run -d --network "$network" --network-alias t3 --add-host api.github.com:127.0.0.1 -v "$volume:/data" "$image")
  docker exec "$app" timeout 120 curl -qfs --retry-all-errors --retry 120 --retry-delay 1 --max-time 4 http://127.0.0.1:3773/ >/dev/null
}
stop() {
  docker stop -t 30 "$app" >/dev/null
  docker rm "$app" >/dev/null
  app=''
}
probe() {
  docker run --rm --network "$network" --entrypoint curl "$image" -qsS --max-time 5 -o /dev/null -w '%{http_code}' http://t3:3799/health
}
state=/data/t3/runtime/service-state.json
helper -c 'echo "{\"packages\":[],\"init_commands\":[],\"env_vars\":[],\"telemetry\":false,\"log_level\":\"info\",\"cpu_cores\":1}" > /data/options.json'
start
[[ $(probe) == 200 ]]
docker exec "$app" bash -ec '
  pid=$(jq -er .pid /data/t3/userdata/server-runtime.json)
  allowed=$(grep ^Cpus_allowed_list /proc/1/status | cut -f2)
  first=${allowed%%[,-]*}
  child=$(pgrep -P "$pid" -o)
  for p in "$pid" "$child"; do [[ $(grep ^Cpus_allowed_list /proc/$p/status | cut -f2) == "$first" ]]; done
  kill -STOP "$pid"
'
[[ $(probe) == 503 ]]
docker exec "$app" sh -ec 'kill -CONT "$(jq -er .pid /data/t3/userdata/server-runtime.json)"'
stop

# Use a pinned release, not the moving latest feed, for both real trials.
helper -s <<'FIXTURES'
cd /data
case $(dpkg --print-architecture) in
  amd64) arch=x64 ;;
  arm64) arch=arm64 ;;
esac
release=https://github.com/pingdotgg/t3code/releases/download/v0.1.16
archive=t3-0.1.16-linux-$arch.tar.gz
curl -qfsSL --retry 3 --max-time 120 "$release/$archive" -o "$archive"
curl -qfsSL --retry 3 --max-time 30 "$release/SHA256SUMS" -o sums
# Replace only the network boundary in this disposable helper container.
cat > /usr/bin/curl <<'CURL'
#!/bin/bash
url=${!#}
case $url in
  https://api.github.com/*) cat /data/feed ;;
  */SHA256SUMS) cp /data/SHA256SUMS "${@: -2:1}" ;;
  *) if [[ -f /data/interrupt ]]; then echo partial > "${@: -2:1}"; kill -TERM "$PPID"; exit 1; fi
     echo "$url" >> /data/downloads; cp "/data/${url##*/}" "${@: -2:1}" ;;
esac
CURL
feed() {
  jq -n --arg v "$1" --arg arch "$arch" '{tag_name:("v"+$v),draft:false,published_at:"2026-12-12",prerelease:($v|contains("nightly")),assets:[{name:"SHA256SUMS"},{name:("t3-"+$v+"-linux-"+$arch+".tar.gz")}]} '
}
state=t3/runtime/service-state.json
cp "$state" initial
feed 0.1.16 > feed
jq 'del(.assets[1])' feed > missing
mv missing feed
if t3-startup-update; then exit 1; fi
[[ ! -e downloads ]]
feed 0.1.16 > feed
printf '%064d  %s\n' 0 "$archive" > SHA256SUMS
if t3-startup-update; then exit 1; fi
cmp initial "$state"
[[ ! -e t3/runtime/versions/0.1.16 ]]
cp sums SHA256SUMS
[[ -z $(find t3/runtime/versions -name '.download.*') ]]
touch interrupt
if t3-startup-update; then exit 1; fi
rm interrupt
cmp initial "$state"
[[ -z $(find t3/runtime/versions -name '.download.*') ]]
mkdir t3/runtime/versions/0.1.16
touch t3/runtime/versions/0.1.16/probe
mkdir t3/runtime/versions/.download.deadbeef
# A real database record distinguishes restore from empty database creation.
python3 -c 'import sqlite3; sqlite3.connect("t3/userdata/statev2.sqlite").executescript("CREATE TABLE recovery_probe AS SELECT 413 AS value;")'
t3-startup-update
jq -e '.activeVersion=="0.1.15" and .update.status=="pending" and .update.targetVersion=="0.1.16"' "$state"
[[ ! -e t3/runtime/versions/.download.deadbeef ]]
[[ -f $(find t3/runtime/versions/.incomplete.* -name probe) ]]
cp "$state" pending
cp downloads before
t3-startup-update
cmp pending "$state"
cmp before downloads
# A candidate that damages the database before readiness must roll back.
cd t3/runtime/versions/0.1.16
mv t3 real
printf '#!/bin/bash\ntouch /data/candidate-ran\necho broken > /data/t3/userdata/statev2.sqlite\nexec "$(dirname "$0")/real" "$@" --invalid-trial-option\n' > t3
chmod +x t3
FIXTURES
start
docker exec "$app" jq -e --slurpfile p /data/pending '.activeVersion=="0.1.15" and .update.status=="rolled-back" and .update.id==$p[0].update.id' "$state"
stop
helper -s <<'TRIAL'
cd /data
state=t3/runtime/service-state.json
test -e candidate-ran
python3 -c 'import sqlite3; assert sqlite3.connect("t3/userdata/statev2.sqlite").execute("SELECT value FROM recovery_probe").fetchall() == [(413,)]'
[[ -d t3/runtime/rejected/0.1.16 ]]
cp "$state" rollback
echo '#!/bin/bash' > /usr/bin/curl
echo 'cat /data/feed' >> /usr/bin/curl
t3-startup-update
cmp rollback "$state"
mv t3/runtime/versions/0.1.16/{real,t3}
cp initial "$state"
t3-startup-update
cmp initial "$state"
# Reset the fixture to a separate installation that has never rejected this release.
rm -d t3/runtime/rejected/0.1.16
t3-startup-update
jq -e '.update.status=="pending"' "$state"
TRIAL
start
docker exec "$app" jq -e '.activeVersion=="0.1.16" and .update.status=="committed"' "$state"
stop
helper -s <<'BOUNDARIES'
cd /data
state=t3/runtime/service-state.json
cp "$state" good
printf '#!/bin/bash\nexit 28\n' > /usr/bin/curl
if t3-startup-update; then exit 1; fi
cmp good "$state"
printf '#!/bin/bash\ncat /data/feed\n' > /usr/bin/curl
for version in 0.1.18 0.1.17-nightly.20261212.10; do
  jq -n --arg v "$version" '{protocol:4,activeVersion:$v}' > "$state"
  cp "$state" newer
  mkdir "t3/runtime/versions/$version"
  ln -s ../0.1.16/t3 "t3/runtime/versions/$version/t3"
  echo "$version" > "t3/runtime/versions/$version/.install-complete"
  bashio /etc/s6-overlay/s6-rc.d/init-t3code/run
  rm -r "t3/runtime/versions/$version"
  cmp newer "$state"
done
if bashio /etc/s6-overlay/s6-rc.d/init-t3code/run; then exit 1; fi
cmp newer "$state"
printf '{' > "$state"
if bashio /etc/s6-overlay/s6-rc.d/init-t3code/run; then exit 1; fi
[[ $(<"$state") == '{' ]]
jq '.update={status:"rolled-back"}' good > "$state"
cp "$state" invalid
jq '.tag_name="v0.1.19" | .assets[1].name |= sub("0.1.16";"0.1.19")' feed > newer-feed
printf '#!/bin/bash\ntouch /data/request\ncat /data/newer-feed\n' > /usr/bin/curl
t3-startup-update
cmp invalid "$state"
[[ ! -e request && ! -e t3/runtime/versions/0.1.19 ]]
rm "$state"
mkdir t3/runtime/versions/0.1.18
ln -s ../0.1.16/t3 t3/runtime/versions/0.1.18/t3
echo 0.1.18 > t3/runtime/versions/0.1.18/.install-complete
if bashio /etc/s6-overlay/s6-rc.d/init-t3code/run; then exit 1; fi
t3-startup-update
[[ ! -e request && ! -e $state && ! -e t3/runtime/versions/0.1.19 ]]
rm -r t3/runtime/versions/0.1.18
printf '#!/bin/bash\ncat /data/feed\n' > /usr/bin/curl
cp good "$state"
jq '.release_channel="nightly"' options.json > next; mv next options.json
jq '[. as $release | (10,9,"012") as $n | ("0.1.17-nightly.20261212."+($n|tostring)) as $v | $release | .prerelease=true | .tag_name=("v"+$v) | .assets[1].name |= sub("0.1.16";$v)]' feed > next; mv next feed
candidate=0.1.17-nightly.20261212.10
mkdir "t3/runtime/versions/$candidate"
ln -s ../0.1.16/t3 "t3/runtime/versions/$candidate/t3"
echo "$candidate" > "t3/runtime/versions/$candidate/.install-complete"
# The older binary cannot attest to the nightly version.
t3-startup-update
cmp good "$state"
rm "t3/runtime/versions/$candidate/t3"
cat > "t3/runtime/versions/$candidate/t3" <<'PREFLIGHT'
#!/bin/bash
[[ $1 == __service-preflight && $2 == --database-path && $3 == /data/t3/userdata/statev2.sqlite && $4 == --launcher-protocol && $5 == 4 ]] || exit 1
jq -n --arg version "$(basename "$(dirname "$0")")" '{version:$version,status:"ready",launcherProtocol:4}'
PREFLIGHT
chmod +x "t3/runtime/versions/$candidate/t3"
t3-startup-update
jq -e --arg v "$candidate" '.update.targetVersion==$v' "$state"
# A client can replace a failed trial record before the next container start.
cp good "$state"
t3-startup-update
cmp good "$state"
rm -r "t3/runtime/versions/$candidate"
jq '.memory_stop_mib=512 | .cpu_cores=0 | .release_channel="stable"' options.json > next; mv next options.json
# Supply controlled counters for either cgroup layout. Leave other reads intact.
cat > /data/counters.cjs <<'NODE'
const fs = require('node:fs');
const read = fs.readFileSync;
fs.readFileSync = (p, ...args) => {
  if (/^\/sys\/fs\/cgroup\//.test(p)) {
    if (p.endsWith('/cgroup.procs')) return '1\n' + process.pid + '\n';
    if (p.endsWith('/memory.stat')) return 'inactive_file 0\ntotal_inactive_file 0\n';
    if (/memory\.(current|usage_in_bytes)$/.test(p)) return fs.existsSync('/data/high') ? '536870912' : '0';
  }
  return read(p, ...args);
};
NODE
cat > /data/workload <<'WORKLOAD'
#!/bin/bash
if [[ $1 == __service-launcher && ! -e /data/high ]]; then
  setsid -f sh -c 'echo $$ > /data/agent-pid; exec /bin/sleep infinity'
fi
exec /usr/local/bin/t3-real "$@"
WORKLOAD
chmod +x /data/workload
BOUNDARIES
app=$(docker run -d --network "$network" --network-alias t3 --add-host api.github.com:127.0.0.1 -v "$volume:/data" --entrypoint bash "$image" -ec '
  file=/etc/s6-overlay/s6-rc.d/t3code-monitor/run
  if [[ ! -e /usr/local/bin/t3-real ]]; then
    mv /usr/local/bin/t3 /usr/local/bin/t3-real
    cp /data/workload /usr/local/bin/t3
    cp "$file" /tmp/monitor.cjs
    printf "#!/bin/sh\nexec /usr/local/bin/node --require /data/counters.cjs /tmp/monitor.cjs\n" > "$file"
  fi
  exec /init')
docker exec "$app" timeout 90 curl -qfs --retry 90 --retry-delay 1 --retry-all-errors localhost:3773 >/dev/null
docker exec "$app" bash -ec '
  pid=$(jq -er .pid /data/t3/userdata/server-runtime.json)
  for p in "$pid" "$(pgrep -P "$pid" -o)"; do
    [[ $(grep ^Cpus_allowed_list /proc/$p/status) == "$(grep ^Cpus_allowed_list /proc/1/status)" ]]
  done
  [[ $(ps -o ppid= -p "$(cat /data/agent-pid)" | tr -d " ") == $(/command/s6-svstat -o pid /run/service/t3code) ]]
  touch /data/high
  /command/s6-svwait -D -t 45000 /run/service/t3code /run/service/t3code-pairing
  test ! -e /proc/$(cat /data/agent-pid)
'
docker run --rm --network "$network" --entrypoint curl "$image" -qfs --max-time 5 --retry-max-time 20 --retry 8 --retry-delay 1 http://t3:3799/health
for check in 1 2; do
  [[ $(probe) == 200 ]]
  docker exec "$app" python3 -c 'import socket, errno; assert socket.socket().connect_ex(("127.0.0.1",3773)) == errno.ECONNREFUSED'
done
docker exec "$app" sh -ec 'jq .memory_stop_mib=0 /data/options.json > /data/next; mv /data/next /data/options.json'
docker restart "$app" >/dev/null
docker exec "$app" timeout 90 curl -qfs --retry 90 --retry-delay 1 --retry-all-errors localhost:3773 >/dev/null
[[ $(probe) == 200 ]]
echo 'PASS: release selection, trial rollback, CPU affinity and watchdog recovery'
