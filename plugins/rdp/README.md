# Remote Desktop

Windows PC 를 원격 데스크톱(RDP)으로 Tern 블록에서 연다. Windows 쪽에는 Tern 이 없어도 된다.

## 설치

중계 프로그램이 필요하다. Go, npm 패키지를 받을 네트워크가 있는 Mac 에서 빌드한다.

```sh
relay/rdp/install.sh    # ~/.local/bin/rdp-relay 에 설치
just link rdp           # 지금 쓰는 Tern 에 연결
```

iPad 에서는 이 폴더를 파일 앱의 **나의 iPad › Tern › Plugins** 에 복사한다. 중계는 연결된 Mac 에서 돌기 때문에 Mac 에도 설치되어 있어야 한다.

## 쓰는 법

- 명령 팔레트의 **원격 데스크톱 열기**: PC 를 고르거나 `[사용자@]주소[:포트]` 로 더한다. 비밀번호는 열린 블록에서 매번 입력하며 저장하지 않는다.
- **원격 데스크톱 PC 지우기**: 저장한 주소와 기억한 서버 인증서를 지운다.
- 터치: 톡은 클릭, 길게 누르기와 두 손가락 톡은 오른쪽 클릭, 끌기는 스크롤이다.

처음 접속하는 서버는 비밀번호를 보내기 전에 인증서 지문을 보여 주고 묻는다. **믿고 연결**을 누르면 기억하고, 그 뒤로 지문이 다르면 연결을 막는다. 인증서를 바꾼 것이 맞다면 PC 를 지우고 다시 추가한다.

지문이 맞는지 보려면 Windows 의 관리자 PowerShell 에서 확인한다.

```powershell
Get-ChildItem 'Cert:\LocalMachine\Remote Desktop' | ForEach-Object { $_.GetCertHashString('SHA256') }
```

블록 주소의 `#` 뒤에는 이 중계를 쓰는 열쇠가 있다. 비밀번호가 아니며, 중계가 끝나면 쓸모없어진다.

## 구조

`window.luau` 가 PC 를 고르게 하고, Mac 의 `host.luau` 가 `rdp-relay` 를 띄워 주소를 돌려준다. 중계는 `127.0.0.1` 에서만 받고, 페이지가 10분 동안 없으면 스스로 끝난다. 다른 위치의 중계는 `TERN_RDP_RELAY` 로 지정한다.
