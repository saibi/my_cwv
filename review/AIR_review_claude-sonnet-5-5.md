# [AIR] 교차리뷰 (Claude)

## 요약

코드 변경 자체는 계획의 "앱 호환 코드" 절과 대체로 맞습니다. 배포 대상 15.0, `CompatNavigation`, 한 인자 `onChange`, 16.4 분기, `DispatchWorkItem` 기반 예약이 모두 있습니다. 계획에 없는 로직 변경은 보이지 않고, 버전도 0.4.0에서 0.5.0으로 올렸습니다.

문제는 검증입니다. AIR-M1의 시뮬레이터 UI 확인과 AIR-M3 전체가 기록되어 있지 않습니다. 자체 검증(`test_site`)은 시간 상수 판정 함수만 다루고, 이번 변경의 위험 지점(내비게이션 분기, 팝오버 폴백, 예약 작업)은 다루지 않습니다. 또 iloader 재서명이 Keychain 백업 복원에 주는 영향도 검증하지 않았습니다.

| 계획 항목 | 상태 | 비고 |
| :--- | :--- | :--- |
| 배포 대상 15.0 (pbxproj Debug/Release) | 완료 | `project.pbxproj` diff에서 확인 |
| `NavigationStack`/`NavigationView` 분기, 3개 화면 공유 | 완료 | `CompatNavigation.swift`, 목록/편집/옵션 적용 |
| 툴바 `.navigationBarLeading`/`.navigationBarTrailing`, 버튼 `Label` 이니셜라이저 | 완료 | `SiteListView.swift` |
| 한 인자 `onChange` (`BrowserView`, `CWVApp`) | 완료 | |
| 16.4 미만 팝오버 폴백 (메뉴, 빌드 시각) | 완료 | 좁은 창 동작은 미확인 (AIR-R3) |
| `DispatchTime`/`DispatchWorkItem` 예약, 8pt 취소, 시작 시각 확인 | 완료 | `BrowserView.swift:77-127` |
| `test_site` 299/300/301ms, 8pt, 원점 복귀 | 완료 | 순수 함수 판정만 검증 (AIR-R5) |
| 버전 0.5.0 | 완료 | `Version.xcconfig` |
| README iloader USB 절차 | 부분 | 기존 문구와 충돌 (AIR-R4) |
| AIR-M1 시뮬레이터 iPhone/iPad 흐름 확인 | 미기록 | 빌드 성공만 기록 (AIR-R1) |
| AIR-M2 IPA 15.0/arm64/0.5.0, 설치 목록 확인 | 노트상 완료 | 이 환경에서는 재현하지 못했습니다 |
| AIR-M3 Air 2 실행 검증 | 미완료 | 노트와 `plan/README.md`에 명시됨 |

## 지적사항

### AIR-R1
- **분류**: 확실한 문제
- **심각도**: 중간
- **위치**: `impl/AIR_impl_codex-gpt-6.2-sol.md:17,27,30`, `plan/AIR_plan_codex-gpt-6.2-sol.md:62-64`
- **내용**:
  - AIR-M1의 완료 기준은 "최신 iPhone/iPad 시뮬레이터에서 목록/메뉴/입력 흐름 확인"입니다. 구현 노트에는 `test_site: OK`와 시뮬레이터 "빌드 성공"만 있고, 목록 복귀, 플로팅 메뉴, 편집/옵션/분할 같은 회귀 확인 기록이 없습니다.
  - 이번 변경은 `NavigationStack`을 조건부 래퍼로 바꾸고 팝오버와 예약 로직을 교체했습니다. 이전 OS 회귀는 빌드로 잡을 수 없습니다.
  - "계획 대비 변경"에는 "버전만 계획대로"라고 적혀 있습니다. 그러나 AIR-M3 미완료와 계획 3)의 "설치 확인과 실행/조작 결과를 각각 기록" 중 실행 쪽이 빠진 것은 계획과 다른 점입니다. 이것도 적어야 합니다.
- **제안**:
  - 시뮬레이터에서 실제로 확인한 항목을 노트에 항목별로 적습니다. 해보지 않았다면 "미확인"으로 적고, AIR-M1을 완료로 표기하지 않습니다.
  - "계획 대비 변경"에 M3 이월을 명시합니다.
  - 계획서 끝(`:66`)의 결과 문장은 구현 결과이므로, 변경 기록을 남기거나 구현 노트로 옮깁니다.

### AIR-R2
- **분류**: 결정 필요
- **심각도**: 중간
- **위치**: `cwv/README.md` 새 "iPadOS 15 USB 설치" 절, `cwv/CWV/Backup.swift:9-26`
- **내용**:
  - Keychain 백업은 `kSecAttrAccessGroup` 없이 service 이름만 씁니다. 기본 접근 그룹은 `<팀ID>.<번들ID>`이므로 서명 주체가 바뀌면 복원되지 않습니다. 이 한계는 PRS 계획에도 이미 적혀 있습니다.
  - Air 2는 iloader로 재서명하고, README도 번들 ID에 팀별 접미사가 붙을 수 있다고 인정합니다.
  - 무료 계정은 7일마다 다시 설치해야 합니다. 이때 계정이나 App ID가 달라지면 삭제 후 재설치에서 사용자가 추가한 사이트와 글자 크기가 조용히 사라집니다. `ContentView` 쪽 복원은 실패해도 아무 안내가 없습니다.
  - README는 "같은 서명 계정 및 앱 ID를 사용"하라고만 하고 유실 가능성은 알리지 않습니다. AIR-M3의 "CSV 백업/재가져오기"는 이 흐름을 확인하는 수단이지만 아직 실행 전입니다.
- **제안**:
  1. README에 "재설치 전에 CSV로 백업하세요"를 한 줄 추가합니다. 코드는 바꾸지 않습니다. (추천: 비용이 가장 작고 실제 위험을 막습니다.)
  2. 앱 삭제 후 재설치로 Keychain 복원이 되는지 Air 2에서 한 번 확인하고, 결과를 노트에 기록합니다.
  3. 아무 조치도 하지 않습니다.

### AIR-R3
- **분류**: 결정 필요
- **심각도**: 중간
- **위치**: `cwv/CWV/BrowserView.swift:232-238`, `cwv/CWV/SiteListView.swift:188-198`
- **내용**:
  - `presentationCompactAdaptation(.popover)`가 없으면(16.4 미만) compact 폭의 팝오버는 시트로 바뀝니다.
  - Air 2(iPadOS 15)는 Split View와 Slide Over를 지원하므로, 좁은 창에서 플로팅 메뉴가 버튼 옆 말풍선이 아니라 하단 시트로 열립니다. 빌드 시각 표시도 마찬가지입니다.
  - 메뉴가 열리는 순간 손가락이 아직 눌려 있어 터치가 취소됩니다. 이 경로는 코드상 `active` 감시로 정리되지만, iOS 15에서 실제로 확인하지 않았습니다.
  - 계획은 "좁은 창에서 열고 닫을 수 있는지 확인한다"고 했지만 기록이 없습니다.
- **제안**:
  1. 이 동작을 수용합니다. 시트로 열려도 닫을 수 있는지만 Air 2 Split View에서 확인하고 노트에 적습니다. (추천: 사용 빈도가 낮고 추가 코드가 없습니다.)
  2. 16.4 미만에서는 `UIPopoverPresentationControllerDelegate`를 쓰는 별도 호스팅으로 팝오버를 강제합니다. 코드가 늘어납니다.
  3. 15용 메뉴는 `Menu`로 대체합니다. 다만 길게 누르는 제스처와 맞지 않습니다.

### AIR-R4
- **분류**: 확실한 문제
- **심각도**: 낮음
- **위치**: `cwv/README.md` 7일 재설치 절 제목과 "SideStore는 쓰지 않습니다" 절(`:45-57`), `cwv/make_ipa.sh:2`
- **내용**:
  - 새 README 절은 iloader를 정식 경로로 소개합니다. 그런데 `:57`은 여전히 `make_ipa.sh`(무서명 IPA)를 "다른 도구로 설치할 때를 위해 남겨 둡니다"라고 하고, `:45` 아래에는 "iPad도 같은 방법입니다: `sh cwv/reinstall.sh <iPad의 UDID>`"가 남아 있습니다.
  - 제목은 "(Xcode 실기기 지원 범위)"로 바꿨지만, 이 절의 iPad 문장은 Air 2에서는 동작하지 않습니다. `make_ipa.sh`가 있는 이유가 이제는 "iloader 설치용"이라는 점과도 어긋납니다.
  - 구현 노트는 Xcode 27.2가 실기기 15를 지원하지 않는다고 적었습니다. 그런데 이 문서를 읽는 사람이 iPad는 `reinstall.sh`로 된다고 오해할 수 있습니다.
- **제안**:
  - `:46` 문장을 "iPadOS 17 이상 iPad는 같은 방법입니다. iPadOS 15/16은 위 iloader 절을 따릅니다."로 고칩니다.
  - `:57`의 `make_ipa.sh` 설명을 "iloader 등 다른 도구로 서명해 설치할 때 씁니다."로 고칩니다.

### AIR-R5
- **분류**: 확실한 문제
- **심각도**: 낮음
- **위치**: `cwv/test_site.swift:457-462`, `AGENTS.md` 코드 원칙, 계획 5절
- **내용**:
  - 계획 5절은 "배포 대상별로 동일 소스를 빌드한다"고 했지만, `test_site`는 호스트 macOS용 `swiftc`로 `Site.swift`와 `SiteStore.swift`만 빌드합니다. 이번에 바뀐 `fabRelease` 시그니처의 경계값(299/300/301ms, 8pt)만 검증합니다.
  - 이번 변경에서 위험한 부분은 검증되지 않습니다.
    - `DispatchWorkItem` 예약과 `active`/`press.start` 가드
    - 예약 발사 시각(`start + 300ms`)과 놓기 판정(`>= 300ms`)이 같은 기준인지
    - `CompatNavigation` 분기
  - 따라서 노트의 "`test_site: OK`가 299/300/301ms 경계를 포함한다"는 서술은 정확하지만, 마일스톤 완료 근거로는 부족합니다.
- **제안**:
  - 시간 판정과 상수(`fabMenuDelayNanoseconds`)는 순수 함수로 이미 분리되어 있으니, 예약 deadline 계산을 작은 순수 함수로 빼서 테스트하면 좋습니다. 예를 들어 `fabMenuDeadline(start:) == start + fabMenuDelayNanoseconds`를 검증합니다.
  - 나머지는 시뮬레이터나 실기기 확인으로 남기고, 노트에 "자동화되지 않음"이라고 적습니다.

### AIR-R6
- **분류**: 결정 필요
- **심각도**: 낮음
- **위치**: `cwv/CWV/WebView.swift:50`
- **내용**:
  - 사용자 에이전트가 `Version/18.0 Mobile/15E148 Safari/604.1`로 고정되어 있습니다. iPadOS 15.8의 WebKit이 Safari 18이라고 주장하게 됩니다.
  - Cloudflare나 기능 감지 코드는 최신 문법을 기대하고 이를 신뢰할 수 있습니다. 그러면 iPadOS 15에서 지원하지 않는 JS와 CSS를 받아 일부 사이트가 깨지거나 스크립트 오류가 날 수 있습니다.
  - 이번 계획의 범위에는 없었지만 Air 2에서 처음 드러나는 위험입니다.
- **제안**:
  1. Air 2 실행 검증(AIR-M3)에서 각 사이트가 정상인지 먼저 봅니다. 문제가 보일 때만 고칩니다. (추천)
  2. 시스템 버전으로 `Version/<major>.<minor>`를 만들어 쓰도록 바꿉니다.
  3. 현행 유지합니다.

## 확인하지 못한 것

- iloader 설치, `ideviceinstaller` 목록, IPA의 `MinimumOSVersion`, Mach-O `minos`, arm64 같은 AIR-M2의 기기와 빌드 산출물 항목. 이 환경은 읽기 전용 스냅샷이라 재현하지 못했고, 구현 노트의 서술을 그대로 받아들였습니다.
- iPadOS 15.8.8 실제 실행 결과. AIR-M3 전체이며, 플로팅 버튼 제스처와 팝오버 동작, `NavigationView` 레이아웃을 포함합니다.
- `test_site`와 `xcodebuild` 재실행. 읽기 도구만 쓸 수 있어 실행하지 못했습니다.
- `ignoresViewportScaleLimits`, `UIWindowScene.keyWindow` 같은 나머지 API가 15.0에서 모두 쓸 수 있는지. 노트의 "15.0 빌드 성공"을 믿었고, 코드만 보고 최소 지원 버전을 확정하지는 못했습니다.
- `default_page.csv`가 IPA에 어떻게 들어가는지. `make_ipa.sh`는 diff에서 주석 한 줄만 바뀌었습니다.
