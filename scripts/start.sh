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
SERVER_PASSWORD="${SERVER_PASSWORD:-}"
RCON_PASSWORD="${RCON_PASSWORD:-}"

ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
MODS="${MODS:-}"
MAP="${MAP:-/Game/Maps/ConanSandbox/ConanSandbox}"

if [ "${WINE}" = "true" ]; then
    EXEC="$SERVER_FILES/ConanSandbox/Binaries/Win64/ConanSandboxServer-Win64-Shipping.exe"
else
    EXEC="$SERVER_FILES/ConanSandboxServer.sh"
fi

# Marks an update that has not finished. DepotDownloader writes files in place, so any file newer
# than the mark may be incomplete. Saves and settings are not its files.
UPDATE_MARK="$SERVER_FILES/.update-unfinished"
update_touched_files() {
    [ -n "$(find "$SERVER_FILES" -type f -newer "$UPDATE_MARK" -not -path "$SERVER_FILES/.DepotDownloader/*" \
        -not -path "$SERVER_FILES/ConanSandbox/Saved/*" -print -quit)" ]
}

if [ "${UPDATE_ON_START:-true}" = "true" ]; then
    # A mark left by an earlier unfinished update stays, with its time.
    [ -e "$UPDATE_MARK" ] || touch "$UPDATE_MARK"
    if install; then
        rm -f "$UPDATE_MARK"
        Log OK "Server files are up to date"
    elif update_touched_files; then
        Log ERROR "Server download failed part-way, so the server files are incomplete; not starting them"
        Log INFO "Docker restarts this container, and the download continues where it stopped."
        exit 1
    elif [ -f "$EXEC" ]; then
        rm -f "$UPDATE_MARK"
        Log WARN "Server update failed; starting the files already installed"
    else
        Log ERROR "Server download failed and no server is installed"
        exit 1
    fi
else
    Log WARN "UPDATE_ON_START is set to false, skipping server update"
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

if [ -n "${MODS}" ]; then
    MODS_DIR="$SERVER_FILES/ConanSandbox/Mods"
    mkdir -p "$MODS_DIR"
    mapfile -t MOD_IDS < <(mod_ids warn)
    Log MODS "Checking ${#MOD_IDS[@]} mod(s)"

    # Steam's update time for every mod, from one request.
    declare -A MOD_LATEST
    if [ "${#MOD_IDS[@]}" -gt 0 ]; then
        while read -r MOD_ID MOD_TIME; do
            MOD_LATEST[$MOD_ID]="$MOD_TIME"
        done < <(get_mod_times "${MOD_IDS[@]}")
        [ "${#MOD_LATEST[@]}" -gt 0 ] || Log WARN "Could not read the Workshop update times; mods will be validated"
    fi

    # DepotDownloader patches files in place, so an installed mod is updated in a copy that replaces it
    # only when the download succeeds.
    MOD_COPY="$MODS_DIR/.updating"
    rm -rf "$MOD_COPY"

    MODLIST=()
    for MOD_ID in "${MOD_IDS[@]}"; do
        MOD_DIR="$MODS_DIR/$MOD_ID"
        LATEST="${MOD_LATEST[$MOD_ID]:-}"
        USABLE=false
        if [ -n "$LATEST" ] && [ "$LATEST" = "$(cat "$MOD_DIR/.updated" 2>/dev/null)" ]; then
            Log MODS "Mod $MOD_ID is up to date"
            USABLE=true
        else
            Log MODS "Downloading mod $MOD_ID"
            # A first download has nothing to protect: it stays in place, so a retry continues it.
            TARGET="$MOD_DIR"
            if [ -s "$MOD_DIR/.updated" ]; then
                TARGET="$MOD_COPY"
                cp -a "$MOD_DIR" "$TARGET"
            fi
            # DepotDownloader exits 0 for a Workshop ID it has nothing to download, so a PAK must exist too.
            if OUT=$(/depotdownloader/DepotDownloader -app 440900 -pubfile "$MOD_ID" -dir "$TARGET" -validate 2>&1) \
                && [ -n "$(find "$TARGET" -name "*.pak" -print -quit)" ]; then
                if [ "$TARGET" != "$MOD_DIR" ]; then
                    rm -rf "$MOD_DIR"
                    mv "$TARGET" "$MOD_DIR"
                fi
                rm -f "$MOD_DIR/.failed"
                [ -z "$LATEST" ] || echo "$LATEST" > "$MOD_DIR/.updated"
                Log OK "Mod $MOD_ID installed"
                USABLE=true
            else
                Log ERROR "Mod $MOD_ID download failed: $(grep -aiE 'error|unable|fail' <<< "$OUT" | tail -n 1)"
                # A copy that was fully installed before is still used; a partial first download is not.
                rm -rf "$MOD_COPY"
                if [ -s "$MOD_DIR/.updated" ]; then
                    # The watchdog does not restart again for this same update.
                    echo "$LATEST" > "$MOD_DIR/.failed"
                    Log WARN "Mod $MOD_ID: using the copy already installed"
                    USABLE=true
                else
                    Log WARN "Mod $MOD_ID is left out of modlist.txt"
                fi
            fi
        fi
        if [ "$USABLE" = true ]; then
            while IFS= read -r PAK_FILE; do
                MODLIST+=("*${MOD_ID}\\${PAK_FILE}")
            done < <(find "$MOD_DIR" -name "*.pak" -printf '%f\n' | sort)
        fi
    done
    { [ "${#MODLIST[@]}" -eq 0 ] || printf '%s\n' "${MODLIST[@]}"; } > "$MODS_DIR/modlist.txt"
else
    # MODS is the list the server loads, so an empty MODS means no mods. A list
    # left by an earlier run would keep those mods loaded, so it is removed.
    MODS_DIR="$SERVER_FILES/ConanSandbox/Mods"
    if [ -e "$MODS_DIR/modlist.txt" ]; then
        rm -f "$MODS_DIR/modlist.txt"
        Log MODS "MODS is empty; removed the mod list left by an earlier run"
    fi
fi

if [ ! -f "$EXEC" ]; then
    if [ "${UPDATE_ON_START:-true}" = "true" ]; then
        Log ERROR "Server files are incomplete: $EXEC is missing after the update."
        Log INFO "If server-files was installed by the other image variant, use that variant instead, or an empty folder."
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
    Log WARN "SERVER_PASSWORD is on the command line, and the game prints its command line in this log"
fi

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
