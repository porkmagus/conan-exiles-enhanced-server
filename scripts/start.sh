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

for NAME in PORT QUERY_PORT RCON_PORT MAX_PLAYERS; do
    if ! [[ "${!NAME}" =~ ^[1-9][0-9]{0,4}$ && "${!NAME}" -le 65535 ]]; then
        Log ERROR "$NAME='${!NAME}' is not a whole number from 1 to 65535"
        exit 1
    fi
done
# The game also uses UDP port PORT+1. RCON is TCP, so it may share a number with them.
if [ "$PORT" -eq 65535 ]; then
    Log ERROR "PORT=65535 leaves no room for PORT+1, which the game also uses"
    exit 1
elif [ "$QUERY_PORT" -eq "$PORT" ] || [ "$QUERY_PORT" -eq $((PORT + 1)) ]; then
    Log ERROR "QUERY_PORT=$QUERY_PORT is taken: the game uses UDP ports PORT and PORT+1 ($PORT and $((PORT + 1)))"
    exit 1
fi

SAVED="$SERVER_FILES/ConanSandbox/Saved"
world_exists() {
    compgen -G "$SAVED/*.db" > /dev/null
}

# A world that cannot be written would lose everything played since the start. (Settings files may be
# read-only on purpose, so that the game keeps its hands off them.)
UNWRITABLE=$(find "$SAVED" -maxdepth 1 \( -path "$SAVED" -o -name '*.db*' \) ! -writable -print -quit 2>/dev/null)
if [ -n "$UNWRITABLE" ]; then
    Log ERROR "Cannot write to ${UNWRITABLE#"$SERVER_FILES/"}, so the server could not save the world; not starting"
    Log INFO "server-files has to belong to PUID and PGID (${PUID}:${PGID}), or be writable by them."
    exit 1
fi

# The world is backed up before it first runs with other game files or mods, and it does not run with them
# until that worked. The mark is made before they change and stays until a backup succeeded, so a start that
# fails in between still makes the backup. Game files and mods are not in it: Steam has only their latest.
BACKUP_DUE="$SAVED/.backup-due"
BACKUPS="$SERVER_FILES/backups"
# The operator's way to start once without the backup, after keeping a copy of the world themselves.
SKIP_BACKUP="$SAVED/.start-without-backup"
need_backup() {
    world_exists || return 0
    touch "$BACKUP_DUE" && return
    Log ERROR "Cannot write ConanSandbox/Saved/.backup-due, so the world could not be backed up; not starting"
    Log INFO "To go on: make sure the disk is not full and server-files belongs to PUID:PGID (${PUID}:${PGID}), then restart the container."
    exit 1
}
# Says how to go on when the backup cannot be made. $1 is the first way.
backup_ways() {
    Log INFO "The world stays stopped and earlier backups are kept. To go on, do one of these, then restart the container:"
    Log INFO "1. $1"
    Log INFO "2. Copy server-files/ConanSandbox/Saved somewhere safe yourself, then create an empty file server-files/ConanSandbox/Saved/${SKIP_BACKUP##*/} to start once without this backup."
}
backup_world() {
    local skip=
    # It counts for this start only, also if no backup is due, so that it cannot skip a later one.
    if [ -e "$SKIP_BACKUP" ] && rm -f "$SKIP_BACKUP"; then skip=1; fi
    if [ ! -e "$BACKUP_DUE" ] || ! world_exists; then return; fi
    if [ -n "$skip" ] && rm -f "$BACKUP_DUE"; then
        Log WARN "Starting without a backup this once, as ConanSandbox/Saved/${SKIP_BACKUP##*/} asked"
        return
    fi
    local begin=$SECONDS name size free new problem
    local -a files dbs
    name="world-$(date -u +%Y%m%d-%H%M%S).tar.gz"
    new="$BACKUPS/.new"
    Log BACKUP "The game or its mods changed; backing up the world first"
    # Nothing has the database open here, so its files can be copied, with the write-ahead log that holds its
    # latest changes (the game leaves it behind also when it stops cleanly). The game's own copies are left out.
    mapfile -t dbs < <(find "$SAVED" -maxdepth 1 -name '*.db' -not -name '*_backup_*')
    mapfile -t files < <(printf '%s\n' "${dbs[@]}"
        find "$SAVED" -maxdepth 1 -name '*.db-wal' -not -name '*_backup_*'
        find "$SAVED/Config" "$MODS_DIR/modlist.txt" -type f 2>/dev/null)
    # A damaged world must not push out the good backups, nor run with other content before someone looks at it.
    if ! problem=$(python3 -c '
import pathlib, sqlite3, sys
for path in sys.argv[1:]:
    try:
        uri = pathlib.Path(path).as_uri() + "?mode=ro"
        result = sqlite3.connect(uri, uri=True).execute("pragma quick_check(1)").fetchone()[0]
    except sqlite3.Error as error:
        result = str(error)
    if result != "ok": sys.exit(f"{pathlib.Path(path).name}: {result}")
' "${dbs[@]}" 2>&1); then
        Log ERROR "The world database failed SQLite's check, so it is not started with the changed game or mods: $problem"
        backup_ways "Restore the newest backup from server-files/backups, as docs/operations.md (Data and backups) shows."
        return 1
    fi
    if ! { mkdir -p "$BACKUPS" && rm -f "$new"; }; then
        Log ERROR "Cannot write to server-files/backups, so the world could not be backed up; not starting"
        backup_ways "Make sure server-files belongs to PUID:PGID (${PUID}:${PGID})."
        return 1
    fi
    size=$(find "${files[@]}" -printf '%s\n' | awk '{ n += $1 } END { printf "%.0f", n }')
    free=$(df --output=avail -B1 "$BACKUPS" | tail -n 1)
    if [ "$free" -lt $((size * 2)) ]; then
        Log ERROR "Backing up the world ($((size / 1000000)) MB) needs twice its size free, but $((free / 1000000)) MB are; not starting"
        backup_ways "Free at least $(((size * 2 - free) / 1000000 + 1)) MB on the disk of server-files, for example by moving old backups out of server-files/backups."
        return 1
    fi
    # The paths in it start at server-files, as in the backup command in docs/operations.md. The settings
    # hold passwords, so only the owner can read it. On disk, also its name, before the mark goes.
    if (umask 077; tar -C "${SERVER_FILES%/*}" -I 'gzip -1' -cf "$new" "${files[@]#"${SERVER_FILES%/*}/"}") \
        && sync -f "$new" && mv "$new" "$BACKUPS/$name" && sync -f "$BACKUPS/$name"; then
        rm -f "$BACKUP_DUE"
        find "$BACKUPS" -maxdepth 1 -name 'world-*.tar.gz' | sort -r | tail -n +4 | while IFS= read -r OLD; do rm -f "$OLD"; done
        Log OK "World backed up · server-files/backups/$name · $((size / 1000000)) MB · $((SECONDS - begin)) s"
    else
        rm -f "$new"
        Log ERROR "The world could not be backed up; not starting with the changed game or mods"
        backup_ways "Make sure the disk is not full and server-files belongs to PUID:PGID (${PUID}:${PGID})."
        return 1
    fi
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
    RESUMED=false
    if [ -e "$UPDATE_MARK" ]; then
        RESUMED=true
    elif ! touch "$UPDATE_MARK"; then
        Log ERROR "Cannot write to server-files, so the server cannot be updated safely"
        exit 1
    fi
    if install; then
        BYTES=$(awk '/^Total downloaded/ { n = $3 } END { printf "%.0f", n }' "$DOWNLOAD_LOG")
        if [ "$BYTES" -gt 0 ] || [ "$RESUMED" = true ]; then need_backup; fi
        rm -rf "$UPDATE_MARK" "$STAGING"
        if [ "$BYTES" -gt 0 ]; then DOWNLOADED="$((BYTES / 1000000)) MB downloaded"; else DOWNLOADED="nothing to download"; fi
        Log OK "Server files up to date · $DOWNLOADED · $SECONDS s"
    elif update_touched_files; then
        Log ERROR "Server download failed part-way, so the server files are incomplete; not starting them"
        Log INFO "The next try continues the download where it stopped."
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
# A setting that cannot be written would leave the old password working.
if ! { set_ini_value "$CONFIG_DIR/Game.ini" "RconPlugin" "RconEnabled" "1" \
    && set_ini_value "$CONFIG_DIR/Game.ini" "RconPlugin" "RconPassword" "${RCON_PASSWORD}" \
    && set_ini_value "$CONFIG_DIR/Game.ini" "RconPlugin" "RconPort" "${RCON_PORT}" \
    && { [ -z "${ADMIN_PASSWORD}" ] \
        || set_ini_value "$CONFIG_DIR/ServerSettings.ini" "ServerSettings" "AdminPassword" "${ADMIN_PASSWORD}"; }; }; then
    Log ERROR "Not starting: the server would keep its old RCON or admin settings"
    exit 1
fi

has_pak() {
    [ -n "$(find "$1" -name "*.pak" -size +0 -print -quit 2>/dev/null)" ]
}

# The PAK files in mod folder $1 with their sizes, as recorded in its .paks when it was downloaded.
paks() {
    find "$1" -name '*.pak' -not -path '*/.DepotDownloader/*' -printf '%P %s\n' | sort
}
# True if mod folder $1 holds a finished download whose PAK files are all there, at their size. Checking
# sizes costs no reading; damage that keeps the size is for -validate at the next download to find.
# A folder from before .paks existed is recorded as it is, and checked from then on.
mod_complete() {
    local now
    [ -s "$1/.updated" ] && has_pak "$1" && now=$(paks "$1") || return 1
    if [ -e "$1/.paks" ]; then
        [ "$now" = "$(cat "$1/.paks")" ]
    else
        echo "$now" 2>/dev/null > "$1/.paks" || true
    fi
}

# Why the mod in MOD_DIR is downloaded, for the log; LATEST is its Workshop update time.
download_reason() {
    local installed
    installed=$(cat "$MOD_DIR/.updated" 2>/dev/null)
    if [ -z "$installed" ]; then echo "new"
    elif [ -z "$LATEST" ]; then echo "Steam gave no update time, so its files are checked"
    elif [ "$LATEST" != "$installed" ]; then echo "updated on Steam"
    else echo "files missing or changed"
    fi
}

# Fetches mod $1, whose Workshop update time is $2 (empty if unknown), into the folder $3. A first download
# goes into the mod's own folder: it has nothing to protect, so a retry continues it. An installed mod is
# updated in a copy (DepotDownloader patches files in place), which install_mod puts in place when
# complete. $4 is a Steam login ID of this download's own, which DepotDownloader needs when several run at
# once. It writes nothing outside $3 and its own download log, so several can run at once. A mod with an
# .updated file is complete.
fetch_mod() {
    local dir="$MODS_DIR/$1" target=$3
    if [ "$target" != "$dir" ]; then
        rm -rf "$target"
        cp -a "$dir" "$target" || { Log ERROR "Mod $1: cannot make a copy to update"; return 1; }
    fi
    DOWNLOAD_LOG="/tmp/depotdownloader-$1.log" depot_download MODS "Mod $1" -app 440900 -pubfile "$1" -dir "$target" \
        -validate -loginid "$4" || return 1
    # DepotDownloader exits 0 for a Workshop ID it has nothing to download.
    has_pak "$target" || { Log ERROR "Mod $1: Steam has no PAK file for this Workshop ID"; return 1; }
    # On disk before it counts as complete: a power cut must not leave empty files behind the mark.
    sync -f "$target" && paks "$target" > "$target/.paks" || return 1
    rm -f "$target/.failed"
    if [ -n "$2" ] || [ ! -s "$target/.updated" ]; then
        echo "${2:-unknown}" > "$target/.updated" || return 1
    fi
}

# Puts the updated copy of mod $1 in place of the installed one. A first download is in place already.
install_mod() {
    local dir="$MODS_DIR/$1" old="$MODS_DIR/.previous-$1" copy="$MODS_DIR/.updating-$1"
    [ -n "${STAGED[$1]:-}" ] || return 0
    need_backup
    if mv -T "$dir" "$old" && mv -T "$copy" "$dir"; then
        rm -rf "$old"
        return 0
    fi
    Log ERROR "Mod $1: cannot replace the installed copy"
    [ -d "$dir" ] || mv -T "$old" "$dir"
    return 1
}

# For the mod in MOD_DIR, whose Workshop update time is LATEST:
# True if the installed copy is that version and complete.
mod_unchanged() {
    [ -n "$LATEST" ] && [ "$LATEST" = "$(cat "$MOD_DIR/.updated" 2>/dev/null)" ] && mod_complete "$MOD_DIR"
}
# Says that it is downloaded and why, and sets TARGET to the folder it is fetched into: a copy for an
# installed mod (noted in STAGED), its own folder for a first download.
fetch_target() {
    Log MODS "Downloading mod $MOD_ID ($(download_reason))"
    TARGET=$MOD_DIR
    unset "STAGED[$MOD_ID]"
    if [ -s "$MOD_DIR/.updated" ]; then
        STAGED[$MOD_ID]=1
        TARGET="$MODS_DIR/.updating-$MOD_ID"
    fi
}

if [ -n "${MODS}" ]; then
    mkdir -p "$MODS_DIR"
    mapfile -t MOD_IDS < <(mod_ids warn)
    MODS_BEGIN=$SECONDS
    Log MODS "Checking $(plural "${#MOD_IDS[@]}" mod)"

    # Copies left by a start that was killed while it updated mods (.updating was the name before).
    rm -rf "$MODS_DIR/.updating" "$MODS_DIR"/.updating-*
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
    declare -A STAGED FETCHED
    rm -f /tmp/fetched-*
    # With Steam's update times, the mods that changed are fetched first, four at a time: most of a small
    # mod's download is DepotDownloader starting and logging in, not data (12 small mods took 54 s one at a
    # time and 13 s four at a time). Without them Steam may be out of reach, so each mod is tried in turn
    # below, and the first failure ends the tries. Either way the mods are put in place in MODS order.
    if [ "${#MOD_LATEST[@]}" -gt 0 ]; then
        for MOD_ID in "${MOD_IDS[@]}"; do
            MOD_DIR="$MODS_DIR/$MOD_ID"
            LATEST="${MOD_LATEST[$MOD_ID]}"
            mod_unchanged && continue
            FETCHED[$MOD_ID]=1
            fetch_target
            { fetch_mod "$MOD_ID" "$LATEST" "$TARGET" "${#FETCHED[@]}"; echo "$?" > "/tmp/fetched-$MOD_ID"; } &
            while [ "$(jobs -pr | wc -l)" -ge 4 ]; do wait -n; done
        done
        wait
    fi
    for MOD_ID in "${MOD_IDS[@]}"; do
        MOD_DIR="$MODS_DIR/$MOD_ID"
        LATEST="${MOD_LATEST[$MOD_ID]:-}"
        if [ -z "${FETCHED[$MOD_ID]:-}" ] && mod_unchanged; then
            UNCHANGED=$((UNCHANGED + 1))
        elif [ "$STEAM_DOWN" = true ] && mod_complete "$MOD_DIR"; then
            KEPT=$((KEPT + 1))
        elif if [ -n "${FETCHED[$MOD_ID]:-}" ]; then [ "$(cat "/tmp/fetched-$MOD_ID" 2>/dev/null)" = 0 ]
             else fetch_target; fetch_mod "$MOD_ID" "$LATEST" "$TARGET" 1; fi \
             && install_mod "$MOD_ID"; then
            UPDATED=$((UPDATED + 1))
        else
            rm -rf "$MODS_DIR/.updating-$MOD_ID"
            # No update times and a failed download: Steam is out of reach, and each further try takes a minute.
            [ "${#MOD_LATEST[@]}" -gt 0 ] || STEAM_DOWN=true
            # A copy that was fully installed before is still used; a partial first download is not.
            if mod_complete "$MOD_DIR"; then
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
    SUMMARY="$((${#MOD_IDS[@]} - ${#MISSING[@]})) of $(plural "${#MOD_IDS[@]}" mod) ready"
    [ "$UNCHANGED" = 0 ] || SUMMARY+=" · $UNCHANGED unchanged"
    [ "$UPDATED" = 0 ] || SUMMARY+=" · $UPDATED downloaded"
    [ "$KEPT" = 0 ] || SUMMARY+=" · $KEPT kept at the installed version"
    SUMMARY+=" · $((SECONDS - MODS_BEGIN)) s"
    if [ "${#MISSING[@]}" -eq 0 ]; then
        Log OK "$SUMMARY"
    elif world_exists; then
        Log ERROR "$SUMMARY · missing: ${MISSING[*]}"
        Log ERROR "Not starting: without a mod, this world could lose what that mod added to it"
        Log INFO "To play without a missing mod, remove its ID from MODS."
        exit 1
    else
        Log WARN "$SUMMARY · left out of modlist.txt: ${MISSING[*]}"
    fi
    # A list cut short by a full disk would load the world without its mods.
    if ! { [ "${#MODLIST[@]}" -eq 0 ] || printf '%s\n' "${MODLIST[@]}"; } > "$MODS_DIR/.modlist.new"; then
        Log ERROR "Cannot write the mod list; not starting without the mods"
        exit 1
    fi
    cmp -s "$MODS_DIR/.modlist.new" "$MODS_DIR/modlist.txt" || need_backup
    backup_world || exit 1
    if ! mv -f "$MODS_DIR/.modlist.new" "$MODS_DIR/modlist.txt"; then
        Log ERROR "Cannot write modlist.txt; not starting without the mods"
        exit 1
    fi
else
    # MODS is the list the server loads, so an empty MODS means no mods. A list
    # left by an earlier run would keep those mods loaded, so it is removed.
    [ ! -s "$MODS_DIR/modlist.txt" ] || need_backup
    backup_world || exit 1
    if [ -e "$MODS_DIR/modlist.txt" ]; then
        if ! rm -f "$MODS_DIR/modlist.txt"; then
            Log ERROR "Cannot remove the mod list left by an earlier run; not starting with those mods"
            exit 1
        fi
        Log MODS "MODS is empty; removed the mod list left by an earlier run"
    fi
fi

if [ ! -f "$EXEC" ]; then
    if [ "${UPDATE_ON_START:-true}" = "true" ]; then
        Log ERROR "Server files are incomplete: $EXEC is missing after the update."
        Log INFO "If server-files was installed by the other image variant, use that variant instead, or an empty folder."
        exit 1
    else
        Log ERROR "Nothing to start: UPDATE_ON_START=false skips the download and no server is installed."
        Log INFO "Set UPDATE_ON_START=true for the first start. Docker restarts this container until it can start."
    fi
    exit 1
fi

Log START "Launching · game ports ${PORT}-$((PORT + 1)), query ${QUERY_PORT}, RCON ${RCON_PORT} · map ${MAP##*/} · $(plural "$MAX_PLAYERS" player)"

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

touch "$LAUNCHED"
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
