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
  grep -Eq "^Cpus_allowed_list:[[:space:]]+[0-9]+$" /proc/$pid/status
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
  *) echo "${!#}" >> /data/downloads; cp "/data/${url##*/}" "${@: -2:1}" ;;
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
mkdir t3/runtime/versions/0.1.16
mkdir t3/runtime/versions/.download.interrupted
t3-startup-update
jq -e '.activeVersion=="0.1.15" and .update.status=="pending" and .update.targetVersion=="0.1.16"' "$state"
cp "$state" pending
cp downloads before
t3-startup-update
cmp pending "$state"
cmp before downloads
# A candidate that damages the database before readiness must roll back.
cd t3/runtime/versions/0.1.16
mv t3 real
printf '#!/bin/bash\necho broken > /data/t3/userdata/statev2.sqlite\nexit 23\n' > t3
chmod +x t3
FIXTURES
start
docker exec "$app" jq -e --slurpfile p /data/pending '.activeVersion=="0.1.15" and .update.status=="rolled-back" and .update.id==$p[0].update.id' "$state"
stop
helper -s <<'TRIAL'
cd /data
state=t3/runtime/service-state.json
cp "$state" rollback
echo '#!/bin/bash' > /usr/bin/curl
echo 'cat /data/feed' >> /usr/bin/curl
t3-startup-update
cmp rollback "$state"
mv t3/runtime/versions/0.1.16/{real,t3}
cp initial "$state"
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
  t3-startup-update
  cmp newer "$state"
done
if bashio /etc/s6-overlay/s6-rc.d/init-t3code/run; then exit 1; fi
cmp newer "$state"
printf '{' > "$state"
if bashio /etc/s6-overlay/s6-rc.d/init-t3code/run; then exit 1; fi
[[ $(<"$state") == '{' ]]
cp good "$state"
jq '.release_channel="nightly"' options.json > next; mv next options.json
jq '[. as $release | (10,9) as $n | ("0.1.17-nightly.20261212."+($n|tostring)) as $v | $release | .prerelease=true | .tag_name=("v"+$v) | .assets[1].name |= sub("0.1.16";$v)]' feed > next; mv next feed
candidate=0.1.17-nightly.20261212.10
mkdir "t3/runtime/versions/$candidate"
ln -s ../0.1.16/t3 "t3/runtime/versions/$candidate/t3"
echo "$candidate" > "t3/runtime/versions/$candidate/.install-complete"
t3-startup-update
jq -e --arg v "$candidate" '.update.targetVersion==$v' "$state"
cp good "$state"
rm -r "t3/runtime/versions/$candidate"
jq '.memory_stop_mib=512 | .release_channel="stable"' options.json > next; mv next options.json
BOUNDARIES
# Supply three high samples without allocating host memory. The real monitor
# still controls s6 and answers the independent watchdog probe.
app=$(docker run -d --network "$network" --network-alias t3 --add-host api.github.com:127.0.0.1 -v "$volume:/data" --entrypoint bash "$image" -ec '
  file=/etc/s6-overlay/s6-rc.d/t3code-monitor/run
  if [[ -e /tmp/monitor.cjs ]]; then exec /init; fi
  cp "$file" /tmp/monitor.cjs
  printf "#!/usr/local/bin/node\n" > "$file"
  printf "%s\n" "const fs = require(\"node:fs\"); const read = fs.readFileSync;
  fs.readFileSync = (p,...args) => String(p).endsWith(\"/memory.current\") ? String(2**32) : read(p,...args);
  require(\"/tmp/monitor.cjs\");" >> "$file"
  exec /init')
docker exec "$app" timeout 45 curl -qfs --retry 40 --retry-delay 1 --retry-all-errors localhost:3773 >/dev/null
docker exec "$app" bash -ec 'timeout 45 tail -f /dev/null --pid=$(jq -er .pid /data/t3/userdata/server-runtime.json)'
docker run --rm --network "$network" --entrypoint curl "$image" -qfs --retry 8 --retry-delay 1 http://t3:3799/health
[[ $(probe) == 200 ]]
if docker exec "$app" curl -qfs localhost:3773 >/dev/null; then exit 1; fi
docker exec "$app" sh -ec 'jq .memory_stop_mib=0 /data/options.json > /data/next; mv /data/next /data/options.json'
docker restart "$app" >/dev/null
docker exec "$app" timeout 90 curl -qfs --retry 90 --retry-delay 1 --retry-all-errors localhost:3773 >/dev/null
[[ $(probe) == 200 ]]
echo 'PASS: release selection, trial rollback, CPU affinity and watchdog recovery'
