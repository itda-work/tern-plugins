#!/bin/sh
# 실행마다 다른 데이터 폴더에 Mac 의 플러그인 폴더(source)와 iPad 의 플러그인 폴더(target)를 꾸민다.
set -eu
data=$1
plugin() { # 폴더 id 내용 [manifest 추가]
	mkdir -p "$1"
	printf 'schema = 1\nid = "%s"\nname = "%s"\nversion = "1"\n%s\n' "$2" "$2" "${4-window = \"window.luau\"}" >"$1/plugin.toml"
	echo "$3" >"$1/window.luau"
}
plugin "$data/source/alpha" alpha "return 'new'"
mkdir -p "$data/source/alpha/lib" "$data/source/alpha/tests"
printf 'a\000\377b' >"$data/source/alpha/lib/bytes.bin"
echo skip >"$data/source/alpha/tests/skip.txt"
plugin "$data/linked" gamma "return 'linked'"
echo "$data/linked" >"$data/source/gamma.path"
plugin "$data/source/hostonly" hostonly "" 'host = "host.luau"'
# 사용자가 폴더 이름을 바꿔 복사한 옛 판과, iPad 에만 있는 플러그인
plugin "$data/target/Alpha copy" alpha "return 'old'"
plugin "$data/target/mine" mine "return 'mine'"
