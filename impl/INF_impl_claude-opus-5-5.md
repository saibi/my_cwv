# [INF] 구현 노트

- 계획: plan/INF_plan_claude-opus-5-5.md
- 구현 커밋: 1392bea (리뷰 반영 커밋은 review/INF_refine_*.md)

## 아키텍처
| 파일 | 변경 |
| :--- | :--- |
| `cwv/CWV/SiteListView.swift` | toolbar: 왼쪽 `ToolbarItem`에 `...` 메뉴, 오른쪽 그룹에 [iPad 목록 숨기기] `EditButton` `+`. 메뉴는 CSV 백업/복원, 초기화, 맨 아래 "설정". 빈 목록 안내 문구 "왼쪽 위 ..." |
| `cwv/CWV/SettingsView.swift` | 제목 "설정", 맨 아래 `Section("정보")` > `NavigationLink("오픈소스 라이선스")` > `LicenseView`(ScrollView + 선택 가능한 Text) |
| `cwv/CWV/Site.swift` | `licenseNotice(_:)`: 안내 한 줄 + LICENSE 본문(문단 안 줄바꿈은 공백으로), 파일이 없으면 대체 문구 |
| `cwv/CWV.xcodeproj/project.pbxproj` | 셸 빌드 단계 "Copy LICENSE": `$(SRCROOT)/../LICENSE` -> 번들 `LICENSE.txt` (`Stamp build time` 다음) |

데이터 흐름: 저장소 `LICENSE` -(빌드 단계 cp)-> `CWV.app/LICENSE.txt` -(`Bundle.main.url`)-> `licenseNotice` -> `LicenseView`.

## 핵심 설계 결정
- 라이선스 원본은 저장소 루트 `LICENSE` 하나 (INF-Q2) - 빌드 단계에 `inputPaths`/`outputPaths`를 적어 LICENSE가 바뀌면 다시 복사된다.
- `licenseNotice`를 SwiftUI 밖 `Site.swift`에 둠 - `test_site.swift`(Site.swift, SiteStore.swift만 컴파일)로 검증하려고.
- LICENSE의 80자 하드 줄바꿈을 문단 안에서 합침 - 그대로 보이면 화면 폭에서 한 줄이 두 줄로 어색하게 끊겼다 (시뮬레이터 스크린샷으로 확인).

## 진행 기록
- INF-M1: 상단 버튼 순서/메뉴 순서/"설정" 이름/빈 목록 문구. 시뮬레이터(iPhone 15 Pro) 스크린샷으로 `(...)` 왼쪽, `편집 +` 오른쪽 확인. 메뉴 펼친 모습은 GUI Simulator 앱이 없어 코드로만 확인.
- INF-M2: 설정 제목/정보 구역/라이선스 화면. 확인용 임시 코드(환경변수로 시트를 바로 띄움, 커밋 전 제거)로 스크린샷 확인. 빌드 산출물 `LICENSE.txt`와 저장소 `LICENSE`가 `cmp`로 같음.
- INF-M3: 버전 0.6.0 -> 0.7.0(목록 제목 옆 `v0.7.0` 스크린샷 확인), `cwv/README.md`의 "옵션" 표기를 "설정"으로, 정보 구역 설명 추가.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| 고지문 줄바꿈 | LICENSE 전문을 그대로 보임 | 문단 안 줄바꿈을 공백으로 합쳐 보임 | LICENSE가 80자마다 줄을 바꿔 두어 휴대폰 폭에서 줄이 들쭉날쭉 끊겼다. 원본 파일은 그대로 두고 표시할 때만 합친다 |
| 고지문 함수 위치 | `SettingsView.swift`의 `LicenseView` | `Site.swift`의 `licenseNotice` + `test_site.swift` 검증 | 줄바꿈 합치기가 논리가 되어 자체 검증 대상이 됐고, 테스트 빌드는 Site.swift만 포함한다 |

## 검증 결과
- `build/test_site` OK (licenseNotice: 줄 합치기, CRLF, 파일 없음 대체 문구, 실제 LICENSE 전문 단어 보존(INF-R2)).
- 시뮬레이터 Debug 빌드 성공, `CWV.app/LICENSE.txt` == `LICENSE` (`cmp`).
- 스크린샷: 목록 상단 버튼 순서와 `v0.7.0`, 설정 화면(제목 "설정", 맨 아래 "정보 > 오픈소스 라이선스"), 라이선스 화면.
- 확인하지 못한 것: `...` 메뉴를 펼친 모습(시뮬레이터 GUI 앱이 이 Mac에 없어 탭 불가, 코드 순서로만 확인), iPad 분할 화면의 [숨기기] [편집] + 배치, 실기기, iOS 15(iPad Air 2).

## 남은 한계
- 실기기에서 확인할 것 (INF-R1): `...` 메뉴를 펼친 순서, 메뉴 -> 설정 -> 정보 -> 오픈소스 라이선스 -> 뒤로 -> 완료 탭 경로, iPad 최소 목록 너비 240pt에서 [숨기기] [편집] + 배치.
- 나중에 외부 라이브러리를 넣으면 `licenseNotice`의 안내 문구와 고지 내용을 함께 바꿔야 한다.
