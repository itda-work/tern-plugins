#!/bin/sh
# rdp-relay 대신 쓴다. RDP 서버 없이 127.0.0.1 에서 살아 있는지와 끝내라는 요청에만 답한다.
exec /usr/bin/python3 "$(dirname "$0")/stub_relay.py" "$@"
