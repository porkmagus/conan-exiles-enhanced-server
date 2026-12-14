#!/usr/bin/env bash
# Stop and restart logic, tested in seconds with stand-in "servers": no game, no network.
# Runs the image's real functions.sh and watchdog.sh. Usage: lifecycle.sh IMAGE
# Each case runs in its own container, all in parallel (the slowest case waits out the 30 s stop timeout).
set -u
IMAGE=${1:?usage: lifecycle.sh IMAGE}

inner() {
  local case_=$1 out rc t0 t1
  # shellcheck source=/dev/null
  source /home/steam/server/functions.sh
  set -m  # background jobs would otherwise start with SIGINT ignored, which a trap cannot undo
  local SHADOW=/tmp/shadow; mkdir -p "$SHADOW" /home/steam/server-files/ConanSandbox/Mods
  local MODS_DIR=/home/steam/server-files/ConanSandbox/Mods
  # A stand-in whose command line matches what server_pid looks for.
  #   exits:  stops on SIGINT or SIGTERM
  #   lingers: on SIGINT it "saves" then keeps running under another command line (as Wine's
  #            process does after saving), so pgrep can no longer find it; only SIGTERM ends it
  start_stub() {
    case $1 in
      exits) ( exec -a ConanSandboxServer-Win64-Shipping.exe bash -c 'trap "exit 0" INT TERM; while :; do /bin/sleep 0.2; done' ) & ;;
      lingers) ( exec -a ConanSandboxServer-Win64-Shipping.exe bash -c 'trap "exec python3 -c \"import time; time.sleep(600)\"" INT; trap "exit 0" TERM; while :; do /bin/sleep 0.2; done' ) & ;;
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
  # Fakes first in PATH for the watchdog: rcon (players from /tmp/players), curl (Workshop reply), fast sleep.
  cat > "$SHADOW/rcon" <<'EOF'
#!/bin/bash
case "${@: -1}" in
  listplayers) cat /tmp/players ;;
  broadcast*) echo "${@: -1}" >> /tmp/broadcasts; echo ok ;;
esac
EOF
  cat > "$SHADOW/curl" <<'EOF'
#!/bin/bash
echo '{"response":{"result":1,"resultcount":1,"publishedfiledetails":[{"publishedfileid":"111","result":1,"time_updated":2}]}}'
EOF
  printf '#!/bin/bash\nexec /bin/sleep 0.1\n' > "$SHADOW/sleep"; chmod +x "$SHADOW"/*
  echo "Idx | Char name | Player name | User ID | Platform ID | Platform Name" > /tmp/players
  watchdog() { PATH="$SHADOW:$PATH" RCON_PASSWORD=x RCON_PORT=1 timeout "$1" bash -c 'SECONDS=3700; . /home/steam/server/watchdog.sh' 2>&1; }

  # shellcheck disable=SC2034  # WINE is read by the sourced shutdown_server
  case $case_ in
    wine-graceful|native-graceful)
      [ "$case_" = wine-graceful ] && WINE=true || WINE=false
      start_stub exits; out=$(shutdown_server); rc=$?
      [ $rc = 0 ] && ! alive && grep -q 'OK' <<<"$out" ;;
    wine-lingers)
      WINE=true; start_stub lingers; t0=$SECONDS; out=$(shutdown_server); rc=$?; t1=$SECONDS
      # Saved, outlived the wait, was ended by SIGTERM despite pgrep no longer seeing it.
      [ $rc = 1 ] && ! alive && grep -q 'forcing shutdown' <<<"$out" && [ $((t1 - t0)) -ge 29 ] ;;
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
    *) echo "unknown case $case_"; return 2 ;;
  esac
  local ok=$?
  [ $ok = 0 ] || { echo "--- output (rc=${rc:-?}):"; echo "$out" | tail -8; }
  return $ok
}

cases="wine-graceful native-graceful wine-lingers not-found scheduled-restart-when-empty scheduled-restart-lingering no-restart-with-players mod-update-restart no-restart-for-uninstalled-mod"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for c in $cases; do
  { { declare -f inner; echo 'inner "$@"'; } | docker run --rm -i --entrypoint bash "$IMAGE" -s "$c" > "$tmp/$c.out" 2>&1; echo $? > "$tmp/$c.rc"; } &
done
wait
fail=0
for c in $cases; do
  if [ "$(cat "$tmp/$c.rc")" = 0 ]; then echo "PASS $c"; else echo "FAIL $c"; sed 's/^/    /' "$tmp/$c.out"; fail=1; fi
done
[ $fail = 0 ] && echo "lifecycle OK: $IMAGE"
exit $fail
