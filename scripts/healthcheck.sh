#!/bin/bash
# Healthy once the server answers a Steam A2S_INFO query on its query port. A server may first reply with
# a challenge (type A), which the query then has to repeat; the answer itself is type I.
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
        if reply[:5] == b"\xff\xff\xff\xffA":
            s.send(query + reply[5:9])
            reply = s.recv(4096)
except OSError as error:
    sys.exit(f"No answer to a Steam query on port {port}: {error}")
if reply[:5] != b"\xff\xff\xff\xffI":
    sys.exit(f"Not a Steam server info reply on port {port}")
'
