# [FBT] 구현 노트

- 계획: plan/FBT_plan_agy-gemini-4-neon-medium.md
- 구현 커밋: b088806 (리뷰 반영 커밋은 review/FBT_refine_*.md)

## 아키텍처
| 파일 | 변경 |
| :--- | :--- |
| `cwv/CWV/Site.swift` | 감도를 cm 연속값에서 단계(1~5)로 교체: `joystickLevelKey`, `joystickLevelCm`, `clampJoystickLevel`, `joystickCm(forLevel:)`. `joystickDistance`/`fabMoveDistance`는 `level:`을 받는다. `fabRelease`는 탭 = `.menu`, 0.2초 이상 = `.list` |
| `cwv/CWV/BrowserView.swift` | 길게 누르기 예약(`longPressWork`)이 0.2초에 `longPressToList()`(햅틱 + 목록)를 실행하고 `triggeredLongPress`로 뒤이은 입력을 막는다. 탭은 메뉴를 연다. VoiceOver 기본 동작/이름 교체 |
| `cwv/CWV/SettingsView.swift` | 5단계 눈금 슬라이더, "N단계 (0.00cm)" 표시, "기본값으로 (3단계)" |

```
설정 슬라이더 -> @AppStorage("joystickLevel") -> BrowserView: 단계 -> cm -> pt (조이스틱 거리, 모서리 이동 = 5배, 여백)
터치 시작 -> 0.2초 예약 -> (8pt 미만 유지) 목록 / (먼저 뗌) 메뉴 / (8pt 이상 이동) 예약 취소, 조이스틱 판정
```

## 핵심 설계 결정
- 예전 cm 상수와 보정(`joystickCmKey`, `clampJoystickCm` 등)은 지웠다 - 쓰는 곳이 없어졌고, 예전 키를 읽지 않기로 했다 (FBT-Q3).
- `joystickDistance`/`fabMoveDistance`는 오버로드를 더하지 않고 인자를 `cm:`에서 `level:`로 바꿨다 - 호출부가 모두 단계만 알면 되고, 범위 밖 값이 들어올 길이 하나로 줄어든다.
- 예약이 실행되기 전에 0.2초를 넘겨 손을 떼는 경우(메인 스레드 지연)도 `fabRelease`가 `.list`를 돌려주므로 같은 `longPressToList()`로 처리한다.

## 진행 기록
- FBT-M1: 단계 보정/환산과 반전된 판정을 구현했다. 단계별 iPhone/iPad pt 값, 5배 관계, 여백, 0.2초(199,999,999ns / 200,000,000ns)와 8pt 경계를 `test_site`로 확인했다.
- FBT-M2: 화면 동작을 구현하고 시뮬레이터 빌드와 UI 테스트로 확인했다 (아래 검증 결과).
- 버전: 구현 직전 0.7.1을 확인하고 계획대로 0.8.0으로 올렸다.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| 거리 함수 | `joystickDistance(isPad:cm:)` 등을 그대로 재사용하거나 단계를 받는 호출 제공 | `cm:` 인자를 `level:`로 교체 | cm를 직접 넘기는 호출부가 없어져 두 형태를 유지할 이유가 없다 |
| 슬라이더 접근성 값 | 언급 없음 | `accessibilityValue`로 "3단계 (0.45cm)" | 기본 슬라이더는 단계 대신 퍼센트로 읽힌다 |
| 취소된 터치 정리 | 예약과 터치 상태 정리 | `FabPress.released` 표시를 추가해 다음 입력이 이전 상태를 이어받지 않게 함 | 정리가 다음 메인 큐로 미뤄져 그 사이 새 터치가 오면 상태가 남을 수 있었다 (FBT-R1) |
| FBT-M3 실기기 확인 | 기본 감도 체감과 조작 확인 | 하지 않음 | 체감 감도는 사용자가 실기기에서 판단해야 한다 |

## 검증 결과
- `build/test_site` OK, 시뮬레이터 Debug 빌드 성공 (빌드된 앱 버전 0.8.0).
- UI 테스트: 같은 Swift 소스를 로컬 페이지와 별도 앱 ID로 빌드한 임시 XCTest 프로젝트(`build/fbt-ui`, 커밋하지 않음). iOS 17.2의 iPhone 15 Pro와 iPad Pro 11형.
  - 탭 -> 메뉴, 0.5초 누르기 -> 목록. 길게 누른 뒤 60pt 끌어도 글자 크기가 바뀌지 않음.
  - 6초 누르는 동안 찍은 화면이 이미 목록이었다 (손을 떼기 전에 이동, iPhone).
  - 1~5단계에서 여백이 max(16pt, 단계 거리)와 같고, 거리 - 3pt는 동작하지 않고 + 3pt는 동작. 예전 `joystickCm` 값 1.0을 넣어도 3단계로 시작.
  - iPad에서 사이트를 열어 둔 채 단계를 바꾸면 같은 화면의 여백과 끌기 판정에 바로 반영 (리뷰 반영 때 추가, FBT-R2).
  - 뒤로 가기 끌기와 모서리 이동. iPad는 목록을 숨긴 상태(좌/우)에서 길게 눌러 목록 표시와 선택 해제.
  - 단계 테스트의 첫 실행은 두 기기 모두 실패했다. 녹화로 앱은 정상임을 확인했고, 1.2초 말풍선을 1초 간격으로 확인하던 테스트를 즉시 확인으로 고친 뒤 통과했다.
- 확인하지 못한 것: 실기기 감도와 햅틱(시뮬레이터는 햅틱이 없음), 실제 VoiceOver 조작, 시스템에 의한 터치 취소, 좁은 iPad 창, iOS 15와 27.

## 남은 한계
- 0.2초는 짧아서 천천히 누른 탭이 목록 이동으로 판정될 수 있다. 실기기에서 불편하면 `fabLongPressDelayNanoseconds`를 늘린다.
