#!/usr/bin/env bash
# Stop and restart logic, tested in seconds with stand-in "servers": no game, no network.
# Runs the image's real functions.sh, start.sh and watchdog.sh. Usage: lifecycle.sh IMAGE
# Each case runs in its own container, all in parallel (the slowest case is a save that takes longer than 30 s).
set -u
IMAGE=${1:?usage: lifecycle.sh IMAGE}

inner() {
  local case_=$1 out rc t0 t1 S=/usr/local/lib/conan-server
  # shellcheck source=/dev/null
  source "$S/functions.sh"
  set -m  # background jobs would otherwise start with SIGINT ignored, which a trap cannot undo
  local SHADOW=/tmp/shadow; mkdir -p "$SHADOW" /home/steam/server-files/ConanSandbox/Mods
  local MODS_DIR=/home/steam/server-files/ConanSandbox/Mods
  local SAVED=/home/steam/server-files/ConanSandbox/Saved; mkdir -p "$SAVED/Logs"
  # A stand-in whose command line matches what server_pid looks for.
  #   exits:  stops on SIGINT or SIGTERM
  #   term:   stops on SIGTERM only, as the native server is asked to
  #   lingers: on SIGINT it "saves" then keeps running under another command line (as Wine's
  #            process does after saving), so pgrep can no longer find it; only SIGTERM ends it
  start_stub() {
    case $1 in
      exits) ( exec -a ConanSandboxServer-Win64-Shipping.exe bash -c 'trap "exit 0" INT TERM; while :; do /bin/sleep 0.2; done' ) & ;;
      term) ( exec -a ConanSandboxServer-Linux-Shipping bash -c 'trap "" INT; trap "exit 0" TERM; while :; do /bin/sleep 0.2; done' ) & ;;
      # saves: as the real game, on SIGINT it logs PreExit, pauses ($1 s), writes its database for 3 s, logs its
      #        last line and then hangs. One late write checks that a busy database is waited for.
      #        Each SIGINT is counted.
      saves) ( exec -a ConanSandboxServer-Win64-Shipping.exe bash -c 'trap "echo INT >> /tmp/signals; stop=1" INT
        while [ -z "$stop" ]; do /bin/sleep 0.2; done; echo "LogInit: Display: PreExit Game." >> "$0/Logs/ConanSandbox.log"
        /bin/sleep "$1"; for i in 1 2 3 4 5 6; do /bin/sleep 0.5; echo $i >> "$0/game_0.db-wal"; done
        echo "BattlEyeLogging: BattlEyeClient: ClientLoadingScreenStopped" >> "$0/Logs/ConanSandbox.log"
        /bin/sleep 1.5; echo 7 >> "$0/game_0.db-wal"; while :; do /bin/sleep 0.2; done' "$SAVED" "${2:-3}" ) & ;;
      lingers) ( exec -a ConanSandboxServer-Win64-Shipping.exe bash -c 'trap "exec /bin/sleep 600" INT; trap "exit 0" TERM; while :; do /bin/sleep 0.2; done' ) & ;;
    esac
    STUB=$!; /bin/sleep 0.5
  }
  # A killed child stays a zombie until reaped, so test the process state, not just kill -0.
  # Allows up to 1 s for a signalled stand-in to finish its current sleep and exit.
  alive() {
    for _ in 1 2 3 4 5; do
      { [ -r "/proc/$STUB/status" ] && ! grep -q '^State:.*Z' "/proc/$STUB/status"; } || return 1
      /bin/sleep 0.2
    done
  }
  # Fakes first in PATH for the watchdog: rcon (players from /tmp/players, fails without it), curl (Workshop reply), fast sleep.
  cat > "$SHADOW/rcon" <<'EOF'
#!/bin/bash
case "${@: -1}" in
  listplayers) cat /tmp/players ;;
  broadcast*) echo "${@: -1}" >> /tmp/broadcasts; echo ok ;;
esac
EOF
  cat > "$SHADOW/curl" <<'EOF'
#!/bin/bash
echo '{"response":{"result":1,"resultcount":3,"publishedfiledetails":[{"publishedfileid":"111","result":1,"time_updated":2},{"publishedfileid":"222","result":1,"time_updated":2},{"publishedfileid":"333","result":1,"time_updated":2}]}}'
EOF
  printf '#!/bin/bash\nexec /bin/sleep 0.1\n' > "$SHADOW/sleep"; chmod +x "$SHADOW"/*
  echo "Idx | Char name | Player name | User ID | Platform ID | Platform Name" > /tmp/players
  watchdog() { PATH="$SHADOW:$PATH" RCON_PASSWORD=x RCON_PORT=1 timeout "$1" bash -c 'SECONDS=${UPTIME:-3700}; . "$0"/watchdog.sh' "$S" 2>&1; }

  # start.sh with the native layout and a stand-in DepotDownloader, which does what the word in
  # /tmp/dd-server or /tmp/dd-MODID says: ok (the default) installs, offline fails before touching a file,
  # cut fails part-way and leaves a damaged file at its final path (as 3.4.0 does, which writes in place).
  cat > /depotdownloader/DepotDownloader <<'EOF'
#!/bin/bash
mod=server
while [ $# -gt 0 ]; do case $1 in -dir) dir=$2 ;; -pubfile) mod=$2 ;; esac; shift; done
mode=$(cat "/tmp/dd-$mod" 2>/dev/null)
[ "$mode" != offline ] || { echo "Error: no connection"; exit 1; }
mkdir -p "$dir"; /bin/sleep 0.05
file="$dir/mod$mod.pak"; [ "$mod" != server ] || file="$dir/ConanSandboxServer.sh"
[ "$mode" != cut ] || { echo DAMAGED > "$file"; echo "Error: connection lost"; exit 1; }
if [ "$mod" = server ]; then printf '#!/bin/bash\necho GAME-UP\n' > "$file"; else echo "pak $mod" > "$file"; fi
EOF
  mkdir /tmp/fakenet; cp "$SHADOW/curl" /tmp/fakenet/
  # Output goes to a file: the watchdog start.sh leaves behind would keep a $(...) pipe open.
  start() { env WINE=false PATH="/tmp/fakenet:$PATH" "$@" bash "$S/start.sh" > /tmp/start.log 2>&1; rc=$?; out=$(cat /tmp/start.log); }

  # shellcheck disable=SC2034  # WINE is read by the sourced shutdown_server
  case $case_ in
    wine-graceful|native-graceful)
      if [ "$case_" = wine-graceful ]; then WINE=true; start_stub exits; else WINE=false; start_stub term; fi
      out=$(shutdown_server); rc=$?
      [ $rc = 0 ] && ! alive && grep -q 'OK' <<<"$out" ;;
    wine-lingers)
      # The finished log of the previous run does not mean that this one has saved.
      printf '%s\n' 'LogInit: Display: PreExit Game.' 'BattlEyeClient: ClientLoadingScreenStopped' > "$SAVED/Logs/ConanSandbox.log"
      sleep() { /bin/sleep 0.1; }  # the 150 s wait in about 15 s
      WINE=true; start_stub lingers; t0=$SECONDS; out=$(shutdown_server); rc=$?; t1=$SECONDS
      # Saved, outlived the wait, was ended by SIGTERM despite pgrep no longer seeing it.
      [ $rc = 1 ] && ! alive && grep -q 'forcing shutdown' <<<"$out" && [ $((t1 - t0)) -ge 14 ] ;;
    stop-ends-once-saved)
      WINE=true; start_stub saves; t0=$SECONDS; out=$(shutdown_server); rc=$?; t1=$SECONDS
      [ $rc = 0 ] && ! alive && grep -q 'OK.*shutdown gracefully' <<<"$out" && [ "$(tail -n 1 "$SAVED/game_0.db-wal")" = 7 ] \
        && [ $((t1 - t0)) -ge 5 ] && [ $((t1 - t0)) -le 20 ] ;;
    slow-save-is-not-cut-off)
      WINE=true; start_stub saves 32; out=$(shutdown_server); rc=$?
      [ $rc = 0 ] && ! alive && [ "$(tail -n 1 "$SAVED/game_0.db-wal")" = 7 ] ;;
    second-stop-joins-the-first)
      WINE=true; start_stub saves; shutdown_server > /tmp/first & /bin/sleep 1; out=$(shutdown_server; cat /tmp/first); rc=$?
      ! alive && [ "$(cat /tmp/signals)" = INT ] && [ "$(tail -n 1 "$SAVED/game_0.db-wal")" = 7 ] ;;
    stop-without-a-marker)  # as on a full disk: the server must still be asked to save
      mkdir() { return 1; }
      WINE=true; start_stub saves; out=$(shutdown_server); rc=$?
      [ $rc = 0 ] && [ "$(cat /tmp/signals)" = INT ] && [ "$(tail -n 1 "$SAVED/game_0.db-wal")" = 7 ] ;;
    not-found)
      out=$(shutdown_server); rc=$?
      [ $rc = 1 ] && grep -q 'not found' <<<"$out" ;;
    scheduled-restart-when-empty|scheduled-restart-lingering)
      mode=exits; [ "$case_" = scheduled-restart-lingering ] && mode=lingers; start_stub $mode
      out=$(RESTART_INTERVAL_HOURS=1 MOD_UPDATE_RESTART=false WINE=true watchdog 60); rc=$?
      [ $rc = 0 ] && ! alive && grep -q 'scheduled restart' <<<"$out" ;;
    no-restart-with-players)
      start_stub exits; echo "0 | Conan | Someone | 1 | 2 | Steam" >> /tmp/players
      out=$(RESTART_INTERVAL_HOURS=1 MOD_UPDATE_RESTART=false WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive ;;
    mod-update-restart)
      start_stub exits; mkdir -p "$MODS_DIR/111"; echo 1 > "$MODS_DIR/111/.updated"
      out=$(MODS=111 MOD_UPDATE_RESTART=true RESTART_INTERVAL_HOURS=0 RESTART_WARNING_MINUTES=2 WINE=true watchdog 60); rc=$?
      [ $rc = 0 ] && ! alive && grep -q 'mod update' <<<"$out" && [ "$(wc -l < /tmp/broadcasts)" = 2 ] ;;
    no-restart-for-uninstalled-mod)
      start_stub exits; mkdir -p "$MODS_DIR/111"; rm -f "$MODS_DIR/111/.updated"
      out=$(MODS=111 MOD_UPDATE_RESTART=true RESTART_INTERVAL_HOURS=0 RESTART_WARNING_MINUTES=2 WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive ;;
    no-restart-when-rcon-fails)
      start_stub exits; rm /tmp/players
      out=$(RESTART_INTERVAL_HOURS=1 MOD_UPDATE_RESTART=false WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive ;;
    no-restart-on-blank-rcon-reply)
      start_stub exits; : > /tmp/players
      out=$(RESTART_INTERVAL_HOURS=1 MOD_UPDATE_RESTART=false WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive ;;
    first-install-fails)
      echo offline > /tmp/dd-server; start
      [ $rc != 0 ] && grep -q 'ERROR.*no server is installed' <<<"$out" && ! grep -q 'START' <<<"$out" ;;
    update-fails-offline)
      start; grep -q GAME-UP <<<"$out" || return 1
      echo offline > /tmp/dd-server; start
      [ $rc = 0 ] && grep -q 'WARN.*already installed' <<<"$out" && grep -q GAME-UP <<<"$out" ;;
    broken-off-download-is-not-started)
      # A first install, then a retry that cannot reach Steam, then one that works.
      echo cut > /tmp/dd-server; start; [ $rc != 0 ] && ! grep -q 'START' <<<"$out" || return 1
      echo offline > /tmp/dd-server; start; [ $rc != 0 ] && ! grep -q 'START' <<<"$out" || return 1
      echo ok > /tmp/dd-server; start; [ $rc = 0 ] && grep -q GAME-UP <<<"$out" || return 1
      # The same for an update of a working install.
      echo cut > /tmp/dd-server; start; [ $rc != 0 ] && grep -q 'ERROR.*part-way' <<<"$out" && ! grep -q 'START' <<<"$out" || return 1
      echo ok > /tmp/dd-server; start; [ $rc = 0 ] || return 1
      echo offline > /tmp/dd-server; start; [ $rc = 0 ] && grep -q GAME-UP <<<"$out" ;;
    mods-order-and-failure)
      echo cut > /tmp/dd-333; start MODS=222,333,111
      [ "$(cat "$MODS_DIR/modlist.txt")" = $'*222\\mod222.pak\n*111\\mod111.pak' ] && grep -q 'Mod 333 is left out' <<<"$out" ;;
    failed-mod-update-keeps-the-good-copy)
      mkdir -p "$MODS_DIR/111"; echo GOOD > "$MODS_DIR/111/mod111.pak"; echo 1 > "$MODS_DIR/111/.updated"
      echo cut > /tmp/dd-111; start MODS=111
      [ "$(cat "$MODS_DIR/111/mod111.pak")" = GOOD ] && [ "$(cat "$MODS_DIR/modlist.txt")" = '*111\mod111.pak' ] || return 1
      # The watchdog does not restart for the update that just failed...
      start_stub exits
      out=$(MODS=111 MOD_UPDATE_RESTART=true RESTART_INTERVAL_HOURS=0 RESTART_WARNING_MINUTES=2 WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive || return 1
      # ...but the next start tries it again, and leaves no working copy behind.
      echo ok > /tmp/dd-111; start MODS=111
      [ "$(cat "$MODS_DIR/111/mod111.pak")" = "pak 111" ] && [ "$(cat "$MODS_DIR/111/.updated")" = 2 ] \
        && [ "$(ls -A "$MODS_DIR")" = $'111\nmodlist.txt' ] && [ ! -e "$MODS_DIR/111/.failed" ] ;;
    watchdog-number-settings)
      # 08 is 8 hours: not yet after 1 h, due after 8 h.
      start_stub exits
      out=$(RESTART_INTERVAL_HOURS=08 MOD_UPDATE_RESTART=false WINE=true watchdog 6); rc=$?; [ $rc = 124 ] && alive || return 1
      out=$(UPTIME=28900 RESTART_INTERVAL_HOURS=08 MOD_UPDATE_RESTART=false WINE=true watchdog 60); rc=$?; [ $rc = 0 ] && ! alive || return 1
      # Not a number: warned about, and the default (5 warnings, no scheduled restart) applies.
      start_stub exits; mkdir -p "$MODS_DIR/111"; echo 1 > "$MODS_DIR/111/.updated"
      out=$(MODS=111 MOD_UPDATE_RESTART=true RESTART_INTERVAL_HOURS=1.5 RESTART_WARNING_MINUTES=abc WINE=true watchdog 60); rc=$?
      [ $rc = 0 ] && ! alive && [ "$(wc -l < /tmp/broadcasts)" = 5 ] && [ "$(grep -c 'WARN.*is not a whole number' <<<"$out")" = 2 ] ;;
    unreadable-ini-is-reported)
      local ini=/home/steam/server-files/ConanSandbox/Saved/Config/LinuxServer/Game.ini
      mkdir -p "${ini%/*}"; printf '\xff\xfe[\0' > "$ini"; cp "$ini" /tmp/before
      start
      grep -q 'ERROR.*Could not set RconPassword in .*Game.ini' <<<"$out" && cmp "$ini" /tmp/before && grep -q GAME-UP <<<"$out" ;;
    *) echo "unknown case $case_"; return 2 ;;
  esac
  local ok=$?
  [ $ok = 0 ] || { echo "--- output (rc=${rc:-?}):"; echo "$out" | tail -8; }
  return $ok
}

cases="wine-graceful native-graceful wine-lingers stop-ends-once-saved slow-save-is-not-cut-off second-stop-joins-the-first stop-without-a-marker not-found scheduled-restart-when-empty scheduled-restart-lingering no-restart-with-players mod-update-restart no-restart-for-uninstalled-mod no-restart-when-rcon-fails no-restart-on-blank-rcon-reply first-install-fails update-fails-offline broken-off-download-is-not-started mods-order-and-failure failed-mod-update-keeps-the-good-copy watchdog-number-settings unreadable-ini-is-reported"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for c in $cases; do
  { { declare -f inner; echo 'inner "$@"'; } | docker run --rm -i --entrypoint bash "$IMAGE" -s "$c" > "$tmp/$c.out" 2>&1; echo $? > "$tmp/$c.rc"; } &
done
wait
fail=0
for c in $cases; do
  if [ "$(cat "$tmp/$c.rc")" = 0 ]; then echo "PASS $c"; else echo "FAIL $c"; sed 's/^/    /' "$tmp/$c.out"; fail=1; fi
done

# The entrypoint's own SIGTERM path, which the in-container cases above cannot reach: a stop that
# arrives while the start script is still downloading has to end the container, not wait out the
# 180 s stop grace. The start script is replaced by a stand-in that reports it is running; this is
# a stand-in for a cancelled download, not a real Steam download cancellation.
echo "== Entrypoint stop during a download"
stub=$(mktemp -d)
printf '#!/bin/bash\necho STUB-DOWNLOAD-STARTED\nexec /bin/sleep 600\n' > "$stub/start.sh"
chmod 755 "$stub/start.sh"
name="cee-stop-$$"
started=0
stop_rc=1
took=-1
state="unknown"
if docker run -d --name "$name" -e PUID=1000 -e PGID=1000 -e UPDATE_ON_START=false \
    -v "$stub/start.sh:/usr/local/lib/conan-server/start.sh:ro" "$IMAGE" > /dev/null 2>&1; then
  for _ in $(seq 60); do
    if docker logs "$name" 2>&1 | grep -q STUB-DOWNLOAD-STARTED; then started=1; break; fi
    sleep 0.5
  done
  t0=$(date +%s)
  docker stop -t 20 "$name" > /dev/null 2>&1
  stop_rc=$?
  t1=$(date +%s)
  took=$((t1 - t0))
  state=$(docker inspect "$name" --format '{{.State.Status}} exit={{.State.ExitCode}} oom={{.State.OOMKilled}}' 2>/dev/null)
  docker logs "$name" 2>&1 | tail -3 | sed 's/^/    /'
  echo "    stopped in ${took}s, docker stop rc=${stop_rc}, state: ${state}"
  docker rm -f "$name" > /dev/null 2>&1
fi
rm -rf "$stub"
# A pass means the container was still running when the stop arrived, docker stop
# returned 0, the container is exited, and it was not OOM-killed or SIGKILLed by
# the 20 s stop timeout (exit 137) -- all within 10 s.
ok=1
[ "$started" = 1 ] || ok=0
[ "$stop_rc" = 0 ] || ok=0
{ [ "$took" -ge 0 ] && [ "$took" -le 10 ]; } || ok=0
case "$state" in
  *oom=true*) ok=0 ;;
  *exit=137*) ok=0 ;;
  exited*) : ;;
  *) ok=0 ;;
esac
if [ "$ok" = 1 ]; then
  echo "PASS stop-while-downloading"
else
  echo "FAIL stop-while-downloading (started=$started stop_rc=$stop_rc took=${took}s state='${state}')"
  fail=1
fi

# The entrypoint's SIGTERM path with a server running. The stand-in "saves" only on the signal the real
# server saves on: SIGINT under Wine, SIGTERM natively. It is Python because init.sh's background job
# starts with SIGINT ignored: a handler undoes that (Wine installs one), a bash trap cannot.
echo "== Entrypoint stop with a server running"
stub=$(mktemp -d)
cat > "$stub/start.sh" <<'EOF'
#!/bin/bash
exec python3 -uc '
import os, signal, time
def on(sig, word): signal.signal(sig, lambda *_: (print(word), os._exit(0)))
wine = os.environ["WINE"] == "true"
on(signal.SIGINT, "STUB-SAVED" if wine else "STUB-LOST")
on(signal.SIGTERM, "STUB-LOST" if wine else "STUB-SAVED")
print("STUB-UP")
while True: time.sleep(1)' ConanSandboxServer-Linux-Shipping
EOF
chmod 755 "$stub/start.sh"
docker run -d --name "$name" -e PUID=1000 -e PGID=1000 -v "$stub/start.sh:/usr/local/lib/conan-server/start.sh:ro" "$IMAGE" > /dev/null
for _ in $(seq 60); do if docker logs "$name" 2>&1 | grep -q STUB-UP; then break; fi; sleep 0.5; done
docker stop -t 60 "$name" > /dev/null 2>&1
log=$(docker logs "$name" 2>&1); docker rm -f "$name" > /dev/null 2>&1; rm -rf "$stub"
if grep -q STUB-SAVED <<<"$log" && grep -q 'OK.*shutdown gracefully' <<<"$log"; then echo "PASS stop-while-running"
else echo "FAIL stop-while-running"; tail -8 <<<"$log" | sed 's/^/    /'; fail=1; fi

# A restarted container keeps /tmp, so the killed Xvfb's lock file is still there. If its PID is in use
# again, Xvfb refuses to start; PID 1 always is.
if [ "$(docker run --rm --entrypoint printenv "$IMAGE" WINE)" = true ]; then
  echo "== Xvfb after a container restart (stand-in wine and DepotDownloader)"
  stub=$(mktemp -d)
  cat > "$stub/DepotDownloader" <<'EOF'
#!/bin/bash
mkdir -p /home/steam/server-files/ConanSandbox/Binaries/Win64
touch /home/steam/server-files/ConanSandbox/Binaries/Win64/ConanSandboxServer-Win64-Shipping.exe
EOF
  printf '#!/bin/bash\n[ "$1" != --version ] || exit 0\nsleep 2; echo "STUB-UP xvfb=$(pgrep -x Xvfb || echo DEAD)"; exec sleep 600\n' > "$stub/wine"
  chmod 755 "$stub"/*
  docker run -d --name "$name" -e PUID=1000 -e PGID=1000 -v "$stub/wine:/usr/bin/wine:ro" \
    -v "$stub/DepotDownloader:/depotdownloader/DepotDownloader:ro" "$IMAGE" > /dev/null
  ups() { for _ in $(seq 60); do if [ "$(docker logs "$name" 2>&1 | grep -c STUB-UP)" = "$1" ]; then break; fi; sleep 0.5; done; }
  ups 1; docker exec -u steam "$name" bash -c 'rm -f /tmp/.X99-lock; printf "%10d\n" 1 > /tmp/.X99-lock'
  docker restart -t 1 "$name" > /dev/null; ups 2
  log=$(docker logs "$name" 2>&1); docker rm -f "$name" > /dev/null 2>&1; rm -rf "$stub"
  if [ "$(grep -cE 'STUB-UP xvfb=[0-9]+$' <<<"$log")" = 2 ]; then echo "PASS xvfb-after-restart"
  else echo "FAIL xvfb-after-restart"; tail -8 <<<"$log" | sed 's/^/    /'; fail=1; fi
fi

[ $fail = 0 ] && echo "lifecycle OK: $IMAGE"
exit $fail
