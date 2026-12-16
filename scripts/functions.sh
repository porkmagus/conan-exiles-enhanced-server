#!/bin/bash

# shellcheck disable=SC2034  # read by start.sh and watchdog.sh, which source this file
MODS_DIR="/home/steam/server-files/ConanSandbox/Mods"

# shellcheck disable=SC2034  # read by init.sh, start.sh and healthcheck.sh
# start.sh makes LAUNCHED when it starts the game; init.sh makes READY when the game first answers.
LAUNCHED=/tmp/launched READY=/tmp/ready

# Log output is plain text. Colour is added only on a terminal, and never when NO_COLOR is set
# (https://no-color.org). ACCENT is HamCult's hot pink #E34C86 in the best form the terminal has.
# Every line goes to stdout, so the order in `docker logs` is the order it happened.
ACCENT=
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
  case "${COLORTERM:-}:${TERM:-}" in
    truecolor:*|24bit:*) ACCENT='38;2;227;76;134' ;;
    *:*256color*) ACCENT='38;5;168' ;;
    *) ACCENT='35' ;;
  esac
fi

# Log TAG MESSAGE: prints "[TAG]   MESSAGE". The message is printed literally.
# OK and READY are green, WARN amber, ERROR red, INFO uncoloured; the phase tags (INIT, UPDATE, MODS,
# BACKUP, START, STOP, RESTART) are in the accent colour.
# The native game writes its log in blocks that end in the middle of a line, so scripts that log while
# it runs set GAME_IS_LOGGING to start on a new line.
Log() {
  local label="[$1]" color="1;$ACCENT"
  if [ -n "${GAME_IS_LOGGING:-}" ] && [ "${WINE}" != "true" ]; then echo; fi
  case "$1" in
    OK)    label="[ OK ]"; color='1;32' ;;
    READY) color='1;32' ;;
    WARN)  color='1;33' ;;
    ERROR) color='1;31' ;;
    INFO)  color= ;;
  esac
  if [ -n "$ACCENT" ] && [ -n "$color" ]; then
    printf '\033[%sm%-8s\033[0m %s\n' "$color" "$label" "$2"
  else
    printf '%-8s %s\n' "$label" "$2"
  fi
}

# "1 mod", "2 mods": the number $1 and the word $2, with an s unless the number is 1.
plural() {
  if [ "$1" = 1 ]; then echo "1 $2"; else echo "$1 ${2}s"; fi
}

# The startup banner: the approved HamCult asset, printed whole and unmodified, then the game, the actual
# runtime and the image's commit.
Banner() {
  local os runtime image
  # The approved asset is the first output, whole and untouched; probing comes after it.
  if [ -n "$ACCENT" ]; then printf '\033[%sm' "$ACCENT"; fi
  cat /branding || Log ERROR "Cannot read /branding"
  if [ -n "$ACCENT" ]; then printf '\033[0m'; fi
  # shellcheck source=/dev/null
  os=$(. /etc/os-release && echo "$PRETTY_NAME")
  runtime="native Linux"
  if [ "${WINE}" = "true" ]; then
    runtime=$(wine --version 2>/dev/null || echo "Wine (version unknown)")
  fi
  image=$(cut -c1-7 /etc/hamcult-revision 2>/dev/null)
  case "$image" in ""|local) image="local build" ;; *) image="image $image" ;; esac
  if [ -n "$ACCENT" ]; then
    printf '\n\033[1;%sm%s\033[0m\n\033[2m%s\033[0m\n\n' "$ACCENT" "Conan Exiles Enhanced Dedicated Server" \
      "$os · $(uname -m) · $runtime · $image"
  else
    printf '\nConan Exiles Enhanced Dedicated Server\n%s · %s · %s · %s\n\n' "$os" "$(uname -m)" "$runtime" "$image"
  fi
}

set_ini_value() {
  crudini --set "$1" "$2" "$3" "$4" || { Log ERROR "Could not set $3 in $1"; return 1; }
}

# PID of the game (oldest match), or nothing if it is not running.
server_pid() {
  pgrep -o -f "ConanSandboxServer-(Linux|Win64)-Shipping"
}

# Runs DepotDownloader with the arguments after the log tag $1 and the name $2, and returns its status.
# It prints two lines per file, over 800 for an unchanged server, so its output goes to a file: the log
# gets one line every 30 s, and the last error if it fails.
DOWNLOAD_LOG=/tmp/depotdownloader.log
depot_download() {
  local tag=$1 name=$2 begin=$SECONDS beat status percent
  shift 2
  while sleep 30; do
    # DepotDownloader counts from 0 to 100% again for each depot.
    percent=$(grep -aoE '^ *[0-9]+(\.[0-9]+)?%' "$DOWNLOAD_LOG" | tail -n 1 | grep -oE '[0-9]+' | head -n 1)
    if [ -n "$percent" ]; then
      Log "$tag" "$name: downloading, $percent% of the current depot · $((SECONDS - begin)) s"
    else
      Log "$tag" "$name: still working · $((SECONDS - begin)) s"
    fi
  done &
  beat=$!
  /depotdownloader/DepotDownloader "$@" > "$DOWNLOAD_LOG" 2>&1
  status=$?
  kill "$beat"
  wait "$beat" 2>/dev/null
  [ "$status" = 0 ] || Log ERROR "$name download failed (status $status): $(grep -aiE 'error|unable|fail|abort|exception' "$DOWNLOAD_LOG" | tail -n 1 | tr -d '\000-\037')"
  return "$status"
}

# Downloads or updates the server files. Returns DepotDownloader's status.
install() {
  local os="linux" build="Linux"
  if [ "${WINE}" = "true" ]; then
    os="windows" build="Windows"
  fi
  Log UPDATE "Checking Steam for server updates (app 443030, $build build)"
  depot_download UPDATE "Server" \
    -app 443030 \
    -os "$os" \
    -cellid 0 \
    -dir /home/steam/server-files \
    -validate
}

# Prints the Workshop IDs in MODS, in order, one per line. Entries that are not
# a number, and repeated IDs, are dropped (with a warning when $1 is "warn").
mod_ids() {
  local id seen=" "
  local -a entries
  IFS=',' read -ra entries <<< "${MODS}"
  for id in "${entries[@]}"; do
    id="${id//[[:space:]]/}"
    [ -n "$id" ] || continue
    if [[ "$id" =~ ^[0-9]+$ && "$seen" != *" $id "* ]]; then
      seen+="$id "
      echo "$id"
    elif [ "$1" = warn ]; then
      Log WARN "Ignoring MODS entry '$id' (not a Workshop ID, or listed twice)" >&2
    fi
  done
}

# One Workshop request for all IDs given. Prints "ID TIME_UPDATED" per mod, in
# request order; an ID Steam does not know is left out. Fails if Steam gives no usable reply.
get_mod_times() {
  local i=0 body="itemcount=$#" id
  for id in "$@"; do
    body+="&publishedfileids[$i]=$id"
    i=$((i + 1))
  done
  curl -fsS --max-time 30 --retry 2 -d "$body" \
    https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/ \
    | python3 -c '
import json, sys
for mod in json.load(sys.stdin)["response"]["publishedfiledetails"]:
    if mod.get("time_updated"):
        print(int(mod["publishedfileid"]), int(mod["time_updated"]))' 2>/dev/null
}

# True once the stopping game with PID $1 has logged its last line since the stop began, which it does
# after saving. "PreExit Game" alone is too early: the save goes on after it.
server_logged_its_end() {
  local log=/home/steam/server-files/ConanSandbox/Saved/Logs/ConanSandbox.log
  [ "$log" -nt "/tmp/stopping-$1" ] \
    && tail -c 200000 "$log" 2>/dev/null | sed '0,/PreExit Game/d' | grep -qa ClientLoadingScreenStopped
}

# True once the stopping game with PID $1 has finished saving: it has logged its last line, and nothing
# has written to the world database for 2 s.
server_has_saved() {
  server_logged_its_end "$1" \
    && [ -z "$(find /home/steam/server-files/ConanSandbox/Saved -maxdepth 1 -name '*.db*' -newermt '2 seconds ago' -print -quit)" ]
}

# Attempt to shutdown the server gracefully
# Returns 0 once the game's log confirms the save
# Returns 1 if it does not, or if there is no server to stop
shutdown_server() {
  local return_val=0 pid GAME_IS_LOGGING=1
  Log STOP "Stopping: the server saves the world first"

  pid=$(server_pid)

  if [ -n "$pid" ]; then
    # Under Wine, SIGTERM ends the Windows server at once without saving;
    # SIGINT reaches it as a console Ctrl-C, so it saves the world and exits.
    # The game takes a second Ctrl-C as "force quit", so a stop that arrives during
    # another one (docker stop during a watchdog restart) only waits with it.
    # If the marker cannot be made (full disk), the server must still be asked to save.
    if ! mkdir "/tmp/stopping-$pid" 2>/dev/null && [ -d "/tmp/stopping-$pid" ]; then
      Log STOP "The server is already stopping"
    elif [ "${WINE}" = "true" ]; then
      kill -SIGINT "$pid"
    else
      kill -SIGTERM "$pid"
    fi

    # 150 s to save: less than the stop_grace_period of 180 s, after which Docker kills everything.
    local count=0
    while [ $count -lt 150 ] && kill -0 "$pid" 2>/dev/null && ! server_has_saved "$pid"; do
      sleep 1
      count=$((count + 1))
    done

    if server_has_saved "$pid"; then
      # The game hangs after saving instead of exiting.
      kill -SIGTERM "$pid" 2>/dev/null
      Log OK "World saved; server stopped · $count s"
    elif kill -0 "$pid" 2>/dev/null; then
      Log WARN "The save was not confirmed within $count s; forcing the stop"
      # Use the PID we already hold: once the Windows process has saved, its command
      # line is empty and pgrep can no longer find it.
      kill -SIGTERM "$pid"
      return_val=1
    elif server_logged_its_end "$pid"; then
      Log OK "World saved; server stopped · $count s"
    else
      Log WARN "The server stopped after $count s, but its log does not confirm that the world was saved"
      return_val=1
    fi
  else
    Log WARN "No server process to stop"
    return_val=1
  fi

  return "$return_val"
}
