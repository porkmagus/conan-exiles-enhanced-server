#!/bin/bash
# shellcheck source=scripts/functions.sh
source "/usr/local/lib/conan-server/functions.sh"

# Set first: as PID 1, this script ignores a SIGTERM that arrives before it has a handler.
# shellcheck disable=SC2317
term_handler() {
    STOPPING=1
    # The readiness and RCON check would report on a server that is stopping.
    [ -z "$ready_pid" ] || kill "$ready_pid" 2> /dev/null
    if [ -n "$(server_pid)" ]; then
        shutdown_server
        saved=$?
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
Log INIT "Checking file ownership for PUID ${PUID} and PGID ${PGID}"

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

    # Says once when the server first answers; until then the game's own log gives no clear sign. Then
    # checks RCON once, which the watchdog needs to warn players and to see that the server is empty.
    {
        until /usr/local/lib/conan-server/healthcheck.sh > /dev/null 2>&1; do sleep 5; done
        touch "$READY"
        GAME_IS_LOGGING=1 Log READY "Server is up after $SECONDS s: it answers Steam queries on port ${QUERY_PORT:-27015}"
        if [ -n "${RCON_PASSWORD}" ]; then
            for try in $(seq 12); do
                if rcon --address "127.0.0.1:${RCON_PORT:-25575}" --password "${RCON_PASSWORD}" listplayers > /dev/null 2>&1; then
                    GAME_IS_LOGGING=1 Log OK "RCON answers on port ${RCON_PORT:-25575}"
                    break
                fi
                [ "$try" = 12 ] && GAME_IS_LOGGING=1 Log WARN "RCON does not answer on port ${RCON_PORT:-25575}; restarts cannot warn players"
                sleep 5
            done
        fi
    } &
    ready_pid="$!"

    # Sums up the game's errors from its log file. Nothing waits for it and nothing depends on it.
    ACCENT="$ACCENT" setpriv --reuid steam --regid steam --clear-groups \
        nice -n 19 python3 -I -S /usr/local/lib/conan-server/gamelog.py 2> /dev/null &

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
    # After a stop that reached the game, 0 says its save was confirmed and 1 that it was not. The stop's
    # wait returns 143 whatever happened.
    exit "${saved:-$status}"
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
Log INFO "Trying again in $(plural "$minutes" minute); restart the container to try now"
sleep "${minutes}m" &
killpid="$!"
# A stop that came just before the wait began has nothing left to end.
[ -n "$STOPPING" ] || wait "$killpid"
exit "$status"
