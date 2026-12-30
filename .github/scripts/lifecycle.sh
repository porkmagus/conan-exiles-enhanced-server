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
  #   exits:  logs a finished save and stops on SIGINT or SIGTERM
  #   crashes: stops on SIGINT, and its log says nothing about a save
  #   term:   stops on SIGTERM only, as the native server is asked to
  #   lingers: on SIGINT it "saves" then keeps running under another command line (as Wine's
  #            process does after saving), so pgrep can no longer find it; only SIGTERM ends it
  start_stub() {
    case $1 in
      exits) ( exec -a ConanSandboxServer-Win64-Shipping.exe bash -c 'trap "printf \"PreExit Game\nClientLoadingScreenStopped\n\" >> \"$0/Logs/ConanSandbox.log\"; exit 0" INT TERM; while :; do /bin/sleep 0.2; done' "$SAVED" ) & ;;
      crashes) ( exec -a ConanSandboxServer-Win64-Shipping.exe bash -c 'trap "exit 1" INT; while :; do /bin/sleep 0.2; done' ) & ;;
      term) ( exec -a ConanSandboxServer-Linux-Shipping bash -c 'trap "" INT; trap "printf \"PreExit Game\nClientLoadingScreenStopped\n\" >> \"$0/Logs/ConanSandbox.log\"; exit 0" TERM; while :; do /bin/sleep 0.2; done' "$SAVED" ) & ;;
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
  # cut fails part-way and leaves a damaged file at its final path (as 3.4.0 does, which writes in place),
  # moved dies after it moved a file to its staging folder to rewrite it (as 3.4.0 does for a changed file),
# multi installs a mod with two PAK files. A word that starts with slow takes 3 s first, noting in
# /tmp/dd-times when it began and ended, then does the rest.
  cat > /depotdownloader/DepotDownloader <<'EOF'
#!/bin/bash
mod=server
while [ $# -gt 0 ]; do case $1 in -dir) dir=$2 ;; -pubfile) mod=$2 ;; esac; shift; done
echo "$mod" >> /tmp/dd-calls
for i in {1..400}; do echo "Validating file$i"; echo " 50.00% file$i"; done
mode=$(cat "/tmp/dd-$mod" 2>/dev/null)
case $mode in slow*) echo "begin $(date +%s.%N)" >> /tmp/dd-times; /bin/sleep 3; echo "end $(date +%s.%N)" >> /tmp/dd-times; mode=${mode#slow} ;; esac
[ "$mode" != offline ] || { echo "Error: no connection"; exit 1; }
mkdir -p "$dir"; /bin/sleep 0.05
file="$dir/mod$mod.pak"; [ "$mod" != server ] || file="$dir/ConanSandboxServer.sh"
[ "$mode" != cut ] || { echo DAMAGED > "$file"; echo "Error: connection lost"; exit 1; }
[ "$mode" != moved ] || { mkdir -p "$dir/.DepotDownloader/staging"; mv "$dir/lib.so" "$dir/.DepotDownloader/staging/"; exit 137; }
rm -rf "$dir/.DepotDownloader/staging"
echo "Total downloaded: $(cat /tmp/dd-bytes 2>/dev/null || echo 0) bytes (0 bytes uncompressed) from 1 depots"
[ "$mod" != server ] || [ -e "$dir/lib.so" ] || touch "$dir/lib.so"
if [ "$mod" = server ]; then printf '#!/bin/bash\necho GAME-UP\n' > "$file"; else echo "pak $mod" > "$file"; fi
[ "$mode" != multi ] || echo "second pak $mod" > "$dir/mod${mod}b.pak"
EOF
  mkdir /tmp/fakenet; cp "$SHADOW/curl" /tmp/fakenet/
  # An installed mod $1 with the update time $2, which is older than the stand-in Workshop's.
  installed_mod() { mkdir -p "$MODS_DIR/$1"; echo GOOD > "$MODS_DIR/$1/mod$1.pak"; echo "$2" > "$MODS_DIR/$1/.updated"; }
  # A world whose database holds one row, beside a copy the game made itself.
  real_world() {
    mkdir -p "$SAVED/Config"; echo x > "$SAVED/Config/Game.ini"; touch "$SAVED/game_0_backup_1.db"
    python3 -c 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("create table t(x)"); c.execute("insert into t values(42)"); c.commit()' "$SAVED/game_0.db"
  }
  # The same in write-ahead-log mode, as the game keeps it, left as a crash leaves it: the row is only in the log.
  wal_world() {
    mkdir -p "$SAVED/Config"; echo x > "$SAVED/Config/Game.ini"
    python3 -c 'import os, sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("pragma journal_mode=wal"); c.execute("create table t(x)"); c.execute("insert into t values(42)"); c.commit(); os._exit(0)' "$SAVED/game_0.db"
    [ -s "$SAVED/game_0.db-wal" ]
  }
  BACKUPS=/home/steam/server-files/backups
  # True if the last start worked and there are $1 backups. Their names hold the second, so it waits for the next one.
  backups() { /bin/sleep 1; [ $rc = 0 ] && [ "$(find "$BACKUPS" -type f 2>/dev/null | wc -l)" = "$1" ]; }
  not_started() { [ $rc != 0 ] && ! grep -q '\[START\]' <<<"$out"; }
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
      [ $rc = 1 ] && ! alive && grep -q 'forcing the stop' <<<"$out" && [ $((t1 - t0)) -ge 14 ] ;;
    stop-ends-once-saved)
      WINE=true; start_stub saves; t0=$SECONDS; out=$(shutdown_server); rc=$?; t1=$SECONDS
      [ $rc = 0 ] && ! alive && grep -q 'OK.*World saved; server stopped' <<<"$out" && [ "$(tail -n 1 "$SAVED/game_0.db-wal")" = 7 ] \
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
    exit-without-a-save-is-reported)
      WINE=true; start_stub crashes; out=$(shutdown_server); rc=$?
      [ $rc = 1 ] && ! alive && grep -q 'WARN.*does not confirm' <<<"$out" && ! grep -q 'OK' <<<"$out" ;;
    not-found)
      out=$(shutdown_server); rc=$?
      [ $rc = 1 ] && grep -q 'No server process' <<<"$out" ;;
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
    mod-update-restart-when-empty)
      start_stub exits; mkdir -p "$MODS_DIR/111"; echo 1 > "$MODS_DIR/111/.updated"
      out=$(MODS=111 MOD_UPDATE_RESTART=false MOD_UPDATE_RESTART_WHEN_EMPTY=true MOD_UPDATE_CHECK_SECONDS=60 RESTART_INTERVAL_HOURS=0 RESTART_WARNING_MINUTES=2 WINE=true watchdog 60); rc=$?
      [ $rc = 0 ] && ! alive && grep -q 'mod update, nobody is online' <<<"$out" && ! [ -e /tmp/broadcasts ] ;;
    no-mod-restart-when-empty-with-players)
      # Empty-only wins even when the forced mod-update restart is also on.
      start_stub exits; echo "0 | Conan | Someone | 1 | 2 | Steam" >> /tmp/players; mkdir -p "$MODS_DIR/111"; echo 1 > "$MODS_DIR/111/.updated"
      out=$(MODS=111 MOD_UPDATE_RESTART=true MOD_UPDATE_RESTART_WHEN_EMPTY=true MOD_UPDATE_CHECK_SECONDS=10 RESTART_INTERVAL_HOURS=0 RESTART_WARNING_MINUTES=2 WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive ;;
    empty-check-uses-the-when-empty-timer)
      # start_stub exits with the header only in /tmp/players; replace it with a player, then
      # remove that player after a moment so the fast empty-only poll can see the server empty.
      start_stub exits; mkdir -p "$MODS_DIR/111"; echo 1 > "$MODS_DIR/111/.updated"
      echo "0 | Conan | Someone | 1 | 2 | Steam" > /tmp/players
      { /bin/sleep 1; echo "Idx | Char name | Player name | User ID | Platform ID | Platform Name" > /tmp/players; } &
      out=$(MODS=111 MOD_UPDATE_RESTART=false MOD_UPDATE_RESTART_WHEN_EMPTY=true MOD_UPDATE_CHECK_SECONDS=10 RESTART_INTERVAL_HOURS=0 WINE=true watchdog 60); rc=$?
      [ $rc = 0 ] && ! alive && grep -q 'mod update, nobody is online' <<<"$out" ;;
    no-mod-restart-when-empty-without-rcon)
      start_stub exits; rm /tmp/players; mkdir -p "$MODS_DIR/111"; echo 1 > "$MODS_DIR/111/.updated"
      out=$(MODS=111 MOD_UPDATE_RESTART=false MOD_UPDATE_RESTART_WHEN_EMPTY=true MOD_UPDATE_CHECK_SECONDS=10 RESTART_INTERVAL_HOURS=0 WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive ;;
    watchdog-does-not-repeat-mod-warnings)
      # start.sh warns once per start about a MODS entry it ignores; the watchdog checks every 10 minutes.
      start_stub exits; installed_mod 111 2
      out=$(MODS=111,111,abc MOD_UPDATE_RESTART=true RESTART_INTERVAL_HOURS=0 WINE=true watchdog 6); rc=$?
      [ $rc = 124 ] && alive && ! grep -q 'Ignoring MODS entry' <<<"$out" ;;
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
    broken-off-download-is-not-started-without-updates)
      start; echo cut > /tmp/dd-server; start; not_started || return 1
      start UPDATE_ON_START=false; not_started && grep -q 'ERROR.*did not finish' <<<"$out" || return 1
      echo ok > /tmp/dd-server; start; [ $rc = 0 ] || return 1
      # A start that was killed before it changed anything leaves a working server.
      touch /home/steam/server-files/.update-unfinished
      for _ in 1 2; do start UPDATE_ON_START=false; [ $rc = 0 ] && grep -q GAME-UP <<<"$out" || return 1; done ;;
    file-left-in-staging-is-noticed)
      start; echo moved > /tmp/dd-server; start; not_started || return 1
      echo offline > /tmp/dd-server; start; not_started || return 1
      echo ok > /tmp/dd-server; start; [ $rc = 0 ] && [ -e /home/steam/server-files/lib.so ] ;;
    download-log-is-short)
      start MODS=111; [ $rc = 0 ] && [ "$(wc -l <<<"$out")" -lt 15 ] && ! grep -q Validating <<<"$out" || return 1
      echo offline > /tmp/dd-server; start; grep -q 'ERROR.*no connection' <<<"$out" ;;
    mods-order-and-failure)
      echo cut > /tmp/dd-333; start MODS=222,333,111
      [ "$(cat "$MODS_DIR/modlist.txt")" = $'*222\\mod222.pak\n*111\\mod111.pak' ] && grep -q 'left out of modlist.txt: 333' <<<"$out" && grep -q GAME-UP <<<"$out" ;;
    world-is-not-started-without-a-mod)
      start MODS=222; touch "$SAVED/game_0.db"; echo cut > /tmp/dd-333
      start MODS=222,333; not_started && grep -q 'ERROR.*missing: 333' <<<"$out" || return 1
      start 'MODS=222;111'; not_started && grep -q 'ERROR.*commas' <<<"$out" || return 1
      # Taking the mod off the list is the operator's choice.
      start MODS=222; [ $rc = 0 ] && grep -q GAME-UP <<<"$out" || return 1
      start MODS=; [ $rc = 0 ] && grep -q GAME-UP <<<"$out" ;;
    killed-mod-replacement-is-undone)
      # The start is killed just before its first, then just before its second rename of the mod's folders.
      for n in 1 2; do
        rm -rf "${MODS_DIR:?}"/{*,.[!.]*} /tmp/renames; installed_mod 111 1; touch "$SAVED/game_0.db"; echo ok > /tmp/dd-111
        printf '#!/bin/bash\necho >> /tmp/renames\n[ "$(wc -l < /tmp/renames)" != %s ] || { kill -9 $PPID; exit 1; }\nexec /bin/mv "$@"\n' $n > /tmp/fakenet/mv
        chmod +x /tmp/fakenet/mv; start MODS=111; rm /tmp/fakenet/mv; [ $rc = 137 ] || return 1
        echo offline > /tmp/dd-111; start MODS=111
        [ $rc = 0 ] && [ "$(cat "$MODS_DIR/111/mod111.pak")" = GOOD ] && [ "$(cat "$MODS_DIR/modlist.txt")" = '*111\mod111.pak' ] \
          && [ "$(ls -A "$MODS_DIR")" = $'111\nmodlist.txt' ] || return 1
      done
      # Killed after the new copy was in place: the old one is left over.
      installed_mod .previous-111 1; echo ok > /tmp/dd-111; start MODS=111
      [ "$(cat "$MODS_DIR/111/mod111.pak")" = "pak 111" ] && [ "$(ls -A "$MODS_DIR")" = $'111\nmodlist.txt' ] ;;
    mod-copy-or-replacement-fails)
      # As on a full disk: cp stops half-way, then mv cannot put the new copy in place.
      printf '#!/bin/bash\n[ "$1" = -a ] || exec /bin/cp "$@"\nmkdir "$3"; echo HALF > "$3/mod111.pak"; exit 1\n' > /tmp/fakenet/cp
      printf '#!/bin/bash\n[[ "$2" != */.updating-* ]] || exit 1\nexec /bin/mv "$@"\n' > /tmp/fakenet/mv
      chmod +x /tmp/fakenet/*; touch "$SAVED/game_0.db"
      for tool in cp mv; do
        installed_mod 111 1; start MODS=111; rm "/tmp/fakenet/$tool"
        [ $rc = 0 ] && [ "$(cat "$MODS_DIR/111/mod111.pak")" = GOOD ] && [ "$(ls -A "$MODS_DIR")" = $'111\nmodlist.txt' ] \
          && grep -q 'ERROR.*Mod 111: cannot' <<<"$out" || return 1
      done ;;
    unwritable-modlist-is-not-started)
      start MODS=111; printf '#!/bin/bash\ncase "${@: -1}" in */modlist.txt) exit 1 ;; esac\nexec /bin/mv "$@"\n' > /tmp/fakenet/mv; chmod +x /tmp/fakenet/mv
      start MODS=111,222; not_started && [ "$(cat "$MODS_DIR/modlist.txt")" = '*111\mod111.pak' ] || return 1
      # With MODS empty, a list that cannot be removed would keep its mods loaded.
      printf '#!/bin/bash\ncase "${@: -1}" in */modlist.txt) exit 1 ;; esac\nexec /bin/rm "$@"\n' > /tmp/fakenet/rm; chmod +x /tmp/fakenet/rm
      start MODS=; not_started && grep -q 'ERROR.*Cannot remove the mod list' <<<"$out" ;;
    deleted-pak-is-downloaded-again)
      start MODS=111; rm "$MODS_DIR/111/mod111.pak"; start MODS=111
      [ -s "$MODS_DIR/111/mod111.pak" ] && [ "$(cat "$MODS_DIR/modlist.txt")" = '*111\mod111.pak' ] ;;
    world-is-backed-up-before-a-change)
      start MODS=111; real_world; start MODS=111; backups 0 || return 1
      start MODS=111,222; backups 1 || return 1            # another mod list
      start MODS=111,222; backups 1 || return 1            # nothing changed
      echo 1 > "$MODS_DIR/111/.updated"; start MODS=111,222; backups 2 || return 1
      echo 5 > /tmp/dd-bytes; start MODS=111,222; backups 3 || return 1; rm /tmp/dd-bytes
      local first; first=$(find "$BACKUPS" -type f | sort | head -n 1)
      start MODS=; backups 3 && [ ! -e "$first" ] || return 1
      # Unpacked as in docs/operations.md, the newest one is the world, its settings and the list it ran with.
      mkdir /tmp/restore; tar -xzf "$(find "$BACKUPS" -type f | sort | tail -n 1)" -C /tmp/restore
      cd /tmp/restore/server-files/ConanSandbox || return 1
      [ "$(python3 -c 'import sqlite3; print(sqlite3.connect("Saved/game_0.db").execute("select x from t").fetchone()[0])')" = 42 ] \
        && [ -e Saved/Config/Game.ini ] && [ ! -e Saved/game_0_backup_1.db ] && [ "$(wc -l < Mods/modlist.txt)" = 2 ] \
        && [ "$(find "$BACKUPS" -type f -perm 600 | wc -l)" = 3 ] ;;
    backup-survives-failures)
      start MODS=111; real_world
      # A start that changed a mod and then failed: the next one still makes the backup.
      echo 1 > "$MODS_DIR/111/.updated"; echo cut > /tmp/dd-333
      start MODS=111,333; not_started && [ ! -e "$BACKUPS" ] || return 1
      start MODS=111; backups 1 || return 1
      # Each failure below: not started with the changed list, nothing left half-written, the mark and the
      # good backup kept. No space, then tar, sync and the rename fail.
      # The log gives the ways on: a fix, or starting once without the backup.
      kept() { not_started && [ "$(find "$BACKUPS" -type f | wc -l)" = 1 ] && [ -e "$SAVED/.backup-due" ] \
        && [ "$(cat "$MODS_DIR/modlist.txt")" = '*111\mod111.pak' ] && grep -q 'INFO.*To go on, do one of these' <<<"$out" \
        && grep -q 'INFO.*1\. ' <<<"$out" && grep -q 'INFO.*2\. .*Saved/.start-without-backup' <<<"$out"; }
      printf '#!/bin/bash\necho Avail; echo 10\n' > /tmp/fakenet/df
      printf '#!/bin/bash\nfor a; do [ "$p" != -cf ] || echo HALF > "$a"; p=$a; done; exit 1\n' > /tmp/fakenet/tar
      printf '#!/bin/bash\n[[ "$*" != *backups* ]] || exit 1; exec /bin/sync "$@"\n' > /tmp/fakenet/sync
      printf '#!/bin/bash\n[[ "$*" != *backups/world-* ]] || exit 1; exec /bin/mv "$@"\n' > /tmp/fakenet/mv
      for tool in df tar sync mv; do
        chmod +x "/tmp/fakenet/$tool"; start MODS=111,222; rm "/tmp/fakenet/$tool"
        kept && grep -q 'ERROR.*\(twice its size\|could not be backed up\)' <<<"$out" || { echo "after $tool"; return 1; }
      done
      # A damaged database: not started, named, the good backup kept.
      cp "$SAVED/game_0.db" /tmp/good.db; printf 'SQLite format 3 damaged' > "$SAVED/game_0.db"
      start MODS=111,222; kept && grep -q 'ERROR.*failed SQLite.*game_0.db' <<<"$out" && grep -q 'INFO.*1\. Restore the newest backup' <<<"$out" || return 1
      # The second way: the operator keeps a copy and asks for one start without the backup.
      touch "$SAVED/.start-without-backup"; start MODS=111,222
      [ $rc = 0 ] && grep -q 'WARN.*without a backup this once' <<<"$out" && [ "$(find "$BACKUPS" -type f | wc -l)" = 1 ] \
        && [ ! -e "$SAVED/.start-without-backup" ] && [ ! -e "$SAVED/.backup-due" ] || return 1
      # Once the world is fine, a change is backed up again.
      cp /tmp/good.db "$SAVED/game_0.db"; start MODS=111; backups 2 && [ ! -e "$SAVED/.backup-due" ] || return 1
      # A request left behind when no backup was due is used up, and does not skip a later one.
      touch "$SAVED/.start-without-backup"; start MODS=111; [ ! -e "$SAVED/.start-without-backup" ] || return 1
      start MODS=111,222; backups 3 ;;
    backup-of-a-killed-update-and-wal-world)
      # Killed after the game download finished, before it marked the world for a backup.
      start; wal_world || return 1
      touch /home/steam/server-files/.update-unfinished
      start; backups 1 || return 1
      mkdir /tmp/restore; tar -xzf "$(find "$BACKUPS" -type f)" -C /tmp/restore
      [ "$(python3 -c 'import sqlite3; print(sqlite3.connect("/tmp/restore/server-files/ConanSandbox/Saved/game_0.db").execute("select x from t").fetchone()[0])')" = 42 ] ;;
    mark-that-cannot-be-written-stops-the-start)
      start MODS=111; real_world; rm -f /tmp/dd-bytes
      printf '#!/bin/bash\n[[ "$*" != *.backup-due* ]] || exit 1; exec /bin/touch "$@"\n' > /tmp/fakenet/touch; chmod +x /tmp/fakenet/touch
      start MODS=111,222; not_started && grep -q 'ERROR.*backup-due' <<<"$out" && [ "$(cat "$MODS_DIR/modlist.txt")" = '*111\mod111.pak' ] || return 1
      # After a game download as well: the update stays unfinished, so the next start backs up.
      echo 5 > /tmp/dd-bytes; start MODS=111; not_started && [ -e /home/steam/server-files/.update-unfinished ] || return 1
      rm /tmp/fakenet/touch /tmp/dd-bytes; start MODS=111; backups 1 ;;
    unwritable-world-is-not-started)
      # As the steam user, who runs the server: root can write anything.
      chown -R steam:steam /home/steam /tmp/fakenet; rm -f /tmp/dd-calls /tmp/depotdownloader.log
      as_steam() { su steam -s /bin/bash -c "env WINE=false PATH=/tmp/fakenet:\$PATH bash $S/start.sh" > /tmp/start.log 2>&1; rc=$?; out=$(cat /tmp/start.log); }
      as_steam; [ $rc = 0 ] || return 1
      su steam -s /bin/bash -c "python3 -c 'import sqlite3; sqlite3.connect(\"$SAVED/game_0.db\").execute(\"create table t(x)\")'"
      chown root:root "$SAVED/game_0.db"
      as_steam; not_started && grep -q 'ERROR.*Cannot write to ConanSandbox/Saved/game_0.db' <<<"$out" || return 1
      chown steam:steam "$SAVED/game_0.db"; chown root:root "$SAVED"
      as_steam; not_started && grep -q 'ERROR.*Cannot write to ConanSandbox/Saved,' <<<"$out" || return 1
      # A settings file the container does not write may be read-only, as some operators keep them.
      local settings="$SAVED/Config/LinuxServer/ServerSettings.ini"; echo '[ServerSettings]' > "$settings"
      chown steam:steam "$SAVED" "$settings"; chmod 444 "$settings"; rm -f "$SAVED/Config/WindowsServer/ServerSettings.ini"
      as_steam; [ $rc = 0 ] && grep -q GAME-UP <<<"$out" ;;
    missing-or-cut-pak-is-downloaded-again)
      # A mod with two PAK files: one deleted, then one cut short. Both are found and downloaded again.
      echo multi > /tmp/dd-111; start MODS=111; [ "$(wc -l < "$MODS_DIR/modlist.txt")" = 2 ] || return 1
      rm "$MODS_DIR/111/mod111b.pak"; start MODS=111
      [ -s "$MODS_DIR/111/mod111b.pak" ] && [ "$(wc -l < "$MODS_DIR/modlist.txt")" = 2 ] || return 1
      truncate -s 2 "$MODS_DIR/111/mod111.pak"; start MODS=111
      [ "$(cat "$MODS_DIR/111/mod111.pak")" = "pak 111" ] || return 1
      # Without Steam, a mod missing a PAK is missing: an existing world does not start without it.
      touch "$SAVED/game_0.db"; echo offline > /tmp/dd-111; rm "$MODS_DIR/111/mod111b.pak"
      start MODS=111; not_started && grep -q 'ERROR.*missing: 111' <<<"$out" || return 1
      # A folder from before this check is taken as it is, and checked from then on.
      installed_mod 222 2; start MODS=222; [ $rc = 0 ] && [ -s "$MODS_DIR/222/.paks" ] ;;
    wrong-numbers-are-refused)
      for setting in PORT=abc QUERY_PORT=70000 RCON_PORT=1.5 MAX_PLAYERS=0; do
        start "$setting"; not_started && grep -q "ERROR.*${setting%=*}=" <<<"$out" || return 1
      done
      # The game uses PORT and PORT+1 over UDP; RCON is TCP.
      for setting in "PORT=65535" "QUERY_PORT=7777" "QUERY_PORT=7778" "PORT=27014"; do
        start "$setting"; not_started && grep -q "ERROR.*PORT+1" <<<"$out" || return 1
      done
      start PORT=65534 QUERY_PORT=65533 RCON_PORT=65534; [ $rc = 0 ] || return 1
      start PORT= MAX_PLAYERS=70 RCON_PORT=7777; [ $rc = 0 ] && grep -q 'game ports 7777-7778, .* 70 players' <<<"$out" ;;
    steam-out-of-reach)
      # Mods installed while Steam gives no update times count as complete...
      printf '#!/bin/bash\nexit 6\n' > /tmp/fakenet/curl; start MODS=111,222,333; [ $rc = 0 ] || return 1
      touch "$SAVED/game_0.db"; for m in server 111 222 333; do echo offline > "/tmp/dd-$m"; done; rm /tmp/dd-calls
      # ...and are used without waiting for each of them in turn.
      start MODS=111,222,333; [ $rc = 0 ] && grep -q GAME-UP <<<"$out" && [ "$(wc -l < "$MODS_DIR/modlist.txt")" = 3 ] \
        && [ "$(tr '\n' ' ' < /tmp/dd-calls)" = "server 111 " ] ;;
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
    mods-are-fetched-at-once)
      # Three changed mods that take 3 s each come down together: all three begin before the first ends.
      # The one that breaks off keeps its installed copy, the list keeps the order of MODS, and no working
      # copy is left behind.
      installed_mod 111 1; installed_mod 333 1
      echo slow > /tmp/dd-111; echo slow > /tmp/dd-222; echo slowcut > /tmp/dd-333
      start MODS=111,222,333
      [ $rc = 0 ] && grep -q 'OK.*3 of 3 mods ready · 2 downloaded · 1 kept' <<<"$out" \
        && [ "$(awk '$1 == "begin" { b++ } $1 == "end" { exit } END { print b }' /tmp/dd-times)" = 3 ] \
        && [ "$(cat "$MODS_DIR/111/mod111.pak")" = "pak 111" ] && [ "$(cat "$MODS_DIR/333/mod333.pak")" = GOOD ] \
        && [ "$(cat "$MODS_DIR/modlist.txt")" = $'*111\\mod111.pak\n*222\\mod222.pak\n*333\\mod333.pak' ] \
        && [ "$(ls -A "$MODS_DIR")" = $'111\n222\n333\nmodlist.txt' ] ;;
    watchdog-number-settings)
      # 08 is 8 hours: not yet after 1 h, due after 8 h.
      start_stub exits
      out=$(RESTART_INTERVAL_HOURS=08 MOD_UPDATE_RESTART=false WINE=true watchdog 6); rc=$?; [ $rc = 124 ] && alive || return 1
      out=$(UPTIME=28900 RESTART_INTERVAL_HOURS=08 MOD_UPDATE_RESTART=false WINE=true watchdog 60); rc=$?; [ $rc = 0 ] && ! alive || return 1
      # Not a number: warned about, and the default (5 warnings, no scheduled restart) applies.
      start_stub exits; mkdir -p "$MODS_DIR/111"; echo 1 > "$MODS_DIR/111/.updated"
      out=$(MODS=111 MOD_UPDATE_RESTART=true RESTART_INTERVAL_HOURS=1.5 RESTART_WARNING_MINUTES=abc WINE=true watchdog 60); rc=$?
      [ $rc = 0 ] && ! alive && [ "$(wc -l < /tmp/broadcasts)" = 5 ] && [ "$(grep -c 'WARN.*is not a whole number' <<<"$out")" = 2 ] ;;
    unreadable-ini-is-not-started)
      # The old RCON or admin password would stay in force.
      local ini=/home/steam/server-files/ConanSandbox/Saved/Config/LinuxServer/Game.ini
      mkdir -p "${ini%/*}"; printf '\xff\xfe[\0' > "$ini"; cp "$ini" /tmp/before
      start
      not_started && grep -q 'ERROR.*Could not set RconEnabled in .*Game.ini' <<<"$out" && cmp "$ini" /tmp/before ;;
    *) echo "unknown case $case_"; return 2 ;;
  esac
  local ok=$?
  [ $ok = 0 ] || { echo "--- output (rc=${rc:-?}):"; echo "$out" | tail -8; }
  return $ok
}

cases="watchdog-does-not-repeat-mod-warnings wine-graceful native-graceful wine-lingers stop-ends-once-saved slow-save-is-not-cut-off second-stop-joins-the-first stop-without-a-marker not-found scheduled-restart-when-empty scheduled-restart-lingering no-restart-with-players mod-update-restart mod-update-restart-when-empty no-mod-restart-when-empty-with-players empty-check-uses-the-when-empty-timer no-mod-restart-when-empty-without-rcon no-restart-for-uninstalled-mod no-restart-when-rcon-fails no-restart-on-blank-rcon-reply first-install-fails update-fails-offline broken-off-download-is-not-started mods-order-and-failure failed-mod-update-keeps-the-good-copy mods-are-fetched-at-once watchdog-number-settings unreadable-ini-is-not-started exit-without-a-save-is-reported broken-off-download-is-not-started-without-updates file-left-in-staging-is-noticed download-log-is-short world-is-not-started-without-a-mod killed-mod-replacement-is-undone mod-copy-or-replacement-fails unwritable-modlist-is-not-started deleted-pak-is-downloaded-again world-is-backed-up-before-a-change backup-survives-failures wrong-numbers-are-refused steam-out-of-reach backup-of-a-killed-update-and-wal-world mark-that-cannot-be-written-stops-the-start unwritable-world-is-not-started missing-or-cut-pak-is-downloaded-again"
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
import os, signal, socket, time
logs = "/home/steam/server-files/ConanSandbox/Saved/Logs"
os.makedirs(logs, exist_ok=True)
def end(word):
    print(word)
    if word == "STUB-SAVED":
        time.sleep(1)  # saving takes a moment, in which the stand-in rcon below answers
        if os.environ["STUB_LOGS_SAVE"] == "true":
            open(logs + "/ConanSandbox.log", "w").write("PreExit Game\nClientLoadingScreenStopped\n")
    os._exit(0)
def on(sig, word): signal.signal(sig, lambda *_: end(word))
wine = os.environ["WINE"] == "true"
on(signal.SIGINT, "STUB-SAVED" if wine else "STUB-LOST")
on(signal.SIGTERM, "STUB-LOST" if wine else "STUB-SAVED")
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 27015))
open("/tmp/launched", "w")
print("STUB-UP")
if not wine: print("a game line cut o", end="")  # as the native game writes its log
if "STUB_GAMELOG" in os.environ:  # a log as the game writes it: a mod, then another warning about it every second
    import threading
    def game():
        time.sleep(1)
        with open(logs + "/ConanSandbox.log", "w", buffering=1) as log:
            stamp = "[2026.12.18-22.00.00:000][  1]"
            log.write(stamp + "LogModManager: Mounting mod \x27Some Mod\x27 (folder \x27SomeMod\x27, Steam Workshop ID 42) (x)\n")
            for i in range(600):
                log.write(f"{stamp}LogScript: Warning: wave {i} in /Game/Mods/SomeMod/BP.BP_C\n"); time.sleep(1)
    threading.Thread(target=game, daemon=True).start()
info = b"\xff\xff\xff\xffI\x02stub\0ConanSandbox\0\0Conan Exiles\0\0\0\0\x28\0dw\0\0\0"
while True: s.sendto(info, s.recvfrom(1024)[1])' ConanSandboxServer-Linux-Shipping
EOF
# A stand-in rcon that answers only once the stop has begun: that answer must not be reported.
printf '#!/bin/sh\nuntil ls -d /tmp/stopping-* > /dev/null 2>&1; do sleep 0.1; done\n' > "$stub/rcon"
chmod 755 "$stub/start.sh" "$stub/rcon"
# The container's exit status says whether the save was confirmed: 0 if it was, 1 if not.
for saves in true false; do
  docker run -d --name "$name" -e PUID=1000 -e PGID=1000 -e RCON_PASSWORD=stub -e STUB_LOGS_SAVE=$saves \
    -v "$stub/rcon:/usr/local/bin/rcon:ro" -v "$stub/start.sh:/usr/local/lib/conan-server/start.sh:ro" "$IMAGE" > /dev/null
  for _ in $(seq 60); do if docker logs "$name" 2>&1 | grep -q READY; then break; fi; sleep 0.5; done
  docker stop -t 60 "$name" > /dev/null 2>&1
  log=$(docker logs "$name" 2>&1); code=$(docker inspect -f '{{.State.ExitCode}}' "$name"); docker rm -f "$name" > /dev/null 2>&1
  if [ $saves = true ] && grep -q STUB-SAVED <<<"$log" && [ "$(grep -c '^\[READY\]' <<<"$log")" = 1 ] && ! grep -q RCON <<<"$log" \
    && grep -q '^\[STOP\]' <<<"$log" && grep -q '^\[ OK \].*World saved; server stopped' <<<"$log" && [ "$code" = 0 ]; then echo "PASS stop-while-running"
  elif [ $saves = false ] && grep -q STUB-SAVED <<<"$log" && grep -q '^\[WARN\].*does not confirm' <<<"$log" && [ "$code" = 1 ]; then
    echo "PASS stop-without-a-confirmed-save"
  else echo "FAIL stop with STUB_LOGS_SAVE=$saves (exit $code)"; tail -8 <<<"$log" | sed 's/^/    /'; fail=1; fi
done
# Whatever happens to the summaries of the game's log, the server starts, answers, saves and stops as without them.
echo "== Summaries of the game's log, working and broken"
# The real program, which does not wait two minutes for the end of the loading here.
docker run --rm --entrypoint sed "$IMAGE" 's/^SETTLE = 120 /SETTLE = 1 /' gamelog.py > "$stub/works.py"
grep -q '^SETTLE = 1 ' "$stub/works.py" || { echo "FAIL gamelog.py has no SETTLE to shorten"; fail=1; }
cp "$stub/works.py" "$stub/killed.py"; cp "$stub/works.py" "$stub/hangs.py"; cp "$stub/works.py" "$stub/unreadable.py"
echo 'syntax error' > "$stub/broken.py"
gamelog_case() {
  local mode=$1 name="cee-gamelog-$$-$1" log code left=0
  docker run -d --name "$name" -e PUID=1000 -e PGID=1000 -e STUB_LOGS_SAVE=true -e STUB_GAMELOG=1 \
    -v "$stub/$mode.py:/usr/local/lib/conan-server/gamelog.py:ro" -v "$stub/start.sh:/usr/local/lib/conan-server/start.sh:ro" "$IMAGE" > /dev/null
  for _ in $(seq 60); do if docker logs "$name" 2>&1 | grep -q READY; then break; fi; sleep 0.5; done
  case $mode in
    works) [ "$(docker exec "$name" ps -o user= -C python3 | sort -u)" = steam ] || left=1 ;;
    killed) docker exec "$name" pkill -KILL -f gamelog.py; sleep 1 ;;
    hangs) docker exec "$name" pkill -STOP -f gamelog.py ;;
    unreadable) docker exec "$name" sh -c 'cd /home/steam/server-files/ConanSandbox/Saved/Logs && cp ConanSandbox.log new && chown steam new && chmod 200 new && mv new ConanSandbox.log' ;;
  esac
  sleep 4
  [ -z "$(docker exec "$name" ps -o stat= | grep Z)" ] || left=1
  docker stop -t 60 "$name" > /dev/null 2>&1
  log=$(docker logs "$name" 2>&1); code=$(docker inspect -f '{{.State.ExitCode}}' "$name"); docker rm -f "$name" > /dev/null 2>&1
  [ "$code" = 0 ] && [ $left = 0 ] && grep -q '^\[READY\]' <<<"$log" && grep -q '^\[ OK \].*World saved; server stopped' <<<"$log" && ! grep -q Traceback <<<"$log" \
    && case $mode in
      works) grep -q '^\[GAME\]   New warning: LogScript: wave ' <<<"$log" && grep -q '^\[GAME\]     Names an asset of mod: Some Mod (Workshop 42). Cause unconfirmed.$' <<<"$log" ;;
      broken) ! grep -q '\[GAME\]' <<<"$log" ;;
      unreadable) [ "$(grep -c "Cannot read the game's log" <<<"$log")" = 1 ] ;;
    esac && { echo "PASS summaries-$mode"; return; }
  echo "FAIL summaries-$mode (exit $code, left=$left)"; tail -12 <<<"$log" | sed 's/^/    /'; return 1
}
for mode in works broken killed hangs unreadable; do gamelog_case $mode > "$stub/$mode.out" 2>&1 & done
wait
cat "$stub"/*.out
[ "$(cat "$stub"/*.out | grep -c '^PASS')" = 5 ] || fail=1
rm -rf "$stub"

# The waits between failed starts. The stand-in start script plays one part per start of the container, and a
# stand-in sleep notes the waits in minutes instead of sleeping.
echo "== Waits after failed starts and crashes"
stub=$(mktemp -d) || exit 1
chmod 777 "$stub"
cat > "$stub/start.sh" <<'EOF'
#!/bin/bash
echo >> /stub/starts
case $(wc -l < /stub/starts) in
  1|2) exit 75 ;;                                             # a failed download: 1 and 2 minutes
  3) touch /tmp/launched; exit 1 ;;                           # a crash after the launch: 4
  4) touch -d '20 minutes ago' /tmp/launched; touch /tmp/ready; exit 1 ;;  # after a long run: none, starts over
  5) exit 75 ;;                                               # 1
  6) touch /tmp/launched; mkdir /tmp/stopping-1; exit 0 ;;    # a restart by the watchdog: none, and starts over
  7) exit 1 ;;                                                # a wrong setting: 1
  8) touch -d '20 minutes ago' /tmp/launched; exit 1 ;;       # a long run that never answered: 2
  9) exit 75 ;;                                               # 4
  *) echo STUB-DONE; exec /bin/sleep 600 ;;
esac
EOF
printf '#!/bin/bash\ncase $1 in *m) echo -n "$1 " >> /stub/waits ;; *) exec /bin/sleep "$@" ;; esac\n' > "$stub/sleep"
chmod 755 "$stub/start.sh" "$stub/sleep"
docker run -d --name "$name" --restart unless-stopped -e PUID=1000 -e PGID=1000 -v "$stub:/stub" \
  -v "$stub/start.sh:/usr/local/lib/conan-server/start.sh:ro" -v "$stub/sleep:/usr/local/bin/sleep:ro" "$IMAGE" > /dev/null
for _ in $(seq 120); do if docker logs "$name" 2>&1 | grep -q STUB-DONE; then break; fi; sleep 0.5; done
log=$(docker logs "$name" 2>&1); waits=$(cat "$stub/waits")
docker rm -f "$name" > /dev/null 2>&1; rm -rf "$stub"
if [ "$waits" = "1m 2m 4m 1m 1m 2m 4m " ] && [ "$(grep -c 'ERROR.*ended by itself' <<<"$log")" = 3 ]; then echo "PASS waits-after-failures"
else echo "FAIL waits-after-failures (waits: $waits)"; tail -8 <<<"$log" | sed 's/^/    /'; fail=1; fi

echo "== Entrypoint stop during such a wait"
stub=$(mktemp -d) || exit 1
printf '#!/bin/bash\nexit 75\n' > "$stub/start.sh"; chmod 755 "$stub/start.sh"
docker run -d --name "$name" -e PUID=1000 -e PGID=1000 -v "$stub/start.sh:/usr/local/lib/conan-server/start.sh:ro" "$IMAGE" > /dev/null
for _ in $(seq 60); do if docker logs "$name" 2>&1 | grep -q 'Trying again in 1 minute'; then break; fi; sleep 0.5; done
t0=$(date +%s); docker stop -t 20 "$name" > /dev/null; took=$(($(date +%s) - t0))
log=$(docker logs "$name" 2>&1); docker rm -f "$name" > /dev/null 2>&1; rm -rf "$stub"
if grep -q 'Trying again' <<<"$log" && [ "$took" -le 10 ]; then echo "PASS stop-while-waiting"
else echo "FAIL stop-while-waiting (${took}s)"; fail=1; fi

# As PID 1 the entrypoint ignores a SIGTERM that comes before it has a handler. The owner check before the start
# can take a while on a large or slow disk; here a stand-in find takes 8 s. The stop has to end the container
# once that is over, not wait out the stop timeout.
echo "== Entrypoint stop while it checks file owners"
stub=$(mktemp -d) || exit 1
printf '#!/bin/bash\necho STUB-FIND >&2; /bin/sleep 8; exec /usr/bin/find "$@"\n' > "$stub/find"; chmod 755 "$stub/find"
docker run -d --name "$name" -e PUID=1000 -e PGID=1000 -e UPDATE_ON_START=false -v "$stub/find:/usr/local/bin/find:ro" "$IMAGE" > /dev/null
for _ in $(seq 60); do if docker logs "$name" 2>&1 | grep -q STUB-FIND; then break; fi; sleep 0.5; done
t0=$(date +%s); docker stop -t 30 "$name" > /dev/null; took=$(($(date +%s) - t0))
state=$(docker inspect "$name" --format 'exit={{.State.ExitCode}}'); docker rm -f "$name" > /dev/null 2>&1; rm -rf "$stub"
if [ "$took" -le 15 ] && [ "$state" = exit=0 ]; then echo "PASS stop-while-checking-owners"
else echo "FAIL stop-while-checking-owners (${took}s, $state)"; fail=1; fi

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
