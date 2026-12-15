#!/bin/bash
# One benchmark trial of a server image, run on a Docker host. Not part of the image, and not run by CI.
#
#   bench/run.sh LABEL IMAGE WORLD SCENARIO [TRIAL]
#
# LABEL names the image in the results (baseline, candidate). WORLD is a folder of its own; the server
# files live in WORLD/server-files. MODS (environment, comma-separated) is passed to the server.
# SCENARIO:
#   cold     empty server-files: full download, then start
#   warm     server-files as the last run left them
#   changed  every installed mod marked as older than Steam's copy, so each is updated
#   newmods  the game kept, every mod removed: all of MODS downloaded
#   restart  warm start, then `docker restart` once the server answers: measures the downtime
# Every trial makes a new container, as an image update or a changed setting does, so Wine builds its
# prefix each time; only the restart in `restart` keeps it.
# Each trial drops the page cache first (CACHE=warm keeps it), so a "warm" start reads from disk.
# IDLE=0 skips the two minutes of idle sampling after the server answers.
#
# Appends one CSV row to WORLD/../results.csv and keeps the timestamped log and the samples in
# WORLD/../raw/. Times are seconds since the container started (Docker's StartedAt).
set -u
LABEL=$1 IMAGE=$2 WORLD=$3 SCENARIO=$4 TRIAL=${5:-1}
OUT=$(dirname "$WORLD") RAW=$(dirname "$WORLD")/raw
NAME=cee-bench-$$
mkdir -p "$WORLD/server-files" "$RAW"
CSV=$OUT/results.csv
TAG="$LABEL-$SCENARIO-$TRIAL"
[ -f "$CSV" ] || echo "label,scenario,trial,image,init,update,update_ok,mods,mods_ok,backup_ok,start,a2s,rcon,stop_s,exit,dl_mb,net_rx_mb,anon_peak_mb,io_read_mb,io_write_mb,disk_peak_mb,idle_cpu_pct,idle_anon_mb,downtime_s" > "$CSV"

as_root() { docker run --rm --entrypoint sh -v "$WORLD:/w" "$IMAGE" -c "$1"; }
case $SCENARIO in
  cold) as_root 'rm -rf /w/server-files/* /w/server-files/.[!.]*' ;;
  changed) as_root 'for f in /w/server-files/ConanSandbox/Mods/*/.updated; do echo 1 > "$f"; done' ;;
  newmods) as_root 'rm -rf /w/server-files/ConanSandbox/Mods' ;;
esac
[ "${CACHE:-cold}" = warm ] || docker run --rm --privileged --entrypoint sh "$IMAGE" -c 'sync; echo 3 > /proc/sys/vm/drop_caches'

used() { df --output=used -B1M "$WORLD" | tail -n 1 | tr -d ' '; }
disk0=$(used)
docker run -d --name "$NAME" --memory "${MEMORY:-12g}" --cpus "${CPUS:-3}" -e PUID="$(id -u)" -e PGID="$(id -g)" -e MODS="${MODS:-}" \
  -e RCON_PASSWORD=bench-only -e SERVER_NAME="cee bench $TAG" -v "$WORLD/server-files:/home/steam/server-files" \
  "$IMAGE" > /dev/null || exit 1
id=$(docker inspect -f '{{.Id}}' "$NAME") pid=$(docker inspect -f '{{.State.Pid}}' "$NAME")
cg=/sys/fs/cgroup/system.slice/docker-$id.scope
ip=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$NAME")
started=$(date -d "$(docker inspect -f '{{.State.StartedAt}}' "$NAME")" +%s.%N)
since() { awk -v a="$started" -v b="$1" 'BEGIN { printf "%.1f", b - a }'; }

# One sample a second: anonymous memory (what the processes hold; the cgroup total also counts the page
# cache, which fills to the limit during a download), disk use of the world's filesystem, received bytes.
( while [ -d "$cg" ]; do
    printf '%s %s %s %s\n' "$(date +%s.%N)" "$(awk '$1 == "anon" { print $2 }' "$cg/memory.stat" 2>/dev/null)" "$(used)" \
      "$(awk '/eth0:/ { print $2 }' "/proc/$pid/net/dev" 2>/dev/null)"
    sleep 1
  done > "$RAW/$TAG.samples" ) &
sampler=$!

# A2S_INFO from the host, as a player's browser would ask; the reply has to be complete.
a2s() {
  python3 - "$ip" <<'EOF'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(1)
q = b"\xff\xff\xff\xffTSource Engine Query\x00"
try:
    s.sendto(q, (sys.argv[1], 27015)); r = s.recv(1400)
    if r[4:5] == b"A": s.sendto(q + r[5:9], (sys.argv[1], 27015)); r = s.recv(1400)
    sys.exit(0 if r[4:5] == b"I" and r.count(b"\x00") >= 4 else 1)
except OSError:
    sys.exit(1)
EOF
}
wait_a2s() {  # prints the time of the first full reply, or nothing after 30 minutes
  for _ in $(seq 1800); do
    if a2s; then date +%s.%N; return; fi
    [ "$(docker inspect -f '{{.State.Running}}' "$NAME")" = true ] || return
    sleep 1
  done
}
t_a2s=$(wait_a2s)
t_rcon=
if [ -n "$t_a2s" ]; then
  for _ in $(seq 120); do
    if docker exec "$NAME" rcon --address 127.0.0.1:25575 --password bench-only listplayers > /dev/null 2>&1; then
      t_rcon=$(date +%s.%N); break
    fi
    sleep 1
  done
fi

# Idle: a minute to settle, then CPU and memory over the next minute.
idle_cpu='' idle_mem=
if [ -n "$t_a2s" ] && [ "$SCENARIO" != restart ] && [ "${IDLE:-1}" = 1 ]; then
  sleep 60
  u0=$(awk '/usage_usec/ { print $2 }' "$cg/cpu.stat"); t0=$(date +%s.%N)
  sleep 60
  u1=$(awk '/usage_usec/ { print $2 }' "$cg/cpu.stat"); t1=$(date +%s.%N)
  idle_cpu=$(awk -v a="$u0" -v b="$u1" -v s="$t0" -v e="$t1" 'BEGIN { printf "%.1f", (b - a) / 1e6 / (e - s) * 100 }')
  idle_mem=$(( $(awk '$1 == "anon" { print $2 }' "$cg/memory.stat") / 1048576 ))
  # PSS in KiB per process. Root in the container may not read another user's smaps, so each user
  # reads its own: root (the scripts) and the server's user (the game, Wine, the watchdog).
  for user in 0 "$(id -u)"; do
    docker exec -i -u "$user" "$NAME" sh -s <<'EOF'
for p in /proc/[0-9]*; do
  pss=$(awk '/^Pss:/ { print $2 }' "$p/smaps_rollup" 2>/dev/null) && [ -n "$pss" ] || continue
  printf '%s %s\n' "$pss" "$(tr '\0' ' ' < "$p/cmdline" | cut -c1-100)"  # dash's echo would expand \c in C:\windows
done
EOF
  done | grep -v 'smaps_rollup\|^[0-9]* sh -s' | sort -rn > "$RAW/$TAG.pss"
fi

downtime=
if [ "$SCENARIO" = restart ] && [ -n "$t_a2s" ]; then
  r0=$(date +%s.%N)
  docker restart -t 180 "$NAME" > /dev/null
  pid=$(docker inspect -f '{{.State.Pid}}' "$NAME")
  t_back=$(wait_a2s)
  [ -z "$t_back" ] || downtime=$(awk -v a="$r0" -v b="$t_back" 'BEGIN { printf "%.1f", b - a }')
fi

io=$(awk '{ for (i = 2; i <= NF; i++) { split($i, kv, "="); if (kv[1] == "rbytes") r += kv[2]; if (kv[1] == "wbytes") w += kv[2] } }
          END { printf "%.0f,%.0f", r / 1048576, w / 1048576 }' "$cg/io.stat")
s0=$(date +%s.%N); docker stop -t 180 "$NAME" > /dev/null; s1=$(date +%s.%N)
stop_s=$(awk -v a="$s0" -v b="$s1" 'BEGIN { printf "%.1f", b - a }')
exit_code=$(docker inspect -f '{{.State.ExitCode}}' "$NAME")
docker logs -t "$NAME" > "$RAW/$TAG.log" 2>&1
docker rm "$NAME" > /dev/null
kill "$sampler" 2> /dev/null; wait "$sampler" 2> /dev/null

# The first time each wrapper tag appears, from Docker's own timestamps.
tag_time() {
  local ts
  ts=$(grep -aE "^[^ ]+ \[$1\]" "$RAW/$TAG.log" | sed -n "${2:-1}p" | cut -d' ' -f1)
  [ -z "$ts" ] || since "$(date -d "$ts" +%s.%N)"
}
ok_after() {  # the first [ OK ] after the first [$1]
  local ts
  ts=$(awk -v t="[$1]" 'index($0, t) && !seen { seen = 1; next } seen && index($0, "[ OK ]") { print $1; exit }' "$RAW/$TAG.log")
  [ -z "$ts" ] || since "$(date -d "$ts" +%s.%N)"
}
# What the server download reported (both the old and the new wording say "<n> MB downloaded").
dl=$(grep -aoE '[0-9]+ MB downloaded' "$RAW/$TAG.log" | awk '{ n += $1 } END { printf "%.0f", n }')
mem_peak=$(awk '$2 > m { m = $2 } END { printf "%.0f", m / 1048576 }' "$RAW/$TAG.samples")
net=$(awk 'NR == 1 { a = $4 } $4 != "" { b = $4 } END { printf "%.0f", (b - a) / 1e6 }' "$RAW/$TAG.samples")
disk_peak=$(awk -v d="$disk0" '$3 > m { m = $3 } END { print m - d }' "$RAW/$TAG.samples")
backup_ok=
grep -qa 'backing up the world' "$RAW/$TAG.log" && backup_ok=$(awk 'index($0, "backing up the world") { s = 1; next } s && index($0, "[ OK ]") { print $1; exit }' "$RAW/$TAG.log" | while read -r ts; do since "$(date -d "$ts" +%s.%N)"; done)

row="$LABEL,$SCENARIO,$TRIAL,$IMAGE,$(tag_time INIT),$(tag_time UPDATE),$(ok_after UPDATE),$(tag_time MODS),$(ok_after MODS),$backup_ok,$(tag_time START)"
row+=",${t_a2s:+$(since "$t_a2s")},${t_rcon:+$(since "$t_rcon")},$stop_s,$exit_code,$dl,$net,$mem_peak,$io,$disk_peak,$idle_cpu,$idle_mem,$downtime"
echo "$row" >> "$CSV"
echo "$row"
