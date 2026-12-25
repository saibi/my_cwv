# [FBP] 구현 노트

- 계획: plan/FBP_plan_agy-gemini-4-neon-medium.md
- 구현 커밋: 7e5a3b8 (브랜치 기준. 병합 뒤에는 `git log --grep '(FBP)' main`으로 찾는다. 리뷰 반영은 review/FBP_refine_*.md)

## 아키텍처
| 파일 | 역할 |
| :--- | :--- |
| `cwv/CWV/Site.swift` | 길게 누름 시간 5단계 상수/보정/환산(`fabLongPressLevelKey`, `clampFabLongPressLevel`, `fabLongPressSeconds`, `fabLongPressDelayNanoseconds(forLevel:)`), 누름 동작 프리셋(`FabPressMode`, `fabPressModeKey`), `fabRelease` 확장 |
| `cwv/CWV/SettingsView.swift` | "조이스틱" 섹션에 길게 누름 시간 5단계 슬라이더, 누름 동작 프리셋 `Picker`, 통합 기본값 복원 버튼 추가 |
| `cwv/CWV/BrowserView.swift` | `@AppStorage`로 길게 누름 시간/동작 모드 연동, 타이머 발동과 `endPress`에서 설정된 동작 실행, VoiceOver 접근성 라벨/액션 동기화 |
| `cwv/test_site.swift` | 길게 누름 시간 보정/환산/단조 증가 및 `FabPressMode`별 `fabRelease` 경계값 테스트 |

데이터 흐름:
```
SettingsView (@AppStorage: joystickLevel, fabLongPressLevel, fabPressMode)
   -> UserDefaults (기기별 저장, CSV 백업 제외)
   -> BrowserView (@AppStorage로 즉시 반영)
      |- updatePress: fabLongPressDelayNanoseconds(forLevel:)로 타이머 예약 -> mode.longPressRelease 실행 + 햅틱
      |- endPress: fabRelease(maxDisplacement:heldForNanoseconds:delayNanoseconds:mode:) -> .menu / .list / .drag
      |- VoiceOver: mode.tapRelease / mode.longPressRelease에 맞춰 기본/보조 액션 연결
```

## 핵심 설계 결정
- **5단계 균등 간격(0.10~0.30초)과 2가지 프리셋 구조**: 기존 5단계 조이스틱 감도(`joystickLevel`)와 일관된 `clamp`/`forLevel` 순수 함수 패턴을 쓰고, `FabPressMode`는 메뉴와 목록을 항상 짝지어 둘 다 같은 동작이 되거나 접근 불가해지는 상태를 방지한다.
- **기존 `fabRelease` 기본 인자 유지**: `delayNanoseconds`와 `mode`에 기본값을 두어 기존 동작(0.20초, 탭=메뉴/길게=목록)과 호출 호환성을 유지한다.

## 진행 기록
- FBP-M1: `cwv/CWV/Site.swift`에 길게 누름 시간 5단계(`0.10~0.30초`, 기본 3단계 `0.20초`) 보정/환산 함수와 `FabPressMode` 프리셋, `fabRelease` 확장을 구현하고 `cwv/test_site.swift` 단위 테스트 추가 후 `build/test_site` 통과 확인 (`test_site: OK`).
- FBP-M2: `cwv/CWV/SettingsView.swift` 조이스틱 섹션에 길게 누름 시간 5단계 슬라이더, 누름 동작 `Picker`, 통합 기본값 버튼을 추가하고 `cwv/CWV/BrowserView.swift`에 `@AppStorage` 연동, 길게 누름/탭 동작 분기, VoiceOver 접근성 동기화를 구현. `xcodebuild` 시뮬레이터 빌드 성공 (`** BUILD SUCCEEDED **`).
- 마무리: `cwv/Version.xcconfig` 버전 `0.8.0 -> 0.9.0` 반영, `cwv/README.md` 및 `plan/README.md` 갱신.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| 없음 | 계획대로 구현 | 계획대로 구현 | 모든 결정 사항(`FBP-Q1`, `FBP-Q2`)과 구현 구조가 변경 없이 적용됨 |

## 검증 결과
- 단위 테스트: `swiftc -parse-as-library cwv/CWV/Site.swift cwv/CWV/SiteStore.swift cwv/test_site.swift -o build/test_site && build/test_site` -> 통과 (`test_site: OK`).
- 시뮬레이터 빌드: `xcodebuild -project cwv/CWV.xcodeproj -scheme CWV -sdk iphonesimulator -configuration Debug -derivedDataPath build/sim CODE_SIGNING_ALLOWED=NO build` -> 성공 (`** BUILD SUCCEEDED **`).
- 미확인 (UI/실기기 수동 확인 필요, `FBP-R3` 반영):
  - `FBP-M2` 런타임 UI 동작: iPad 분할 화면에서 사이트를 연 상태로 설정 변경 시 즉시 반영, 두 프리셋의 VoiceOver 기본/보조 액션 이름 및 실행 결과, 길게 눌러 메뉴를 연 뒤 이동/손 떼기 무시, 통합 기본값 복원 후 버튼 비활성화 상태.
  - `FBP-M3` 실기기 체감 확인: 길게 누름 시간 단계별 체감 차이 및 누름 동작 교체.

## 남은 한계
- 자동화 UI 테스트가 없어 `FBP-M2`의 런타임 UI/VoiceOver 동작과 `FBP-M3`의 실기기 체감은 실기기 또는 시뮬레이터 수동 확인이 필요하다.
