#!/bin/bash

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
  # shellcheck source=/dev/null
  os=$(. /etc/os-release && echo "$PRETTY_NAME")
  runtime="native Linux"
  if [ "${WINE}" = "true" ]; then
    runtime=$(wine --version 2>/dev/null || echo "Wine (version unknown)")
  fi
  if [ -n "$amber" ]; then printf '\033[%sm' "$amber"; fi
  cat /branding
  if [ -n "$amber" ]; then printf '\033[0m'; fi
  printf '\nConan Exiles Enhanced Dedicated Server\n%s · %s · %s\n\n' "$os" "$(uname -m)" "$runtime"
}

set_ini_value() {
  crudini --set "$1" "$2" "$3" "$4"
}

install() {
  Log UPDATE "Installing Conan Exiles Enhanced Dedicated Server"

  local os="linux"
  if [ "${WINE}" = "true" ]; then
    os="windows"
  fi

  /depotdownloader/DepotDownloader \
    -app 443030 \
    -os "$os" \
    -cellid 0 \
    -dir /home/steam/server-files \
    -validate

  Log OK "Server install complete"
}

get_mod_time_updated() {
  curl -s -d "itemcount=1&publishedfileids[0]=$1" \
    https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/ \
    | grep -o '"time_updated":[0-9]*' | cut -d: -f2
}

# Attempt to shutdown the server gracefully
# Returns 0 if it is shutdown
# Returns 1 if it is not able to be shutdown
shutdown_server() {
  local return_val=0
  Log STOP "Attempting graceful server shutdown"

  local pid
  pid=$(pgrep -f "ConanSandboxServer-(Linux|Win64)-Shipping")

  if [ -n "$pid" ]; then
    # Under Wine, SIGTERM ends the Windows server at once without saving;
    # SIGINT reaches it as a console Ctrl-C, so it saves the world and exits.
    if [ "${WINE}" = "true" ]; then
      kill -SIGINT "$pid"
    else
      kill -SIGTERM "$pid"
    fi

    local count=0
    while [ $count -lt 30 ] && kill -0 "$pid" 2>/dev/null; do
      sleep 1
      count=$((count + 1))
    done

    if kill -0 "$pid" 2>/dev/null; then
      Log WARN "Server did not shutdown gracefully, forcing shutdown"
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
