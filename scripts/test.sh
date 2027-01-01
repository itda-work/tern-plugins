#!/bin/sh
# 플러그인의 시나리오를 헤드리스 Tern 에서 동시에 돌린다(기본 4개씩).
# 사용법: test.sh [id...]   — 없으면 전부
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d "${TMPDIR:-/tmp}/tern-plugins.XXXXXX")
[ $# -gt 0 ] || set -- $(ls "$root/plugins")
for id in "$@"; do
	dir="$root/plugins/$id"
	ls "$dir"/tests/*.txt >/dev/null 2>&1 || {
		echo "시나리오가 없습니다: plugins/$id/tests/*.txt" >&2
		exit 1
	}
	for file in "$dir"/tests/*.txt; do
		printf '%s\0' "$id/$(basename "$file" .txt)"
	done
done >"$out/list"
export root out
if xargs -0 -n1 -P "${JOBS:-4}" sh -c '
	id=${1%%/*} name=${1#*/}
	# 시나리오마다 복사본에서 돌린다. 파일을 바꿔도 저장소와 다른 시나리오에 번지지 않는다.
	mkdir -p "$out/$id" "$out/src/$1"
	cp -R "$root/plugins/$id" "$out/src/$1/"
	cd "$out/src/$1/$id"
	# tests/env.sh 가 있으면 시험용 환경 변수를 읽는다.
	[ ! -f tests/env.sh ] || . ./tests/env.sh
	if tern plugin test . "tests/$name.txt" --out "$out/$id" >"$out/$id/$name.log" 2>&1; then
		echo "통과  $id/$name"
	else
		echo "실패  $id/$name"
		cat "$out/$id/$name.log"
		exit 1
	fi
' _ <"$out/list"; then
	echo "모두 통과 (결과물: $out)"
else
	echo "실패한 시나리오가 있습니다 (결과물: $out)" >&2
	exit 1
fi
