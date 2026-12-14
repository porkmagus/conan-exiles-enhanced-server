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
rm -rf /tmp/stopping-*

# shellcheck disable=SC2317
term_handler() {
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

# The start script runs as steam: it updates the server, then becomes the server.
su steam -c /usr/local/lib/conan-server/start.sh &

killpid="$!"
wait "$killpid"
