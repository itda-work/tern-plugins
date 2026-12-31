#!/bin/sh
# 시험용 itda-docs. 이름에 broken 이 든 문서는 실패하고, 나머지는 주소 한 줄을 내고 기다린다.
for last; do :; done
# 시나리오가 기다리는 명령을 먼저 시작할 틈을 준다. 뷰어가 뜨면 포커스가 옮겨 간다.
sleep 0.5
case "$last" in
*broken*)
	echo "오류: 시험용 실패" >&2
	exit 1
	;;
esac
echo '{"urls":["http://127.0.0.1:9/s/stub"]}'
exec sleep 60
