#!/bin/bash
# Samples a running server container once a minute until it stops or MINUTES pass. Not part of the image.
#
#   bench/observe.sh CONTAINER MINUTES > samples.tsv
#
# Columns: seconds since the first sample, container state, health, restart count, anonymous memory (MB),
# CPU since the last sample (% of one CPU), processes, zombies, threads, open files, Docker log (bytes),
# the game's own log (bytes). Processes, zombies, threads and files are counted from /proc inside the
# container; memory and CPU come from its cgroup.
set -u
NAME=$1 MINUTES=$2
t0=$(date +%s) u_prev='' t_prev=''
printf 'sec\tstate\thealth\trestarts\tanon_mb\tcpu_pct\tprocs\tzombies\tthreads\tfds\tdocker_log_b\tgame_log_b\n'
for _ in $(seq "$MINUTES"); do
  id=$(docker inspect -f '{{.Id}}' "$NAME" 2>/dev/null) || break
  state=$(docker inspect -f '{{.State.Status}}' "$NAME")
  health=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$NAME")
  restarts=$(docker inspect -f '{{.RestartCount}}' "$NAME")
  cg=/sys/fs/cgroup/system.slice/docker-$id.scope
  anon=$(awk '$1 == "anon" { printf "%.0f", $2 / 1048576 }' "$cg/memory.stat" 2>/dev/null)
  u=$(awk '/usage_usec/ { print $2 }' "$cg/cpu.stat" 2>/dev/null) t=$(date +%s.%N) cpu=''
  [ -z "$u_prev" ] || [ -z "$u" ] || cpu=$(awk -v a="$u_prev" -v b="$u" -v s="$t_prev" -v e="$t" 'BEGIN { printf "%.1f", (b - a) / 1e6 / (e - s) * 100 }')
  u_prev=$u t_prev=$t
  counts=$(timeout 20 docker exec "$NAME" sh -c '
    p=0 z=0 th=0 fd=0
    for d in /proc/[0-9]*; do
      [ -r "$d/stat" ] || continue
      p=$((p + 1))
      case "$(cut -d")" -f2 "$d/stat" | cut -d" " -f2)" in Z) z=$((z + 1)) ;; esac
      th=$((th + $(ls "$d/task" 2>/dev/null | wc -l)))
      fd=$((fd + $(ls "$d/fd" 2>/dev/null | wc -l)))
    done
    log=/home/steam/server-files/ConanSandbox/Saved/Logs/ConanSandbox.log
    printf "%s\t%s\t%s\t%s\t%s" "$p" "$z" "$th" "$fd" "$(stat -c %s "$log" 2>/dev/null)"' 2>/dev/null)
  [ -n "$counts" ] || counts=$(printf '\t\t\t\t')
  dlog=$(timeout 20 docker logs "$NAME" 2>&1 | wc -c)
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(($(date +%s) - t0))" "$state" "$health" "$restarts" "$anon" "$cpu" "${counts%	*}" "$dlog	${counts##*	}"
  [ "$state" = running ] || break
  sleep 60
done
