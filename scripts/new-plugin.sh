#!/bin/sh
# templates/basic 을 plugins/<id> 로 복사하고 이름을 채운다.
set -eu
id=${1:-}
name=${2:-$id}
if ! printf '%s' "$id" | LC_ALL=C grep -Eq '^[a-z][a-z0-9-]{0,31}$'; then
	echo "사용법: new-plugin.sh <id> [이름]  (id: 소문자로 시작, 소문자·숫자·- 만, 32자까지)" >&2
	exit 2
fi
case "$name" in
*[\"\\/\&]*)
	echo "이름에 \" \\ / & 는 쓸 수 없습니다" >&2
	exit 2
	;;
esac
root=$(cd "$(dirname "$0")/.." && pwd)
dest="$root/plugins/$id"
if [ -e "$dest" ]; then
	echo "이미 있습니다: $dest" >&2
	exit 1
fi
cp -R "$root/templates/basic" "$dest"
find "$dest" -type f | while IFS= read -r file; do
	sed "s/__ID__/$id/g; s/__NAME__/$name/g" "$file" >"$file.tmp"
	mv "$file.tmp" "$file"
done
echo "만들었습니다: plugins/$id"
