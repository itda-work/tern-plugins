# Tern 플러그인 구조 요약

Tern 1.0.8 의 내장 매뉴얼(`tern docs`)을 기준으로 정리했다. 자세한 것은 괄호 안의 페이지에 있다.

## 두 쪽

플러그인은 `plugin.toml` 과 Luau 파일로 된 폴더다(`concepts/packages`).

| | 호스트 쪽 `host.luau` | 창 쪽 `window.luau` |
|---|---|---|
| 도는 곳 | 페인이 도는 기계의 세션 데몬 | 창을 보여 주는 기계 |
| 맡는 것 | 블록, 명령 렌즈, `spawn` 필터 | 명령, 단축키, 라우트, 크롬, 레이아웃 |
| 핸들러 하나의 한도 | 2 초 | 50 ms |

## 만들 수 있는 것

| 하고 싶은 일 | 쓰는 것 | 매뉴얼 |
|---|---|---|
| 파일·링크를 여는 방식 바꾸기 | `tern.route.open`, `tern.route.link` | `guides/routing` |
| 명령 출력을 표나 그래프로 보기 | 렌즈 `[[lenses]]` | `guides/lenses` |
| 전용 화면 | 블록 `[[blocks]]` | `guides/blocks` |
| 명령과 단축키 | `tern.command`, `tern.bind`, `tern.override` | `guides/commands` |
| 탭·상태 막대·사이드바 | `tern.chrome.*` | `guides/chrome` |
| 작업 공간 배치 | `cx.layout`, `cx.session` | `guides/layout` |
| 웹 화면 붙이기 | `cx.browser` | `reference/api-window` |
| 내장 에이전트 확장 | `tern.carly.*` | `guides/carly` |

블록에 웹뷰를 직접 넣는 `web.embed` 도 있지만 사용자가 권한을 따로 켜야 한다. 웹 화면은 브라우저 블록으로 여는 편이 단순하다.

## 권한과 신뢰

플러그인은 사용자 권한으로 파일과 프로세스를 다룬다. 샌드박스가 아니므로 남의 플러그인은 코드를 읽고 설치한다(`concepts/security`).

## 시험

`tern plugin test DIR` 은 창과 데몬 없이 플러그인을 불러와 `tests/*.txt` 를 돌린다. 설치된 플러그인과 설정은 건드리지 않는다. 헤드리스에서는 웹 페이지를 실제로 불러오지 않으므로 페이지 내용은 진짜 창에서 확인해야 한다.
