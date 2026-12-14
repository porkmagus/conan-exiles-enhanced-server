#!/bin/bash
# Image smoke test: smoke.sh IMAGE native|wine
# Checks the runtime environment and the entrypoint wiring without downloading the game.
set -euo pipefail

IMAGE=$1
VARIANT=$2
WINE_VERSION=11.0.0.0~resolute-1

run() { docker run --rm --entrypoint bash "$IMAGE" -c "$1"; }

echo "== Base system"
run '. /etc/os-release; test "$VERSION_ID" = "26.04"; test "$(dpkg --print-architecture)" = amd64
     test -z "$(dpkg --print-foreign-architectures)"; ! command -v dotnet
     test "$(id -u steam):$(id -g steam)" = 1000:1000; ! getent passwd ubuntu
     /depotdownloader/DepotDownloader | head -1 | grep -q "DepotDownloader v3.4.0"
     rcon --version | grep -q 0.10.3; crudini --version; pgrep --version; envsubst --version | head -1'

if [ "$VARIANT" = "wine" ]; then
    echo "== WineHQ stable, WoW64, 64- and 32-bit"
    run "test \"\$(dpkg-query -W -f='\${Version}' winehq-stable)\" = '$WINE_VERSION'
         test \"\$(readlink -f /usr/bin/wine)\" = /opt/wine-stable/bin/wine
         ! dpkg -l wine wine64 wine32 libwine 2>/dev/null | grep -q '^ii'
         command -v Xvfb; wine --version"
    docker run --rm --entrypoint su "$IMAGE" steam -c '
        set -e; export WINEPREFIX=/home/steam/smoke-prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
        wineboot -i >/dev/null 2>&1
        wine cmd.exe /c echo wine64-ok | tr -d "\r" | grep -qx wine64-ok
        wine "$WINEPREFIX/drive_c/windows/syswow64/cmd.exe" /c echo wine32-ok | tr -d "\r" | grep -qx wine32-ok
        wineserver -k; echo "64-bit and 32-bit (WoW64) cmd.exe ran"'
else
    echo "== Native image carries no Wine"
    run '! command -v wine && ! dpkg -l | grep -qi wine'
fi

echo "== Entrypoint: PUID/PGID remap, ownership, missing server is reported"
parent=$(mktemp -d)
dir=$parent/server-files
mkdir "$dir"
set +e
out=$(docker run --rm -e PUID=1234 -e PGID=2345 -e UPDATE_ON_START=false \
    -v "$dir:/home/steam/server-files" "$IMAGE" 2>&1)
rc=$?
set -e
echo "$out" | tail -3
test "$rc" -ne 0
echo "$out" | grep -q "UPDATE_ON_START is set to false"
echo "$out" | grep -q "Could not find server executable"
test "$(docker run --rm -v "$dir:/d" --entrypoint stat "$IMAGE" -c %u:%g /d/steam_appid.txt)" = 1234:2345
docker run --rm -v "$parent:/p" --entrypoint rm "$IMAGE" -rf /p/server-files
rmdir "$parent"

echo "smoke OK: $IMAGE ($VARIANT)"
