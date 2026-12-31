#!/bin/sh
# rdp-relay 대신 쓴다. 네트워크 없이 주소만 알려 주고 표준 입력이 닫힐 때까지 기다린다.
# 시험이 터미널에서 기다리기 시작한 뒤에 블록이 열리게 한다.
sleep 0.5
echo '{"url":"http://127.0.0.1:59999/#test-key"}'
echo '{"cert":"abc123"}'
cat >/dev/null
