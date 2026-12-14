#!/bin/bash
# shellcheck source=scripts/functions.sh
source "/usr/local/lib/conan-server/functions.sh"

SERVER_FILES="/home/steam/server-files"

cd "$SERVER_FILES" || exit

PORT="${PORT:-7777}"
QUERY_PORT="${QUERY_PORT:-27015}"
RCON_PORT="${RCON_PORT:-25575}"
MAX_PLAYERS="${MAX_PLAYERS:-40}"
SERVER_NAME="${SERVER_NAME:-Conan Exiles Enhanced Server}"
MAP="${MAP:-/Game/Maps/ConanSandbox/ConanSandbox}"

if [ "${WINE}" = "true" ]; then
    EXEC="$SERVER_FILES/ConanSandbox/Binaries/Win64/ConanSandboxServer-Win64-Shipping.exe"
else
    EXEC="$SERVER_FILES/ConanSandboxServer.sh"
fi

# Ends a start that failed after using the network. Docker restarts a container that ran for over 10 s
# at once, so this waits first: 1 minute, doubling up to 16 while starts keep failing.
FAILED_STARTS=/tmp/failed-starts
retry_later() {
    local failures minutes
    failures=$(cat "$FAILED_STARTS" 2>/dev/null)
    failures=${failures:-0}
    minutes=$((failures < 4 ? 2 ** failures : 16))
    echo "$((failures + 1))" > "$FAILED_STARTS"
    Log INFO "Trying again in $minutes minute(s); restart the container to try now"
    sleep "${minutes}m"
    exit 1
}

world_exists() {
    compgen -G "$SERVER_FILES/ConanSandbox/Saved/*.db" > /dev/null
}

# A separator other than a comma would otherwise drop mods from the list without stopping the start.
if [[ "${MODS}" =~ [^0-9,[:space:]] ]] && world_exists; then
    Log ERROR "MODS may only hold Workshop IDs and commas. Not starting: this world could lose what its mods added"
    exit 1
fi

# Marks an update that has not finished. DepotDownloader writes files in place, so any file newer than
# the mark may be incomplete, and a file it was replacing may still be in its staging folder. Saves and
# settings are not its files.
UPDATE_MARK="$SERVER_FILES/.update-unfinished"
STAGING="$SERVER_FILES/.DepotDownloader/staging"
update_touched_files() {
    [ -n "$(find "$SERVER_FILES" -type f -newer "$UPDATE_MARK" -not -path "$SERVER_FILES/.DepotDownloader/*" \
        -not -path "$SERVER_FILES/ConanSandbox/Saved/*" -print -quit)" ] \
        || [ -n "$(find "$STAGING" -type f -print -quit 2>/dev/null)" ]
}

if [ "${UPDATE_ON_START:-true}" = "true" ]; then
    # A mark left by an earlier unfinished update stays, with its time.
    if [ ! -e "$UPDATE_MARK" ] && ! touch "$UPDATE_MARK"; then
        Log ERROR "Cannot write to server-files, so the server cannot be updated safely"
        exit 1
    fi
    if install; then
        rm -rf "$UPDATE_MARK" "$STAGING"
        Log OK "Server files are up to date ($SECONDS s, $(awk '/^Total downloaded/ { mb = $3 / 1000000 } END { printf "%d", mb }' "$DOWNLOAD_LOG") MB downloaded)"
    elif update_touched_files; then
        Log ERROR "Server download failed part-way, so the server files are incomplete; not starting them"
        Log INFO "The next try continues the download where it stopped."
        retry_later
    elif [ -f "$EXEC" ]; then
        rm -f "$UPDATE_MARK"
        Log WARN "Server update failed; starting the files already installed"
    else
        Log ERROR "Server download failed and no server is installed"
        retry_later
    fi
else
    Log WARN "UPDATE_ON_START is set to false, skipping server update"
    if [ -e "$UPDATE_MARK" ]; then
        if update_touched_files; then
            Log ERROR "The last server download did not finish, so the server files are incomplete; not starting them"
            Log INFO "Set UPDATE_ON_START=true until a start has finished the download."
            exit 1
        fi
        rm -f "$UPDATE_MARK"
    fi
fi

STEAM_APP_ID=440900
export SteamAppId="$STEAM_APP_ID"
export SteamGameId="$STEAM_APP_ID"
echo "$STEAM_APP_ID" > "$SERVER_FILES/steam_appid.txt"

if [ "${WINE}" != "true" ]; then
    mkdir -p "$SERVER_FILES/ConanSandbox/Binaries/Linux"
    echo "$STEAM_APP_ID" > "$SERVER_FILES/ConanSandbox/Binaries/Linux/steam_appid.txt"
    mkdir -p /home/steam/.steam/sdk64
    ln -sf "$SERVER_FILES/linux64/steamclient.so" /home/steam/.steam/sdk64/steamclient.so
fi

LINUX_CONFIG="$SERVER_FILES/ConanSandbox/Saved/Config/LinuxServer"
WINDOWS_CONFIG="$SERVER_FILES/ConanSandbox/Saved/Config/WindowsServer"
mkdir -p "$LINUX_CONFIG" "$WINDOWS_CONFIG"
cp -u -p "$LINUX_CONFIG"/*.ini "$WINDOWS_CONFIG"/ 2>/dev/null
cp -u -p "$WINDOWS_CONFIG"/*.ini "$LINUX_CONFIG"/ 2>/dev/null

if [ "${WINE}" = "true" ]; then
    CONFIG_DIR="$WINDOWS_CONFIG"
else
    CONFIG_DIR="$LINUX_CONFIG"
fi

# The RCON section belongs to the container; the rest of Game.ini belongs to the
# operator, so the keys are set in place instead of rewriting the file (the game
# itself never writes the [RconPlugin] section).
set_ini_value "$CONFIG_DIR/Game.ini" "RconPlugin" "RconEnabled" "1"
set_ini_value "$CONFIG_DIR/Game.ini" "RconPlugin" "RconPassword" "${RCON_PASSWORD}"
set_ini_value "$CONFIG_DIR/Game.ini" "RconPlugin" "RconPort" "${RCON_PORT}"

if [ -n "${ADMIN_PASSWORD}" ]; then
    set_ini_value "$CONFIG_DIR/ServerSettings.ini" "ServerSettings" "AdminPassword" "${ADMIN_PASSWORD}"
fi

has_pak() {
    [ -n "$(find "$1" -name "*.pak" -size +0 -print -quit 2>/dev/null)" ]
}

# Downloads mod $1, whose Workshop update time is $2 (empty if unknown). DepotDownloader patches files in
# place, so an installed mod is updated in a copy, which replaces it only when complete. A first download
# has nothing to protect: it stays in place, so a retry continues it. A mod with an .updated file is complete.
MOD_COPY="$MODS_DIR/.updating"
download_mod() {
    local dir="$MODS_DIR/$1" old="$MODS_DIR/.previous-$1" target
    target="$dir"
    if [ -s "$dir/.updated" ]; then
        target="$MOD_COPY"
        rm -rf "$target"
        cp -a "$dir" "$target" || { Log ERROR "Mod $1: cannot make a copy to update"; return 1; }
    fi
    depot_download MODS "Mod $1" -app 440900 -pubfile "$1" -dir "$target" -validate || return 1
    # DepotDownloader exits 0 for a Workshop ID it has nothing to download.
    has_pak "$target" || { Log ERROR "Mod $1: Steam has no PAK file for this Workshop ID"; return 1; }
    # On disk before it counts as complete: a power cut must not leave empty files behind the mark.
    sync -f "$target"
    rm -f "$target/.failed"
    if [ -n "$2" ] || [ ! -s "$target/.updated" ]; then
        echo "${2:-unknown}" > "$target/.updated" || return 1
    fi
    [ "$target" != "$dir" ] || return 0
    if mv -T "$dir" "$old" && mv -T "$target" "$dir"; then
        rm -rf "$old"
        return 0
    fi
    Log ERROR "Mod $1: cannot replace the installed copy"
    [ -d "$dir" ] || mv -T "$old" "$dir"
    return 1
}

if [ -n "${MODS}" ]; then
    mkdir -p "$MODS_DIR"
    mapfile -t MOD_IDS < <(mod_ids warn)
    Log MODS "Checking ${#MOD_IDS[@]} mod(s)"

    # A start that was killed while it replaced a mod left the old copy under this name.
    for OLD in "$MODS_DIR"/.previous-*; do
        [ -d "$OLD" ] || continue
        MOD_DIR="$MODS_DIR/${OLD##*/.previous-}"
        if [ -d "$MOD_DIR" ]; then rm -rf "$OLD"; else mv -T "$OLD" "$MOD_DIR"; fi
    done

    # Steam's update time for every mod, from one request.
    declare -A MOD_LATEST
    if [ "${#MOD_IDS[@]}" -gt 0 ]; then
        while read -r MOD_ID MOD_TIME; do
            MOD_LATEST[$MOD_ID]="$MOD_TIME"
        done < <(get_mod_times "${MOD_IDS[@]}")
        [ "${#MOD_LATEST[@]}" -gt 0 ] || Log WARN "Could not read the Workshop update times; mods will be validated"
    fi

    MODLIST=()
    MISSING=()
    UNCHANGED=0 UPDATED=0 KEPT=0 STEAM_DOWN=false
    for MOD_ID in "${MOD_IDS[@]}"; do
        MOD_DIR="$MODS_DIR/$MOD_ID"
        LATEST="${MOD_LATEST[$MOD_ID]:-}"
        if [ -n "$LATEST" ] && [ "$LATEST" = "$(cat "$MOD_DIR/.updated" 2>/dev/null)" ] && has_pak "$MOD_DIR"; then
            UNCHANGED=$((UNCHANGED + 1))
        elif [ "$STEAM_DOWN" = true ] && [ -s "$MOD_DIR/.updated" ] && has_pak "$MOD_DIR"; then
            KEPT=$((KEPT + 1))
        elif Log MODS "Downloading mod $MOD_ID" && download_mod "$MOD_ID" "$LATEST"; then
            UPDATED=$((UPDATED + 1))
        else
            rm -rf "$MOD_COPY"
            # No update times and a failed download: Steam is out of reach, and each further try takes a minute.
            [ "${#MOD_LATEST[@]}" -gt 0 ] || STEAM_DOWN=true
            # A copy that was fully installed before is still used; a partial first download is not.
            if [ -s "$MOD_DIR/.updated" ] && has_pak "$MOD_DIR"; then
                # The watchdog does not restart again for this same update.
                echo "$LATEST" > "$MOD_DIR/.failed"
                Log WARN "Mod $MOD_ID: using the copy already installed"
                KEPT=$((KEPT + 1))
            else
                MISSING+=("$MOD_ID")
                continue
            fi
        fi
        while IFS= read -r PAK_FILE; do
            MODLIST+=("*${MOD_ID}\\${PAK_FILE}")
        done < <(find "$MOD_DIR" -name "*.pak" -printf '%f\n' | sort)
    done
    SUMMARY="$((${#MOD_IDS[@]} - ${#MISSING[@]}))/${#MOD_IDS[@]} mod(s) ready: $UNCHANGED unchanged, $UPDATED downloaded, $KEPT kept at the installed version"
    if [ "${#MISSING[@]}" -eq 0 ]; then
        Log OK "$SUMMARY"
    elif world_exists; then
        Log ERROR "$SUMMARY. Missing: ${MISSING[*]}"
        Log ERROR "Not starting: without a mod, this world could lose what that mod added to it"
        Log INFO "To play without a missing mod, remove its ID from MODS."
        retry_later
    else
        Log WARN "$SUMMARY. Left out of modlist.txt: ${MISSING[*]}"
    fi
    # A list cut short by a full disk would load the world without its mods.
    if ! { [ "${#MODLIST[@]}" -eq 0 ] || printf '%s\n' "${MODLIST[@]}"; } > "$MODS_DIR/.modlist.new" \
        || ! mv -f "$MODS_DIR/.modlist.new" "$MODS_DIR/modlist.txt"; then
        Log ERROR "Cannot write modlist.txt; not starting without the mods"
        retry_later
    fi
else
    # MODS is the list the server loads, so an empty MODS means no mods. A list
    # left by an earlier run would keep those mods loaded, so it is removed.
    if [ -e "$MODS_DIR/modlist.txt" ]; then
        rm -f "$MODS_DIR/modlist.txt"
        Log MODS "MODS is empty; removed the mod list left by an earlier run"
    fi
fi

if [ ! -f "$EXEC" ]; then
    if [ "${UPDATE_ON_START:-true}" = "true" ]; then
        Log ERROR "Server files are incomplete: $EXEC is missing after the update."
        Log INFO "If server-files was installed by the other image variant, use that variant instead, or an empty folder."
        retry_later
    else
        Log ERROR "Nothing to start: UPDATE_ON_START=false skips the download and no server is installed."
        Log INFO "Set UPDATE_ON_START=true for the first start. Docker restarts this container until it can start."
    fi
    exit 1
fi

Log START "Server starting on port ${PORT}, query port ${QUERY_PORT}, map ${MAP}"

ARGS=(
    "${MAP}"
    "-port=${PORT}"
    "-queryport=${QUERY_PORT}"
    "-MaxPlayers=${MAX_PLAYERS}"
    "-ServerName=${SERVER_NAME}"
    -server
    -log
)

if [ -n "${SERVER_PASSWORD}" ]; then
    ARGS+=("-ServerPassword=${SERVER_PASSWORD}")
    Log WARN "SERVER_PASSWORD is on the command line, which the game writes to its log"
fi

rm -f "$FAILED_STARTS"
/usr/local/lib/conan-server/watchdog.sh &

if [ "${WINE}" = "true" ]; then
    export WINEPREFIX=/home/steam/.wine WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" DISPLAY=:99
    # A restarted container still has the lock of the Xvfb that was killed with it.
    rm -f /tmp/.X99-lock
    Xvfb :99 &
    exec wine "$EXEC" "${ARGS[@]}"
fi

chmod +x "$EXEC"
exec "$EXEC" "${ARGS[@]}"
