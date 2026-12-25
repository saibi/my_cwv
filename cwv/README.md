# CWV - 커뮤니티 웹 모아보기

자주 가는 커뮤니티 사이트를 앱 하나에 모아 보고, 사이트별 글자 크기를 조절해 기억하는 개인용 iOS 앱입니다 (SwiftUI + WKWebView).

## 사용
- 목록: 하나의 목록입니다. `+`로 추가하고, 행을 왼쪽으로 밀면 편집/삭제, `편집` 버튼으로 모든 항목의 순서 변경과 삭제를 합니다 (전부 지워도 됩니다). 이름을 비우면 사이트를 처음 열었을 때 받은 페이지 제목을 씁니다. `편집` 버튼을 누른 상태에서 행을 탭하거나, 행을 길게 누르거나 밀면 이름/주소/확대%를 편집할 수 있습니다.
- iPhone과 iPad를 모두 지원합니다 (iPad는 모든 방향과 멀티태스킹을 지원합니다). 사이트마다 "데스크톱 사이트로 보기"를 편집 화면이나 웹 화면의 플로팅 메뉴에서 켜고 끌 수 있습니다 (기본은 모바일, 바꾸면 바로 다시 불러옵니다).
- 상단 왼쪽 `...` 메뉴: CSV 백업/복원, 기본값으로 초기화, 맨 아래 "설정". 오른쪽 위는 `편집`과 `+`입니다.
- `...` > 설정: 기본 확대%(처음 120%). 새로 추가하는 사이트와 확대%가 없는 CSV 줄에 적용되고, 이미 있는 사이트는 바뀌지 않습니다.
- `...` > 설정 맨 아래 "정보" > "오픈소스 라이선스": 외부 오픈소스 라이브러리를 쓰지 않는다는 안내와 이 앱의 MIT 라이선스(저장소 `LICENSE`를 빌드할 때 번들에 복사)를 보입니다.
- 사이트 화면의 플로팅 버튼을 한 번 탭하면 기본적으로 글자 크기(50~300%), 뒤로/앞으로, "Safari에서 열기", "버튼 위치" 등을 담은 메뉴가 열리고, 제자리에서 길게 누르면(기본 0.18초) 손을 떼기 전에 바로 목록으로 돌아갑니다. 넓은 iPad에서는 사이드바를 표시하고 사이트 선택을 해제합니다. 한 번 누름과 길게 누름의 동작(메뉴 / 목록)과 길게 누름 시간은 설정에서 바꿀 수 있으며, VoiceOver의 기본/보조 액션도 선택한 동작에 맞춰 함께 바뀝니다.
- 버튼의 좌우 표시는 뒤로/앞으로, 위아래의 `A+`/`A-`는 글자 크게/작게를 뜻합니다. 누른 채 표시 방향으로 약 0.45cm(기본값) 이상 끌었다 놓으면 해당 동작이 실행되며, 글자 크기는 한 번에 10%씩 바뀝니다. 끄는 중에는 놓으면 실행될 동작이 말풍선으로 보입니다. 약 2.25cm(기본값) 이상 끌어 놓은 지점의 가장 가까운 모서리가 현재와 다르면 버튼이 해당 모서리로 이동하고 위치가 저장됩니다. 끌었다가 원래 자리로 돌아와 놓으면 동작이 취소됩니다.
- 조이스틱 설정은 `...` > 설정 > "조이스틱"에서 바꿉니다 (바꾸면 바로 적용, 기기별로 저장, CSV 백업 제외):
  - 감도(5단계): 1단계(민감) 0.25cm, 2단계 0.35cm, 3단계(기본) 0.45cm, 4단계 0.55cm, 5단계(둔감) 0.65cm (최소 이동 거리, 모서리 이동 거리는 그 5배).
  - 길게 누름 시간(9단계, 0.03초 간격): 1단계(짧게) 0.06초, 2단계 0.09초, 3단계 0.12초, 4단계 0.15초, 5단계(기본) 0.18초, 6단계 0.21초, 7단계 0.24초, 8단계 0.27초, 9단계(길게) 0.30초. 0.9.0 이하의 5단계 설정값은 이어받지 않고 기본값으로 시작합니다.
  - 누름 동작: "한 번: 메뉴 / 길게: 목록"(기본) 또는 "한 번: 목록 / 길게: 메뉴".
- iPad의 넓은 화면(전체 화면, 절반 이상의 분할 창)에서는 목록과 사이트를 한 화면에 같이 보입니다. 목록에서 다른 사이트를 누르면 웹 영역만 바뀌고, 목록과 웹 사이의 경계를 끌어서 목록 너비를 바꿉니다 (240~480pt, 기본 320pt). 목록 위치(왼쪽/오른쪽)는 `...` > 설정 > "iPad 분할 화면"에서 고릅니다. 목록은 목록 위쪽 버튼이나 웹 화면 플로팅 메뉴의 "목록 숨기기/보이기"로 접고 폅니다. Slide Over 같은 좁은 창과 iPhone은 지금처럼 목록과 웹을 오갑니다. 분할 화면에서는 페이지 영역 어디서든 오른쪽으로 밀면 뒤로, 왼쪽으로 밀면 앞으로 갑니다 (사이드바 구분선 쪽 20pt와, 웹이 화면 끝에 닿은 쪽 24pt는 제외: 각각 너비 조절 핸들과 시스템 기본 제스처가 쓰는 구역). 표나 코드 블록처럼 페이지 안에서 가로로 스크롤되는 동작은 이동으로 보지 않습니다.
- 첫 실행 때만 `default_page.csv`(아래)로 목록을 만들고, 그 뒤로는 앱이 목록을 바꾸지 않습니다. 상단 `...` 메뉴에서 기본값으로 초기화(앱에 들어 있는 기본 목록으로 교체), CSV로 백업(파일 앱/iCloud Drive에 저장), CSV에서 복원(현재 목록을 파일 내용으로 교체)을 할 수 있습니다. 백업 CSV(v3)는 첫 줄이 `# v3`, 이어서 `# device: ipad|iphone`(만든 기기), iPad에서 만든 파일은 `# sidebar-side/width/hidden:`(분할 화면의 목록 위치/너비/숨김, iPad에서 복원할 때만 적용), 한 줄에 `주소,"이름",확대%,m|d`(m 모바일, d 데스크톱)입니다. 다른 기기에서 만든 파일을 복원할 때는 "그대로 복원"과 "데스크톱 설정은 빼고 복원" 중에서 고를 수 있습니다 (v2 이하 파일은 모두 모바일) (`default_page.csv`와 같은 형식). 첫 줄이 이 주석이 아닌 파일은 v1(`주소[,이름]`, 확대% 없음)로 읽습니다. 이름이 비어 있던 사이트는 저장된 페이지 제목이 이름으로 적히며 (복원하면 접속 없이 바로 보임, 이후 고정),  복원은 1MB, 500개까지이고 (넘는 목록은 백업 단계에서 막습니다), 같은 주소도 이름이 다르면 모두 보존합니다.
- 목록과 사이트별 글자 크기는 Keychain에도 백업되어, 앱을 지우고 다시 설치해도 같은 서명(Team ID/번들 ID)이면 복원됩니다. 버튼 위치와 마지막으로 연 사이트는 복원되지 않습니다.
- 웹뷰에서 가장자리를 밀어 뒤로/앞으로 이동하고, 첫 페이지에서 왼쪽 화면 가장자리를 밀어 목록으로 돌아갑니다. 아래로 당기면 새로고침합니다.
- 다른 도메인 링크는 앱 안의 Safari 시트로 열립니다 (시트 하단 "Safari에서 열기"로 Safari 앱 이동 가능).
- 광고(Google 광고, 카카오 애드핏)는 `cwv/CWV/adblock.json` 규칙으로 차단/숨깁니다. 사이트가 늘면 이 파일에 도메인이나 선택자를 추가하세요.
- Google 소셜 로그인은 내장 웹뷰에서 Google이 차단합니다.

## 기본 페이지 파일 (빌드 전 필수)
앱 첫 실행과 "기본값으로 초기화"에 쓰는 기본 목록은 `cwv/CWV/default_page.csv`입니다. 개인 목록이라 git에 올리지 않으므로 **빌드 전에 직접 만들어야 합니다**. 없으면 빌드 때 경고가 나오고 기본 목록은 Google 하나가 됩니다. 앱에 이미 목록이 저장되어 있으면 이 파일을 고쳐 다시 설치해도 목록은 바뀌지 않습니다 (바꾸려면 앱에서 초기화).
```
cp cwv/default_page.csv.example cwv/CWV/default_page.csv   # 견본을 복사해 고친다
```
- 첫 줄이 `# v2` 또는 `# v3`이면 한 줄에 사이트 하나 `주소,"제목",확대%[,m|d]`(`d` 데스크톱 사이트는 v3만). 예: `https://damoang.net/empathy,"다모앙-공감",120` (제목은 항상 큰따옴표로 감싸고 안의 `"` `\`는 `\"` `\\`로 씁니다. 확대%는 `120` 또는 `120%`, 없으면 설정의 기본 확대%). 첫 줄이 이 주석이 아니면 v1: `주소[,제목]`, 첫 쉼표 뒤가 모두 제목이고 확대%는 없습니다.
- 제목은 옵션입니다. 없으면 사이트를 처음 열었을 때 받은 페이지 제목이 목록 이름이 되고(그 전에는 도메인), 한 번 받은 제목은 앱을 다시 실행해도 유지됩니다. 주소에 쉼표가 있으면 주소를 따옴표로 감쌉니다 (예: `"https://a.com/?q=a,b","이름",100`, 주소 안의 따옴표는 두 개).
- `#`으로 시작하는 줄, 빈 줄, 잘못된 주소 줄은 무시합니다. 앱에서 백업한 CSV를 이 파일로 복사해 기본값으로 쓸 수도 있습니다.

## 개발
- 앱 아이콘 재생성: `mkdir -p build && swiftc -parse-as-library cwv/make_icon.swift -o build/make_icon && build/make_icon cwv/CWV/Assets.xcassets/AppIcon.appiconset/icon.png`
- 앱 아이콘 검증은 `sh cwv/test_icon.sh`로 실행합니다. 에셋과 재생성 PNG의 크기, RGB 및 알파 채널을 검사하고 같은 환경에서 반복 생성 결과를 비교합니다.
- 버전: `cwv/Version.xcconfig`의 `MARKETING_VERSION` 한 줄만 고친다 (올리는 규칙은 `AGENTS.md` "버전 관리"). 목록 화면 제목 옆의 `v0.1.0`을 탭하면 빌드 시각이 보인다 (빌드 때마다 `BuildTime.txt`로 갱신).
- 자체 검증: `mkdir -p build && swiftc -parse-as-library cwv/CWV/Site.swift cwv/CWV/SiteStore.swift cwv/test_site.swift -o build/test_site && build/test_site`
- 실기기 확인: Xcode에서 `cwv/CWV.xcodeproj`를 열고 Signing에 본인 Apple ID 팀을 지정한 뒤 Run.

## iPadOS 15/16 USB 설치

Xcode 27.2에서 iOS/iPadOS 15.0용 빌드를 만들 수 있습니다. iPadOS 15/16 실기기에는 iloader로 USB 설치합니다. [Apple Xcode 지원 범위](https://developer.apple.com/xcode/system-requirements/)

1. 저장소 루트에서 `sh cwv/make_ipa.sh`로 `build/CWV.ipa`를 만듭니다. `unzip -p build/CWV.ipa Payload/CWV.app/Info.plist | plutil -extract MinimumOSVersion raw -o - -`의 출력은 `15.0`입니다.
2. iPad를 Mac과 USB로 연결하고 잠금을 풉니다. iloader에서 해당 기기를 선택하고 `Import IPA`로 `build/CWV.ipa`를 고릅니다. 인증이나 개발자 신뢰 요청이 나오면 iloader 또는 iPad 화면에서 승인합니다.
3. `idevice_id -l`과 `ideviceinfo -u <UDID> -k DeviceName`으로 USB 기기를 식별한 뒤 `ideviceinstaller -u <UDID> list --user`에서 `local.saibi.cwv`로 시작하는 앱과 버전을 확인합니다.

iPad Air 2(iPadOS 15.8.8)에 iloader 2.4.3으로 v0.5.0을 설치했습니다. iloader 서명으로 번들 ID에 팀별 접미사가 붙을 수 있습니다. 재설치 시 같은 서명 계정 및 앱 ID를 사용합니다. 서명 계정이나 앱 ID를 바꿀 때는 기존 앱에서 CSV로 목록을 백업해 새 설치에서 복원합니다. 무료 계정의 서명이 만료되면 같은 USB 설치 절차를 반복합니다.

## 7일마다 재설치 (Xcode 실기기 지원 범위)
iOS/iPadOS 17 이상에서 Xcode로 설치한 앱은 아래 절차로 재설치합니다. iPadOS 15/16은 위의 iloader USB 설치 절차를 따릅니다.
무료 Apple ID로 설치한 앱은 7일 뒤에 만료됩니다. 만료 전에 기기를 USB로 연결하고 잠금을 푼 뒤 실행합니다. iPad를 지정하려면 `sh cwv/reinstall.sh <iPad의 UDID>`를 사용합니다.
```
sh cwv/reinstall.sh
```
- 연결된 아이폰을 자동으로 찾아 빌드하고 덮어쓰기 설치합니다. 사이트 목록과 설정은 유지됩니다. 기기가 여러 대면 `sh cwv/reinstall.sh <UDID>`.
- Team은 Xcode Signing에서 한 번 지정하거나 (`project.pbxproj`에 들어가므로 커밋하지 않습니다), 환경변수로 넘깁니다: `DEVELOPMENT_TEAM=<팀 ID> sh cwv/reinstall.sh`. 환경변수 방식은 파일을 바꾸지 않습니다. 쉘 프로필에 `export DEVELOPMENT_TEAM=...`을 두면 평소처럼 `sh cwv/reinstall.sh`만 실행하면 됩니다.
- iPad에 처음 설치할 때는 설정 > 개인정보 보호 및 보안에서 개발자 모드를 켭니다.
- 처음 설치한 기기는 설정 > 일반 > VPN 및 기기 관리에서 개발자 프로필을 신뢰해야 실행됩니다.
- 빌드 중 서명 단계에서 맥이 키체인 접근 허용을 물으면 허용해야 진행됩니다 (화면이 잠겨 있으면 멈춥니다).

### SideStore는 쓰지 않습니다
SideStore(7일 자동 갱신)를 시도했지만 이 프로젝트에서는 설정 중 `Bundle identifier unavailable` 오류로 설치가 막혔습니다. `cwv/make_ipa.sh`는 iloader에서 서명해 설치할 무서명 IPA를 만듭니다.

## 다중 기기 무선 자동 재설치 (macOS LaunchAgent)
iOS/iPadOS 17 이상에서 Xcode로 한 번 Wi-Fi 페어링된 기기들은 Mac이 같은 Wi-Fi에 있을 때 `cwv/auto_reinstall.sh`와 `LaunchAgent`로 7일 만료 전에 자동 재설치할 수 있습니다. (iPadOS 15/16은 위의 iloader USB 절차를 사용합니다.)

1. 견본을 복사해 개인 설정 파일을 만듭니다 (`cwv/auto_reinstall.conf`는 git 제외).
   ```
   cp cwv/auto_reinstall.conf.example cwv/auto_reinstall.conf
   ```
   `DEVELOPMENT_TEAM`과 `device=<별칭> <UDID>` 줄을 채웁니다 (별칭은 영문, 숫자, `-`, `_`, `.`만 사용).
2. 대상 판정과 1대 무선 설치를 먼저 확인합니다.
   ```
   sh cwv/auto_reinstall.sh --dry-run
   sh cwv/auto_reinstall.sh --force --device <별칭>
   ```
   - `xcrun devicectl device info details --device <UDID>`로 유휴 상태(`localNetwork`)의 기기를 깨워 연결을 확인합니다.
   - 설치 후 `CWV.app/embedded.mobileprovision`의 실제 `ExpirationDate`를 읽어, 남은 기간이 `REFRESH_AFTER_DAYS`(기본 5일) 미만이면 로컬 `local.saibi.cwv` 캐시 프로파일만 지우고 1회 재실행해 만료일을 연장합니다.
3. 정상 동작을 확인하면 주기 실행 에이전트(`StartInterval = 3600`, 1시간마다 체크)를 등록합니다.
   ```
   sh cwv/auto_reinstall.sh --install-agent
   launchctl kickstart -k gui/$(id -u)/local.cwv.auto-reinstall   # 즉시 실행 테스트
   ```
   해제하려면 `sh cwv/auto_reinstall.sh --uninstall-agent`.
- **기기 추가**: `cwv/auto_reinstall.conf`에 `device=<새별칭> <UDID>` 한 줄만 추가하면 다음 주기부터 자동 포함됩니다 (재등록 불필요).
- **알림**: 성공 시에는 로그(`build/wri_history.log`, `build/wri_devices/<별칭>.log`)만 남기고, 실패 또는 만료 임박(`expires_at`까지 1.5일 이하)일 때만 macOS 알림을 띄웁니다 (기기별 6시간 쿨다운).
- **자체 검증**: `sh cwv/test_auto_reinstall.sh` (스텁 기반, 실기기 불필요).
