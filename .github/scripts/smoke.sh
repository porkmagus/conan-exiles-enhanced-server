#!/bin/bash
# Image smoke test: smoke.sh IMAGE native|wine
# Checks the runtime environment and the entrypoint wiring without downloading the game.
set -euo pipefail

IMAGE=$1
VARIANT=$2
WINE_VERSION=11.0.0.0~resolute-1

run() { docker run --rm --entrypoint bash "$IMAGE" -c "$1"; }
# A start that fails waits before it ends (1 minute the first time); this stand-in sleep skips that wait.
nowait=$(mktemp -d); trap 'rm -rf "$nowait"' EXIT
printf '#!/bin/bash\ncase $1 in *m) ;; *) exec /bin/sleep "$@" ;; esac\n' > "$nowait/sleep"; chmod 755 "$nowait" "$nowait/sleep"
nowait=(-v "$nowait/sleep:/usr/local/bin/sleep:ro")

echo "== Base system"
run 'set -e; . /etc/os-release; test "$VERSION_ID" = "26.04"; test "$(dpkg --print-architecture)" = amd64
     test -z "$(dpkg --print-foreign-architectures)"
     test "$(id -u steam):$(id -g steam)" = 1000:1000
     /depotdownloader/DepotDownloader | head -1 | grep -q "DepotDownloader v3.4.0"
     rcon --version | grep -q 0.10.3; pgrep --version; test -x /usr/local/lib/conan-server/healthcheck.sh
     crudini --version
     test "$(locale charmap) $(su steam -c "locale charmap")" = "UTF-8 UTF-8"  # root scripts, server
     # Absences are written as if/fi: a negated command never trips errexit, so
     # "! command -v dotnet" would stay green even with dotnet installed.
     if command -v dotnet; then echo "dotnet is in the image" >&2; exit 1; fi
     if getent passwd ubuntu; then echo "the ubuntu user still exists" >&2; exit 1; fi'

if [ "$VARIANT" = "wine" ]; then
    echo "== WineHQ stable, WoW64, 64- and 32-bit"
    run "set -e
         test \"\$(dpkg-query -W -f='\${Version}' winehq-stable)\" = '$WINE_VERSION'
         test \"\$(readlink -f /usr/bin/wine)\" = /opt/wine-stable/bin/wine
         command -v Xvfb; wine --version
         if dpkg -l wine wine64 wine32 libwine 2>/dev/null | grep -q '^ii'; then echo 'distro wine packages are installed' >&2; exit 1; fi"
    docker run --rm --entrypoint su "$IMAGE" steam -c '
        set -e; export WINEPREFIX=/home/steam/smoke-prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
        wineboot -i >/dev/null 2>&1
        wine cmd.exe /c echo wine64-ok | tr -d "\r" | grep -qx wine64-ok
        wine "$WINEPREFIX/drive_c/windows/syswow64/cmd.exe" /c echo wine32-ok | tr -d "\r" | grep -qx wine32-ok
        wineserver -k; echo "64-bit and 32-bit (WoW64) cmd.exe ran"'
else
    echo "== Native image carries no Wine"
    run 'set -e
         if command -v wine; then echo "wine is in the native image" >&2; exit 1; fi
         if dpkg -l | grep -qi wine; then echo "wine packages are in the native image" >&2; exit 1; fi'
fi

echo "== The steam user cannot change the scripts root runs, also after a start"
docker run --rm "${nowait[@]}" --entrypoint bash "$IMAGE" -c 'set -e; dir=$PWD; test -x "$dir/init.sh"
     PUID=1000 PGID=1000 UPDATE_ON_START=false "$dir/init.sh" > /dev/null 2>&1 || true
     for path in "$dir"/*.sh; do
       while [ "$path" != / ]; do
         if su steam -c "test -w $path"; then echo "steam can write to $path" >&2; exit 1; fi
         path=$(dirname "$path")
       done
     done'

echo "== Startup banner: the approved asset is in the image, once, byte for byte"
asset="$(dirname "$0")/../../scripts/branding"
test "$(docker run --rm --entrypoint sha256sum "$IMAGE" /branding | cut -d' ' -f1)" = "$(sha256sum "$asset" | cut -d' ' -f1)"
test "$(docker run --rm --entrypoint find "$IMAGE" / -xdev -name branding -not -path '/proc/*' | wc -l)" = 1
banner=$(docker run --rm "${nowait[@]}" -e PUID=1000 -e PGID=1000 -e UPDATE_ON_START=false "$IMAGE" 2>&1 | head -n 30 || true)
printf '%s\n' "$banner" | head -n "$(wc -l < "$asset")" | cmp - "$asset"
test "$(printf '%s\n' "$banner" | grep -c 'HAMCULT DEDICATED SERVERS')" = 1
grep -q "Conan Exiles Enhanced Dedicated Server" <<< "$banner"
if [ "$VARIANT" = "wine" ]; then grep -q " · wine-" <<< "$banner"; else grep -q " · native Linux" <<< "$banner"; fi
if grep -q "$(printf '\033')" <<< "$banner"; then echo "escape bytes in a non-TTY banner" >&2; exit 1; fi
grep -qE " · (image [0-9a-f]{7}|local build)$" <<< "$banner"

echo "== Colour on a terminal: hot pink in the form the terminal has, none without one"
# docker run -t gives a real TTY. Each line: the environment, then the escape that must (or must not) appear.
esc=$(printf '\033')
while IFS='|' read -r envs want; do
  # shellcheck disable=SC2086  # envs holds several -e options
  out=$(docker run --rm -t $envs --entrypoint bash "$IMAGE" -c '. /usr/local/lib/conan-server/functions.sh; Banner; Log MODS x; Log OK y' 2>&1)
  case $want in
    none) if grep -q "$esc" <<< "$out"; then echo "colour with $envs" >&2; exit 1; fi ;;
    *) grep -qF "${esc}[${want}m" <<< "$out" || { echo "no ${want} with $envs" >&2; exit 1; }
       grep -qF "${esc}[1;32m[ OK ]" <<< "$out" || { echo "no green OK with $envs" >&2; exit 1; } ;;
  esac
done <<'TERMS'
-e TERM=xterm-256color -e COLORTERM=truecolor|38;2;227;76;134
-e TERM=xterm-256color|38;5;168
-e TERM=xterm|35
-e TERM=xterm-256color -e COLORTERM=truecolor -e NO_COLOR=1|none
-e TERM=dumb|none
TERMS

echo "== A2S healthcheck: healthy only when a complete Steam server info reply arrives"
# The stand-in answers the first query with each reply given, in turn, and a challenge has to be repeated.
# "info" is the reply of the real game under Wine (2026-12-14, build of that day, server name changed by nobody).
# This proves the reply is one, not that a player can join or that the server browser lists it.
run 'set -e
     export QUERY_PORT=27099
     check=/usr/local/lib/conan-server/healthcheck.sh
     if $check > /tmp/before; then echo "healthy before the game was started" >&2; exit 1; fi
     grep -q "has not been started" /tmp/before
     touch /tmp/launched
     if $check 2>/dev/null; then echo "healthy with nothing listening" >&2; exit 1; fi
     cat > /tmp/a2s.py <<"PY"
import socket, sys
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("127.0.0.1", 27099))
print("up", flush=True)
query = b"\xff\xff\xff\xffTSource Engine Query\0"
def expect(data):
    got, peer = sock.recvfrom(1024)
    if got != data: sys.exit(f"unexpected query {got}")
    return peer
info = bytes.fromhex("ffffffff49026365652d723320646973706f7361626c65207465737400436f6e616e53616e64626f780000"
                     "436f6e616e204578696c6573000000002800647700000081611e44ba060000000000")
challenge = b"\n\x00\xff\x01"
sock.sendto(info, expect(query))
sock.sendto(b"\xff\xff\xff\xffA" + challenge, expect(query))
sock.sendto(info, expect(query + challenge))
# One byte, text, another type, an info reply cut off in its strings and before its version ends, a short challenge.
for reply in b"\xff", b"hello", b"\xff\xff\xff\xffD\x00", info[:44], info[:65], b"\xff\xff\xff\xffA\x01\x02":
    sock.sendto(reply, expect(query))
expect(query)  # no reply
PY
     python3 /tmp/a2s.py > /tmp/a2s.out & stub=$!
     until grep -q up /tmp/a2s.out; do sleep 0.1; done
     $check; $check
     for bad in one-byte text wrong-type cut-in-strings cut-in-version short-challenge no-reply; do
       if $check 2>/dev/null; then echo "healthy after a bad reply: $bad" >&2; exit 1; fi
     done
     wait $stub'

echo "== Mod list parsing and Workshop reply mapping (no network)"
run 'set -e
     . /usr/local/lib/conan-server/functions.sh
     test "$(MODS="1, 2,,abc,1,../x,3" mod_ids quiet | tr "\n" " ")" = "1 2 3 "
     curl() { echo "{\"response\":{\"publishedfiledetails\":[{\"publishedfileid\":\"111\",\"result\":1,\"children\":[{\"publishedfileid\":\"999\",\"sortorder\":1}],\"time_updated\":1700000001},{\"publishedfileid\":\"222\",\"result\":9},{\"publishedfileid\":\"333\",\"result\":1,\"time_updated\":1700000003}]}}"; }
     test "$(get_mod_times 111 222 333 | tr "\n" ";")" = "111 1700000001;333 1700000003;"
     # Fields in another order must not give a mod the time of another one.
     curl() { echo "{\"response\":{\"publishedfiledetails\":[{\"publishedfileid\":\"222\",\"result\":9},{\"time_updated\":5,\"result\":1,\"publishedfileid\":\"333\"}]}}"; }
     test "$(get_mod_times 222 333)" = "333 5"
     for reply in "" "<html>busy</html>" "{\"response\":{}}"; do
       curl() { echo "$reply"; }
       if get_mod_times 111; then echo "a broken Workshop reply was accepted: $reply" >&2; exit 1; fi
     done'

echo "== Entrypoint: PUID/PGID remap, ownership, config kept, missing server is reported"
parent=$(mktemp -d)
dir=$parent/server-files
cfg=LinuxServer
if [ "$VARIANT" = "wine" ]; then cfg=WindowsServer; fi
mkdir -p "$dir/ConanSandbox/Saved/Config/"{Linux,Windows}Server "$dir/ConanSandbox/Mods"
# Config the operator owns has to survive a start, and an empty MODS means no mods.
printf '[OtherSection]\nHarvestAmountMultiplier=3\n[RconPlugin]\nRconPassword=old\n' \
    > "$dir/ConanSandbox/Saved/Config/$cfg/Game.ini"
# The newer copy of a config file wins, whichever folder it is in.
conf="$dir/ConanSandbox/Saved/Config"
echo old > "$conf/LinuxServer/Engine.ini"; echo new > "$conf/WindowsServer/Engine.ini"; touch -d '1 hour ago' "$conf/LinuxServer/Engine.ini"
echo new > "$conf/LinuxServer/Input.ini"; echo old > "$conf/WindowsServer/Input.ini"; touch -d '1 hour ago' "$conf/WindowsServer/Input.ini"
printf 'stale\n' > "$dir/ConanSandbox/Mods/modlist.txt"
set +e
out=$(docker run --rm "${nowait[@]}" -e PUID=1234 -e PGID=2345 -e UPDATE_ON_START=false -e RCON_PASSWORD=pw -e RCON_PORT=25599 -e ADMIN_PASSWORD=adm \
    -v "$dir:/home/steam/server-files" "$IMAGE" 2>&1)
rc=$?
set -e
echo "$out" | tail -3
test "$rc" -ne 0
grep -q "UPDATE_ON_START is set to false" <<< "$out"
grep -q "Nothing to start: UPDATE_ON_START=false" <<< "$out"
grep -q "Set UPDATE_ON_START=true for the first start" <<< "$out"
game="$dir/ConanSandbox/Saved/Config/$cfg/Game.ini"
grep -qx "HarvestAmountMultiplier=3" "$game"
grep -qE "^RconPassword *= *pw$" "$game"
grep -qE "^RconEnabled *= *1$" "$game"
grep -qE "^RconPort *= *25599$" "$game"
grep -qE "^AdminPassword *= *adm$" "$dir/ConanSandbox/Saved/Config/$cfg/ServerSettings.ini"
test "$(cat "$conf"/{Linux,Windows}Server/{Engine,Input}.ini | sort -u)" = new
test ! -e "$dir/ConanSandbox/Mods/modlist.txt"
test "$(docker run --rm -v "$dir:/d" --entrypoint stat "$IMAGE" -c %u:%g /d/steam_appid.txt)" = 1234:2345
# A start leaves files that already have the right owner alone (chown would change their ctime).
before=$(stat -c %z "$dir/ConanSandbox/Mods")
docker run --rm "${nowait[@]}" -e PUID=1234 -e PGID=2345 -e UPDATE_ON_START=false -v "$dir:/home/steam/server-files" "$IMAGE" > /dev/null 2>&1 || true
test "$(stat -c %z "$dir/ConanSandbox/Mods")" = "$before"
docker run --rm -v "$parent:/p" --entrypoint rm "$IMAGE" -rf /p/server-files
rmdir "$parent"

echo "smoke OK: $IMAGE ($VARIANT)"
