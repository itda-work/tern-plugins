#!/bin/sh
# 중계 프로그램을 빌드해 플러그인이 찾는 자리(~/.local/bin)에 둔다.
set -eu
cd "$(dirname "$0")"
[ -f web/vendor/iron-remote-desktop-rdp.js ] || ./fetch-web.sh
mkdir -p "$HOME/.local/bin"
go build -trimpath -ldflags="-s -w" -o "$HOME/.local/bin/rdp-relay.new" .
mv "$HOME/.local/bin/rdp-relay.new" "$HOME/.local/bin/rdp-relay"
echo "설치했습니다: $HOME/.local/bin/rdp-relay"
