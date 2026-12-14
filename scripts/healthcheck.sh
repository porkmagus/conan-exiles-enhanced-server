#!/bin/bash
# Healthy once the server answers a Steam A2S_INFO query on its query port.
# Bash reads a UDP socket a byte at a time, so one byte (the 0xFF that starts every reply) is the proof.
LC_ALL=C
exec 3<>"/dev/udp/127.0.0.1/${QUERY_PORT:-27015}" || exit 1
printf '\xff\xff\xff\xffTSource Engine Query\0' >&3
read -r -n 1 -t 3 _ <&3
