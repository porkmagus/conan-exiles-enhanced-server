#!/bin/bash
# Healthy once the server answers a Steam A2S_INFO query on its query port. A server may first reply with
# a challenge (type A, 4 bytes), which the query then has to repeat; the answer itself is type I.
# shellcheck source=scripts/functions.sh
source "/usr/local/lib/conan-server/functions.sh"
if [ ! -e "$LAUNCHED" ]; then
    echo "The game has not been started yet: the container is updating, preparing or waiting to try again"
    exit 1
fi
exec python3 -ISc '
import os, socket, sys
query = b"\xff\xff\xff\xffTSource Engine Query\0"
port = int(os.environ.get("QUERY_PORT") or 27015)
try:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.settimeout(3)
        s.connect(("127.0.0.1", port))
        s.send(query)
        reply = s.recv(4096)
        if reply[:5] == b"\xff\xff\xff\xffA" and len(reply) == 9:
            s.send(query + reply[5:])
            reply = s.recv(4096)
except OSError as error:
    sys.exit(f"No answer to a Steam query on port {port}: {error}")
# After the type and protocol bytes: name, map, folder and game, each ending in a zero byte, then the app ID
# (2 bytes), players, maximum, bots, server type, OS, password and VAC (1 byte each), then the version.
rest = reply[6:].split(b"\0", 4)
if reply[:5] != b"\xff\xff\xff\xffI" or len(rest) < 5 or b"\0" not in rest[4][9:]:
    sys.exit(f"Not a complete Steam server info reply on port {port}")
'
