#!/bin/sh
# IronRDP 웹 패키지를 정해진 판으로 받아 web/vendor/ 에 둔다.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p web/vendor
get() {
	npm pack "@devolutions/$1@$2" --silent --pack-destination "$tmp" >/dev/null
	got="sha512-$(openssl dgst -sha512 -binary "$tmp/devolutions-$1-$2.tgz" | openssl base64 -A)"
	[ "$got" = "$3" ] || { echo "$1: 체크섬이 다르다 ($got)" >&2; exit 1; }
	tar xzf "$tmp/devolutions-$1-$2.tgz" -C "$tmp"
	cp "$tmp/package/$1.js" web/vendor/
	rm -rf "$tmp/package"
}
get iron-remote-desktop 0.12.1 sha512-GH/OZDLjUiqC0PSCiv1j2iPQsa/vvkGwVMcyr1NI3KDydLS9j53Ssyvq85zc/FBxt69t3487UojOXR4fEurgPw==
get iron-remote-desktop-rdp 0.9.0 sha512-m2yf+acRpUgat8JIkHpH9BRfKhdoxJPhti4JsT1S87JOUJBl0dLTbPpOgDgCy5zY5eBDLE+gZwAUAOvfbZwLbQ==
