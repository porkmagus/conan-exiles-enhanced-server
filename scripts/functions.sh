#!/bin/bash

# shellcheck disable=SC2034  # read by start.sh and watchdog.sh, which source this file
MODS_DIR="/home/steam/server-files/ConanSandbox/Mods"

# Log output is plain text. Colour is added only on a terminal, and never when
# NO_COLOR is set (https://no-color.org). Every line goes to stdout so the order
# in `docker logs` is the order it happened.
COLOR=
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
  COLOR=1
fi

# Log TAG MESSAGE: prints "[TAG]   MESSAGE". The message is printed literally.
# OK, WARN and ERROR are green, yellow and red; INFO is uncoloured; any other
# tag (INIT, UPDATE, MODS, START, STOP, RESTART) is cyan.
Log() {
  local label="[$1]" color=36
  case "$1" in
    OK)    label="[ OK ]"; color=32 ;;
    WARN)  color=33 ;;
    ERROR) color=31 ;;
    INFO)  color= ;;
  esac
  if [ -n "$COLOR" ] && [ -n "$color" ]; then
    printf '\033[1;%sm%-8s\033[0m %s\n' "$color" "$label" "$2"
  else
    printf '%-8s %s\n' "$label" "$2"
  fi
}

# The startup banner: the approved HamCult asset, printed whole and unmodified,
# then the game and the actual runtime.
Banner() {
  local amber='' os runtime
  if [ -n "$COLOR" ]; then
    case "${COLORTERM:-}:${TERM:-}" in
      truecolor:*|24bit:*) amber='38;2;214;166;76' ;;
      *:*256color*) amber='38;5;179' ;;
    esac
  fi
  # The approved asset is the first output, whole and untouched; probing comes after it.
  if [ -n "$amber" ]; then printf '\033[%sm' "$amber"; fi
  cat /branding || Log ERROR "Cannot read /branding"
  if [ -n "$amber" ]; then printf '\033[0m'; fi
  # shellcheck source=/dev/null
  os=$(. /etc/os-release && echo "$PRETTY_NAME")
  runtime="native Linux"
  if [ "${WINE}" = "true" ]; then
    runtime=$(wine --version 2>/dev/null || echo "Wine (version unknown)")
  fi
  printf '\nConan Exiles Enhanced Dedicated Server\n%s · %s · %s\n\n' "$os" "$(uname -m)" "$runtime"
}

set_ini_value() {
  crudini --set "$1" "$2" "$3" "$4" || Log ERROR "Could not set $3 in $1"
}

# PID of the game (oldest match), or nothing if it is not running.
server_pid() {
  pgrep -o -f "ConanSandboxServer-(Linux|Win64)-Shipping"
}

# Downloads or updates the server files. Returns DepotDownloader's status.
install() {
  local os="linux"
  if [ "${WINE}" = "true" ]; then
    os="windows"
  fi
  Log UPDATE "Checking for server updates (Steam app 443030, $os)"
  /depotdownloader/DepotDownloader \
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
    elif [ -n "$1" ]; then
      Log WARN "Ignoring MODS entry '$id' (not a Workshop ID, or listed twice)" >&2
    fi
  done
}

# One Workshop request for all IDs given. Prints "ID TIME_UPDATED" per mod, in
# request order; an ID Steam does not know is left out. Fails if Steam is unreachable.
get_mod_times() {
  local i=0 body="itemcount=$#" id
  for id in "$@"; do
    body+="&publishedfileids[$i]=$id"
    i=$((i + 1))
  done
  curl -fsS --max-time 30 -d "$body" \
    https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/ \
    | grep -oE '"publishedfileid":"[0-9]+","result"|"time_updated":[0-9]+' \
    | awk -F'[^0-9]+' '/publishedfileid/ { id = $2; next } id { print id, $2; id = "" }'
}

# True once the stopping game with PID $1 has finished saving: it has logged its last line since the stop
# began, and nothing has written to the world database for 2 s. "PreExit Game" alone is too early: the
# save goes on after it.
server_has_saved() {
  local saved=/home/steam/server-files/ConanSandbox/Saved
  [ "$saved/Logs/ConanSandbox.log" -nt "/tmp/stopping-$1" ] \
    && tail -c 200000 "$saved/Logs/ConanSandbox.log" 2>/dev/null | sed '0,/PreExit Game/d' | grep -qa ClientLoadingScreenStopped \
    && [ -z "$(find "$saved" -maxdepth 1 -name '*.db*' -newermt '2 seconds ago' -print -quit)" ]
}

# Attempt to shutdown the server gracefully
# Returns 0 if it is shutdown
# Returns 1 if it is not able to be shutdown
shutdown_server() {
  local return_val=0 pid
  Log STOP "Attempting graceful server shutdown"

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
      Log OK "Server shutdown gracefully"
    elif kill -0 "$pid" 2>/dev/null; then
      Log WARN "Server did not shutdown gracefully, forcing shutdown"
      # Use the PID we already hold: once the Windows process has saved, its command
      # line is empty and pgrep can no longer find it.
      kill -SIGTERM "$pid"
      return_val=1
    else
      Log OK "Server shutdown gracefully"
    fi
  else
    Log WARN "Server process not found"
    return_val=1
  fi

  return "$return_val"
}
