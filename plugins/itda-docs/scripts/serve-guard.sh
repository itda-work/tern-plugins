#!/bin/sh
# 인자로 받은 명령을 띄우고, 이 스크립트의 stdin 이 닫히면 함께 끝낸다.
# Tern 창이 갑자기 사라져도(강제 종료 포함) 문서 서버가 남지 않게 한다.
exec 3<&0
"$@" 3<&- </dev/null &
child=$!
trap 'kill "$child" 2>/dev/null' TERM INT HUP
(cat <&3 >/dev/null; kill "$child" 2>/dev/null) >/dev/null 2>&1 &
watcher=$!
exec 3<&-
wait "$child"
status=$?
# 신호로 wait 가 먼저 풀렸으면 자식이 실제로 끝날 때까지 기다린다.
if kill -0 "$child" 2>/dev/null; then
	wait "$child"
	status=$?
fi
pkill -P "$watcher" 2>/dev/null
kill "$watcher" 2>/dev/null
exit "$status"
