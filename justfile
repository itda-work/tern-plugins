# 명령 목록
default:
    @just --list

# 새 플러그인 만들기: just new my-plugin "내 플러그인"
new id name=id:
    ./scripts/new-plugin.sh "{{id}}" "{{name}}"

# 이 Tern 판의 타입 정의 만들기(git 이 무시한다)
types:
    tern plugin types .

# 타입 검사(luau-lsp 필요)
check: types
    luau-lsp analyze --definitions=@tern=tern.d.luau $(find plugins -name '*.luau')

# 헤드리스 시나리오: just test [id...]
test *ids:
    ./scripts/test.sh {{ids}}

# 지금 쓰는 Tern 에 원본 폴더를 연결(저장하면 다시 불러온다)
link id:
    tern plugin link "plugins/{{id}}"

unlink id:
    tern plugin unlink "{{id}}"

# 로드 상태와 문제
status:
    tern plugin list
