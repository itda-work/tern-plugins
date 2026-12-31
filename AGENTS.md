# tern-plugins

- 플러그인은 `plugins/<id>/` 에 하나씩 둔다. 새로 만들 때는 `just new <id> [이름]` 을 쓴다.
- API 는 기억으로 쓰지 말고 설치된 판의 매뉴얼에서 찾는다: `tern docs`, `tern docs search <낱말>`, `tern docs reference/api-window`.
- 고친 뒤 `just check` 와 `just test` 를 돌린다. 시나리오는 `plugins/<id>/tests/*.txt` 다.
- 시험용 환경 변수는 `plugins/<id>/tests/env.sh` 에 둔다. 시험이 진짜 앱이나 네트워크를 쓰지 않게 한다.
- 플러그인 폴더 안에 실행 중 파일을 쓰지 않는다(쓸 때마다 다시 불러온다). `tern.kv` 나 `tern.plugin.data` 를 쓴다.
- 창 쪽 핸들러는 50 ms 까지다. 프로세스는 `tern.process.spawn`·`run` 으로 띄우고 `unload` 에서 끝낸다.
- `just link` 는 사용자가 지금 쓰는 Tern 을 바꾼다. 요청받았을 때만 한다.
- 문서·주석·커밋 메시지는 한국어, 식별자는 영어로 쓴다.
- 이 저장소 밖의 외부 저장소·서비스에 PR·이슈·댓글·버그 제보를 절대 올리지 않는다(Tern·herdr 등 상위 프로젝트 포함). 올리자고 제안하지도 않는다. 외부 도구의 결함은 사용자에게 알리고 우리 쪽에서 피해 간다.
