#!/bin/bash
# shellcheck source=scripts/functions.sh
source "/usr/local/lib/conan-server/functions.sh"

Banner
Log INIT "Setting file permissions"

if ! [[ "${PUID}" =~ ^[0-9]+$ && "${PGID}" =~ ^[0-9]+$ ]]; then
    Log ERROR "PUID and PGID must be set to numbers. Please set these in the environment variables."
    exit 1
fi
[ "$(id -u steam)" = "${PUID}" ] || usermod -o -u "${PUID}" steam || exit 1
[ "$(id -g steam)" = "${PGID}" ] || groupmod -o -g "${PGID}" steam || exit 1

chown -R steam:steam /home/steam/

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

# The start script runs as steam: it updates the server, then becomes the server.
su steam -c /usr/local/lib/conan-server/start.sh &

killpid="$!"
wait "$killpid"
