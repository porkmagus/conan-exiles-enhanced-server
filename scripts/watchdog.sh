#!/bin/bash
# shellcheck source=scripts/functions.sh
source "/usr/local/lib/conan-server/functions.sh"

rcon_command() {
  rcon --address "127.0.0.1:${RCON_PORT}" --password "${RCON_PASSWORD}" "$1"
}

# True if Steam has a newer version of an installed mod. A mod that is not installed, an update that the
# last start failed to download, and a mod installed while Steam gave no update time ("unknown") are skipped.
mods_have_updates() {
  local -a ids
  local id latest installed
  mapfile -t ids < <(mod_ids quiet)
  [ "${#ids[@]}" -gt 0 ] || return 1
  while read -r id latest; do
    installed=$(cat "$MODS_DIR/$id/.updated" 2>/dev/null)
    if [[ "$installed" =~ ^[0-9]+$ ]] && [ "$latest" != "$installed" ] \
      && [ "$latest" != "$(cat "$MODS_DIR/$id/.failed" 2>/dev/null)" ]; then
      return 0
    fi
  done < <(get_mod_times "${ids[@]}")
  return 1
}

# The reply starts with a header line, also when nobody is online. Without it the answer is unknown.
server_is_empty() {
  local players
  players=$(rcon_command "listplayers") || return 1
  grep -q '^Idx' <<< "$players" && ! grep -qE '^ *[0-9]+ *\|' <<< "$players"
}

restart_server() {
  GAME_IS_LOGGING=1 Log RESTART "Restarting: $1"
  shutdown_server
  exit 0
}

# Sets the variable $1 to a plain decimal number (08 is 8), or to the default $2 if it is empty or not one.
whole_number() {
  if [[ "${!1}" =~ ^[0-9]+$ ]]; then
    printf -v "$1" %d "$((10#${!1}))"
  else
    [ -z "${!1}" ] || Log WARN "$1='${!1}' is not a whole number; using $2"
    printf -v "$1" %d "$2"
  fi
}
whole_number RESTART_INTERVAL_HOURS 0
whole_number RESTART_WARNING_MINUTES 5
whole_number MOD_UPDATE_CHECK_SECONDS 60
if [ "${MOD_UPDATE_CHECK_SECONDS}" -lt 10 ]; then
  Log WARN "MOD_UPDATE_CHECK_SECONDS=${MOD_UPDATE_CHECK_SECONDS} is below 10; using 60"
  MOD_UPDATE_CHECK_SECONDS=60
fi

# An empty RCON password makes RCON unusable (the server refuses it), so restarts could not warn players
# and a scheduled restart could never see that the server is empty.
if [ -z "${RCON_PASSWORD}" ] && { [ "${MOD_UPDATE_RESTART}" = "true" ] || [ "${MOD_UPDATE_RESTART_WHEN_EMPTY}" = "true" ] || [ "${RESTART_INTERVAL_HOURS}" -gt 0 ]; }; then
  Log WARN "RCON_PASSWORD is empty: restarts will not warn players, scheduled restarts will not happen, and mod updates will not restart an empty server"
fi

update_pending=0
while true; do
  if [ "${MOD_UPDATE_RESTART_WHEN_EMPTY}" = "true" ]; then
    if [ "$update_pending" = 0 ]; then
      # Poll Workshop at the normal cadence until an update is pending.
      sleep 600
      if mods_have_updates; then
        update_pending=1
        if server_is_empty && server_is_empty; then
          restart_server "mod update, nobody is online"
        fi
        GAME_IS_LOGGING=1 Log RESTART "A mod has an update on Steam; players are online, restarting when the server is empty"
      fi
    else
      # An update is pending: check only whether the server has emptied, on the fast timer (local RCON, no Workshop traffic).
      sleep "${MOD_UPDATE_CHECK_SECONDS}" 2>/dev/null || sleep 60
      if server_is_empty && server_is_empty; then
        restart_server "mod update, nobody is online"
      fi
    fi
  elif [ "${MOD_UPDATE_RESTART}" = "true" ]; then
    sleep 600
    if mods_have_updates; then
      GAME_IS_LOGGING=1 Log RESTART "A mod has an update on Steam; restarting in $(plural "${RESTART_WARNING_MINUTES}" minute)${RCON_PASSWORD:+, with warnings in game}"
      for MINUTES in $(seq "${RESTART_WARNING_MINUTES}" -1 1); do
        rcon_command "broadcast Server restarting in $MINUTES minute(s) for a mod update"
        sleep 60
      done
      restart_server "mod update"
    fi
  else
    sleep 600
  fi

  if [ "${RESTART_INTERVAL_HOURS}" -gt 0 ] && [ "$SECONDS" -ge $((RESTART_INTERVAL_HOURS * 3600)) ] && server_is_empty; then
    restart_server "scheduled restart, nobody is online"
  fi
done
