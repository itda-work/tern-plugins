# itda-docs

Tern 에서 마크다운을 열면 itda-docs 뷰어를 옆 블록에 띄운다. 파일을 고치면 화면도 바뀐다.

macOS 와 `/Applications/itda-docs.app`(또는 `~/Applications`)이 필요하다. 다른 실행 파일을 쓰려면 Tern 데몬을 띄우는 환경에 `ITDA_DOCS_BIN` 을 준다. 앱이 없으면 Tern 편집기로 열린다.

## iPad 에서 쓰기

Mac 에 플러그인을 둔 채로, 이 폴더를 iPad 의 파일 앱에서 나의 iPad › Tern › Plugins 에 복사한다. Mac 에 접속해 마크다운을 누르면 Mac 이 서버를 띄우고 iPad 에 뷰어가 뜬다.

## 명령

| 명령 | 하는 일 |
|---|---|
| itda-docs 뷰어로 보기 | 보고 있는 마크다운을 뷰어로 연다 |
| Tern 편집기로 원문 열기 | 뷰어의 원문을 편집기로 연다 |
| itda-docs 앱에서 열기 | 편집이 되는 앱 창으로 연다 |
| 마크다운 기본 뷰어 켜기/끄기 | 자동으로 여는 것을 켜고 끈다 |

어떤 열기를 맡는지와 한계는 [검토 문서](../../docs/markdown-viewer.md)에 있다.
