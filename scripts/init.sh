#!/bin/bash
# shellcheck source=scripts/functions.sh
source "/usr/local/lib/conan-server/functions.sh"

# Set first: as PID 1, this script ignores a SIGTERM that arrives before it has a handler.
# shellcheck disable=SC2317
term_handler() {
    STOPPING=1
    if [ -n "$(server_pid)" ]; then
        shutdown_server
    elif [ -n "$killpid" ]; then
        # Still downloading, preparing or waiting: stop that.
        kill -SIGTERM "$killpid"
    else
        exit 0
    fi
    wait "$killpid"
}

trap 'term_handler' SIGTERM

Banner
Log INIT "Checking file ownership"

# Left by the previous run of this container, whose PIDs can be in use again.
rm -rf /tmp/stopping-* "$LAUNCHED" "$READY"

if ! [[ "${PUID}" =~ ^[0-9]+$ && "${PGID}" =~ ^[0-9]+$ ]]; then
    Log ERROR "PUID and PGID must be set to numbers. Please set these in the environment variables."
    status=1
elif ! { [ "$(id -u steam)" = "${PUID}" ] || usermod -o -u "${PUID}" steam; } \
    || ! { [ "$(id -g steam)" = "${PGID}" ] || groupmod -o -g "${PGID}" steam; }; then
    Log ERROR "Cannot give the steam user UID ${PUID} and GID ${PGID}"
    status=1
else
    # Every file is checked, but only one with another owner is changed: chown -R writes to all of them.
    # start.sh refuses to start a world it cannot save.
    find /home/steam \( ! -user steam -o ! -group steam \) -exec chown -h steam:steam {} + \
        || Log WARN "Could not set the owner of every file in server-files"

    # Says once when the server first answers; until then the game's own log gives no clear sign.
    {
        until /usr/local/lib/conan-server/healthcheck.sh > /dev/null 2>&1; do sleep 5; done
        touch "$READY"
        GAME_IS_LOGGING=1 Log READY "The server answers Steam queries, $SECONDS s after the container started"
    } &
    ready_pid="$!"

    # The start script runs as steam: it updates the server, then becomes the server.
    su steam -c /usr/local/lib/conan-server/start.sh &
    killpid="$!"
    wait "$killpid"
    status=$?
fi

# Docker restarts a container that ran for over 10 s at once, however often it fails, and one that failed
# sooner after a minute at most. So every start that ends without a stop waits first: 1 minute, doubling
# up to 16 while it keeps failing. A stop, also one by the watchdog, is not a failure, and neither is a
# server that answered queries and ran for 10 minutes before it ended. The count lasts as long as the
# container, so a recreated one (new settings or image) tries at once.
failed_starts=/tmp/failed-starts
if [ -n "$STOPPING" ] || compgen -G '/tmp/stopping-*' > /dev/null; then
    rm -f "$failed_starts"
    exit "$status"
fi
if [ -e "$LAUNCHED" ]; then
    ran=$(($(date +%s) - $(stat -c %Y "$LAUNCHED")))
    GAME_IS_LOGGING=1 Log ERROR "The server ended by itself after $ran s (status $status)"
    if [ -e "$READY" ] && [ "$ran" -ge 600 ]; then
        rm -f "$failed_starts"
        exit "$status"
    fi
fi
[ -z "$ready_pid" ] || kill "$ready_pid" 2> /dev/null
pkill -f /usr/local/lib/conan-server/watchdog.sh
pkill -x Xvfb
failures=$(cat "$failed_starts" 2>/dev/null)
failures=${failures:-0}
minutes=$((failures < 4 ? 2 ** failures : 16))
echo "$((failures + 1))" > "$failed_starts"
Log INFO "Trying again in $minutes minute(s); restart the container to try now"
sleep "${minutes}m" &
killpid="$!"
# A stop that came just before the wait began has nothing left to end.
[ -n "$STOPPING" ] || wait "$killpid"
exit "$status"
