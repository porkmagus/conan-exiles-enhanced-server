#!/bin/bash
# shellcheck source=scripts/functions.sh
source "/usr/local/lib/conan-server/functions.sh"

Banner
Log INIT "Checking file ownership"

if ! [[ "${PUID}" =~ ^[0-9]+$ && "${PGID}" =~ ^[0-9]+$ ]]; then
    Log ERROR "PUID and PGID must be set to numbers. Please set these in the environment variables."
    exit 1
fi
[ "$(id -u steam)" = "${PUID}" ] || usermod -o -u "${PUID}" steam || exit 1
[ "$(id -g steam)" = "${PGID}" ] || groupmod -o -g "${PGID}" steam || exit 1

# Every file is checked, but only one with another owner is changed: chown -R writes to all of them.
find /home/steam \( ! -user steam -o ! -group steam \) -exec chown -h steam:steam {} + \
    || Log WARN "Could not set the owner of every file in server-files; the server may not be able to save"

# Left by a stop of the previous run, whose PIDs can be in use again.
rm -rf /tmp/stopping-* "$LAUNCHED"

# shellcheck disable=SC2317
term_handler() {
    STOPPING=1
    if [ -n "$(server_pid)" ]; then
        shutdown_server
    else
        # Still downloading or preparing: stop the start script.
        kill -SIGTERM "$killpid"
    fi
    wait "$killpid"
}

trap 'term_handler' SIGTERM

# Says once when the server first answers; until then the game's own log gives no clear sign.
{
    until /usr/local/lib/conan-server/healthcheck.sh 2>/dev/null; do sleep 5; done
    GAME_IS_LOGGING=1 Log READY "The server answers Steam queries, $SECONDS s after the container started"
} &
ready_pid="$!"

# The start script runs as steam: it updates the server, then becomes the server.
su steam -c /usr/local/lib/conan-server/start.sh &

killpid="$!"
wait "$killpid"
status=$?

# Docker restarts a container that ran for over 10 s at once, however often it fails. So a start that failed
# after using the network, and a server that ended by itself within 10 minutes, wait first: 1 minute,
# doubling up to 16 while they keep failing. A stop, also one by the watchdog, is not a failure.
failed_starts=/tmp/failed-starts
if [ -n "$STOPPING" ] || compgen -G '/tmp/stopping-*' > /dev/null; then
    rm -f "$failed_starts"
    exit "$status"
fi
if [ -e "$LAUNCHED" ]; then
    ran=$(($(date +%s) - $(stat -c %Y "$LAUNCHED")))
    GAME_IS_LOGGING=1 Log ERROR "The server ended by itself after $ran s (status $status)"
    if [ "$ran" -ge 600 ]; then
        rm -f "$failed_starts"
        exit "$status"
    fi
elif [ "$status" != "$RETRY_LATER" ]; then
    exit "$status"
fi
kill "$ready_pid"
pkill -f /usr/local/lib/conan-server/watchdog.sh
failures=$(cat "$failed_starts" 2>/dev/null)
failures=${failures:-0}
minutes=$((failures < 4 ? 2 ** failures : 16))
echo "$((failures + 1))" > "$failed_starts"
Log INFO "Trying again in $minutes minute(s); restart the container to try now"
sleep "${minutes}m" &
killpid="$!"
wait "$killpid"
exit "$status"
