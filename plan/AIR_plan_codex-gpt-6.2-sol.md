# [AIR] iPadOS 15 호환 및 iPad Air 2 설치

## 1. 목표

CWV의 최소 배포 대상을 iOS/iPadOS 15.0으로 낮추고, `saibi air2`(iPad Air 2, iPadOS 15.8.8)에 설치해 실행을 확인한다. 목록과 웹뷰, iPad 분할 화면, 플로팅 버튼의 0.3초 메뉴와 방향 드래그를 기존 사용 흐름으로 검증한다.

- 버전: 0.4.0 -> 0.5.0

## 2. 전체 흐름

1. 15.0에서 사용할 수 있는 API로 목록, 편집, 옵션과 플로팅 버튼을 연결한다. 최신 OS에서 기존 화면 구성과 동작을 확인한다.
2. 자체 검증 및 시뮬레이터를 실행하고, 현행 `cwv/make_ipa.sh`로 iPadOS 15용 무서명 IPA를 만든다.
3. `my_btpad`에서 확인한 iloader USB 경로로 Air 2에 설치한다. `ideviceinstaller`로 설치 버전을 확인하고, iPad에서 앱을 열어 주요 동작을 확인한다.

## 3. 단계별 상세

### 1) 전제 검증 (2026-11-30)

| 확인 항목 | 결과 |
| :--- | :--- |
| 대상 기기와 설치 도구 | `idevice_id`/`ideviceinfo`로 USB의 `Saibi air2`, `iPad5,3`, iPadOS 15.8.8을 확인했다. `ideviceinstaller 1.2.0`으로 이 기기에 ITK가 설치되어 있음을 확인했다. Mac에는 iloader 2.4.3이 있다. |
| 기존 설치 기록 | `../my_btpad/README.md`의 iPadOS 15 USB 설치 절과 `../my_btpad/plan/LEG_plan_codex-gpt-6.2-sol.md`를 확인했다. 같은 Air 2와 iloader에서 ITK 설치가 확인됐다. |
| Xcode 지원 범위 | Xcode 27.2의 iOS/iPadOS 배포 대상 하한은 15.0이고, Xcode의 직접 실기기 지원은 17.0부터다. [Apple Xcode 지원 범위](https://developer.apple.com/xcode/system-requirements/) |
| 현재 CWV의 15.0 빌드 | `87d097e`에서 빌드 명령으로 배포 대상만 15.0으로 지정하면 `ContinuousClock`/`Duration` 및 두 인자 `onChange`의 가용성 오류로 실패했다. |
| 임시 호환 빌드 | 저장소의 임시 복사본에서 단조 시간, 한 인자 `onChange`, 조건부 내비게이션 및 팝오버, 구형 툴바와 버튼 이니셜라이저를 적용했다. Release 빌드가 성공했고, `Info.plist`의 `MinimumOSVersion`과 Mach-O의 `minos`가 모두 15.0이며 아키텍처는 arm64였다. |

### 2) 앱 호환 코드

- `CWV.xcodeproj/project.pbxproj`의 Debug/Release `IPHONEOS_DEPLOYMENT_TARGET`을 15.0으로 설정한다. 목록, 사이트 편집, 옵션은 iOS 16 이상에서 `NavigationStack`, iOS 15에서 `NavigationView`와 `.navigationViewStyle(.stack)`을 사용한다. 화면 본문과 도구 모음을 공유해 iPad 분할 안에 추가 열이 생기지 않게 한다.
- 목록 도구 모음은 iOS 15의 `.navigationBarLeading`/`.navigationBarTrailing`에 대응시키고, 편집/삭제/옵션 아이콘은 `Button`의 `Label`로 표현한다. 삭제 역할과 편집/추가/저장/취소 동작을 검증한다.
- `BrowserView.swift`와 `CWVApp.swift`의 `onChange`는 새 값만 읽으므로 iOS 15의 한 인자 오버로드를 사용한다. 플로팅 메뉴와 빌드 시각 표시의 `presentationCompactAdaptation` 및 `presentationBackground`는 iOS 16.4 이상에 적용하고, 이전 OS에서는 기본 팝오버 적응을 사용한다. 좁은 창에서 메뉴와 빌드 시각을 열고 닫을 수 있는지 확인한다.
- 플로팅 버튼에 `DispatchTime`의 단조 나노초와 취소 가능한 `DispatchWorkItem`을 사용한다. 누른 시점에 300ms 기준으로 예약하고, 놓는 시점에도 동일한 기준으로 판정한다. 8pt 이상 이동하면 예약을 취소하고, 예약은 현재 활성 터치의 시작 시각과 최대 이동량을 확인한 뒤 실행한다. 기존 FAB-R1의 지연 취소 정리와 탭/메뉴/드래그의 단일 실행 조건을 유지한다.
- `test_site.swift`에서 299/300/301ms, 8pt 경계, 드래그 후 원점 복귀를 새 시간 표현으로 검증한다. 시뮬레이터에서 iPhone과 넓은 iPad의 목록 복귀, 플로팅 메뉴, 뒤로/앞으로와 확대, 편집/옵션/분할을 회귀 확인한다.

### 3) IPA 빌드와 USB 설치

- 계획 버전을 `cwv/Version.xcconfig`에 적용한 뒤 `sh cwv/make_ipa.sh`를 실행한다. `build/CWV.ipa`의 `Payload/CWV.app/Info.plist`에서 최소 OS 15.0 및 버전 0.5.0을 확인하고, 실행 파일의 arm64 및 `minos 15.0`도 확인한다. 기본 사이트 파일은 기존 CWV 빌드 절차를 따른다.
- USB로 연결한 Air 2의 기기 이름과 OS를 확인한다. iloader에서 해당 USB 기기를 선택해 `Import IPA`로 설치한다. 세션 재인증이나 처음 개발자 신뢰가 필요하면 기기 소유자가 iloader 또는 iPad 화면에서 직접 승인한다. 로그인 오류가 발생하면 ITK 기록의 캐시 초기화 및 재시도 절차를 참조한다.
- `ideviceinstaller -u <Air 2 UDID> list --user`로 CWV의 실제 설치 번들 ID와 버전을 확인한다. iloader 서명 후 번들 ID에 접미사가 붙을 수 있으므로 기기에서 조회된 ID를 재설치 기준으로 삼는다. 기기 ID, 서명 정보 및 개인 계정은 커밋에 포함하지 않는다.
- iPad에서 CWV를 열어 목록과 버전을 확인한다. 사이트 열기, 0.3초 메뉴, 방향별 드래그, 탭으로 목록 복귀, 사이드바 숨김/복귀, 옵션/사이트 편집, CSV 백업/재가져오기를 검증한다. 설치 목록 확인과 실행/조작 결과를 구현 노트에 각각 기록한다.

## 4. 공통 모듈

- 내비게이션 컨테이너 한 곳에서 OS별 래퍼를 고르고, 세 화면의 폼/목록과 툴바를 재사용한다.
- 기존 `fabRelease`와 `fabAction`을 재사용한다. 메뉴 예약과 최종 입력 판정은 같은 300ms 기준을 사용한다.
- `WebView`, `SiteStore`, CSV 포맷, 기존 실기기 재설치 스크립트를 재사용한다. iPadOS 15의 iloader USB 설치 절차를 `cwv/README.md`에 추가한다.

## 5. 구현 구조

- 빌드 및 문서: `cwv/CWV.xcodeproj/project.pbxproj`, `cwv/Version.xcconfig`, `cwv/README.md`. IPA 포장에는 기존 `cwv/make_ipa.sh` 사용.
- 화면 및 입력: `SiteListView.swift`, `SettingsView.swift`, `BrowserView.swift`, `CWVApp.swift`, 공용 내비게이션 래퍼.
- 자체 검증: `Site.swift`, `cwv/test_site.swift`. 배포 대상별로 동일 소스를 빌드한다.

## 6. 결정 사항

- **AIR-Q1** [확정] 공용 앱의 배포 대상을 15.0으로 설정해 Air 2와 최신 기기에 같은 소스와 저장 형식을 사용한다. Air 2에는 ITK에서 검증한 iloader USB 경로를 사용한다.

## 7. 마일스톤

| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| AIR-M1 | 앱 API 호환 및 회귀 검증 | `test_site: OK`, 15.0 대상 빌드 및 최신 iPhone/iPad 시뮬레이터에서 목록/메뉴/입력 흐름 확인 |
| AIR-M2 | IPA 포장 및 Air 2 설치 | IPA에서 최소 OS 15.0, arm64, 앱 버전 0.5.0 확인. iloader USB 설치 후 기기 앱 목록에서 CWV 0.5.0 확인 |
| AIR-M3 | Air 2 실행 검증 | iPadOS 15.8.8에서 앱 실행과 웹/목록/플로팅 버튼/사이드바 및 설정/CSV 검증 결과 기록 |

- Air 2에서 v0.5.0 설치와 CWV 실행 프로세스를 확인했다. 2026-11-30 사용자가 실기기에서 목록, 웹 화면, 플로팅 메뉴가 정상 동작함을 확인했다. 검증 범위는 구현 노트에 기록했다.
