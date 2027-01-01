# tern-plugins

[Tern](https://github.com/stencil-hq/tern) 터미널 플러그인 모음이다. 플러그인 하나가 `plugins/<id>/` 폴더 하나다.

| 플러그인 | 하는 일 |
|---|---|
| [itda-docs](plugins/itda-docs/README.md) | 마크다운 파일을 itda-docs 뷰어로 연다(Mac·iPad) |
| [rdp](plugins/rdp/README.md) | Windows PC 를 원격 데스크톱(RDP)으로 블록에서 연다 (시제품) |
| [plugin-sync](plugins/plugin-sync/README.md) | Mac 에 설치한 플러그인을 iPad 로 자동으로 가져온다 |
| [dictation](plugins/dictation/README.md) | 대화상자에서 받아쓴 글을 클립보드에 복사한다(iPad) |

## 설치

```sh
tern plugin install github.com/itda-work/tern-plugins/plugins/itda-docs
```

이 저장소를 받아 고치면서 쓸 때는 원본 폴더를 연결한다.

```sh
just link itda-docs      # 이 저장소의 원본을 지금 쓰는 Tern 에 연결
just status              # 로드 상태
just unlink itda-docs    # 되돌리기
```

## 개발

```sh
just new my-plugin "내 플러그인"   # templates/basic 에서 만들기
just check                         # 타입 검사(luau-lsp 필요)
just test                          # 헤드리스 시나리오 전부, 동시에 4개
just test my-plugin                # 하나만
```

`just check` 에는 [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) 가 필요하다. Homebrew 에 없으므로 릴리스에서 받아 `PATH` 에 있는 폴더에 넣는다(macOS, 1.71.0 으로 확인).

```sh
tmp=$(mktemp -d)
curl -fL -o "$tmp/luau-lsp.zip" https://github.com/JohnnyMorganz/luau-lsp/releases/latest/download/luau-lsp-macos.zip
unzip "$tmp/luau-lsp.zip" -d "$tmp"
mkdir -p ~/.local/bin
install -m 755 "$tmp/luau-lsp" ~/.local/bin/luau-lsp
luau-lsp --version
```

- [docs/tern-plugin-system.md](docs/tern-plugin-system.md) — Tern 플러그인 구조 요약
- [docs/markdown-viewer.md](docs/markdown-viewer.md) — 마크다운 기본 뷰어 검토 결과

## 라이선스

[MIT](LICENSE)
