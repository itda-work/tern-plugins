# Plugin Sync

Mac 에 설치한 플러그인을 iPad(iPhone) 의 Tern 으로 자동으로 가져온다.

## 설치

Mac 과 iPad 에 모두 둔다. iPad 에는 처음 한 번만 직접 복사한다.

1. Mac: `tern plugin install github.com/itda-work/tern-plugins/plugins/plugin-sync`
2. iPad: 이 폴더를 파일 앱의 **나의 iPad › Tern › Plugins** 에 복사한다.
3. iPad 의 Tern 에서 Mac 에 연결된 세션을 연다. 몇 초 뒤 그 Mac 에서 가져올지 묻는다.

## 동작

- 연결된 동안 1분마다 견주어, 달라진 플러그인만 받는다. 명령 팔레트의 **플러그인 지금 가져오기** 로 바로 할 수도 있다.
- 창 쪽(`window` 나 `[ui.*]`)이 있는 플러그인만 받는다. iPad 는 호스트 쪽을 돌리지 않는다.
- `tests`, `node_modules`, 점으로 시작하는 파일은 받지 않는다. 파일 200개나 4 MiB 를 넘는 플러그인도 받지 않는다.
- iPad 에서 고친 파일은 Mac 의 것으로 덮어쓴다. iPad 에만 있는 플러그인은 그대로 둔다.
- Mac 에서 지운 플러그인과 파일은 iPad 에서 지우지 않는다. 파일 앱에서 직접 지운다.

## 믿는 범위

**허락한 Mac 이 보낸 코드가 iPad 에서 실행된다.** 처음에 만든 무작위 식별값을 기억해, 다른 곳에 연결했을 때는 받지 않는다. 식별값은 실수로 다른 서버에서 받는 일을 막을 뿐이다. 그 값을 아는 서버까지 막지는 못한다.

끄려면 명령 팔레트에서 **플러그인 자동으로 가져오기 끄기** 를 쓴다. 다시 켜려면 **플러그인 지금 가져오기** 를 쓴다.

## 구조

- `host.luau`, `lib/source.luau`: Mac 쪽. 목록과 파일을 준다.
- `window.luau`, `lib/target.luau`: iPad 쪽. 모두 받아 해시를 확인한 뒤에 쓴다. 쓰다가 끊기면 다음 차례에 다시 견주어 맞춘다.
