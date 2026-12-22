# [FBT] 플로팅 버튼 감도 5단계 설정 및 탭/길게 누르기 교체

> **변경 기록**
> - 2026-12-22 claude-opus-5-6: 구현 완료 반영 (거리 함수는 단계 인자로 교체, FBT-M3은 실기기 확인 전)
> - 2026-12-22 claude-opus-5-6: FBT-M3 실기기 확인 완료

## 1. 목표
- 플로팅 버튼의 상하좌우 조이스틱 감도를 지금(기본 0.3cm)보다 약간 무디게 조정해 새 기본값으로 삼고, 설정 화면에서 상황에 맞게 5단계(1=민감 ~ 5=둔감, 중간값 3=기본값)로 간편하게 바꿀 수 있게 한다.
- 플로팅 버튼의 탭과 길게 누르기 동작을 서로 바꾼다: 한 번 탭하면 플로팅 메뉴를 열고, 길게 누르면 사이트 목록으로 이동한다.
- 범위 밖: 방향별 개별 감도, 탭 판정 거리(8pt) 조절, 모서리 이동 배율(조이스틱 거리의 5배) 변경, CSV 백업에 감도 포함 (기기별 설정 유지).
- 버전: 0.7.1 -> 0.8.0 (기존 기능 개선)

## 2. 전체 흐름

### 감도 5단계 설정
```
설정 화면 "조이스틱" 섹션: 5단계 선택 (1=민감 ... 3=보통(기본) ... 5=둔감)
   -> @AppStorage("joystickLevel") (기기별 저장, 1~5 정수, 기본 3)
BrowserView: 단계 -> cm 환산 -> joystickDistance(isPad:cm:), fabMoveDistance(isPad:cm:), fabMargin(joystick:)
```

### 플로팅 버튼 입력 판정 (탭/길게 누르기 교체)
| 입력 | 동작 |
| :--- | :--- |
| 최대 이동량 8pt 미만, 0.2초 전에 손을 뗌 (탭) | 플로팅 메뉴 열기 |
| 최대 이동량 8pt 미만으로 0.2초 유지 (길게 누르기) | 손을 떼기 전에 즉시 사이트 목록으로 이동 + 햅틱 피드백 (iPad 분할 화면은 목록 표시 및 사이트 선택 해제) |
| 길게 누르기 발동 전에 최대 이동량이 8pt 이상 | 손을 뗄 때 기존 조이스틱 판정 적용 (방향별 동작 또는 모서리 이동) |
| 터치가 취소됨 | 대기 중인 길게 누르기 예약과 이번 터치 상태를 정리 |

## 3. 단계별 상세

### 1) 5단계 감도 모델과 거리 계산 (`Site.swift`)
- 5단계 정수(1~5, 기본값 3)를 거리(cm) 테이블로 매핑한다 (`FBT-Q1` 확정).
  - 단계별 값: 1단계 0.25cm, 2단계 0.35cm, 3단계(기본) 0.45cm, 4단계 0.55cm, 5단계 0.65cm.
  - iPhone(60pt/cm) 기준: 15pt / 21pt / 27pt / 33pt / 39pt (모서리 이동 5배: 75 ~ 195pt).
  - iPad(52pt/cm) 기준: 13pt / 18pt / 23pt / 29pt / 34pt (모서리 이동 5배: 65 ~ 169pt).
  - 모든 단계가 탭 판정(`fabTapSlop = 8.0pt`)보다 크며, 5단계에서도 `fabMargin(joystick:)`이 39pt/34pt로 화면 가장자리를 과도하게 차지하지 않는다.
- 순수 함수:
  - `clampJoystickLevel(_ level: Int) -> Int`: 1...5 범위로 보정.
  - `joystickCm(forLevel level: Int) -> Double`: 보정된 단계의 cm 값 반환.
  - 기존 `joystickDistance(isPad:cm:)`, `fabMoveDistance(isPad:cm:)`, `fabMargin(joystick:)`은 그대로 재사용하고, 기본 인자 `defaultJoystickCm`을 3단계 값으로 맞춘다 (또는 단계를 직접 받는 오버로드/호출을 제공). -> 구현: `cm:` 인자를 `level:`로 교체.
- 저장 방식(`FBT-Q3` 확정):
  - `@AppStorage("joystickLevel")` (1~5 정수, 기본 3, 기기별 저장, CSV 백업 제외). 기존 `joystickCm` 키는 사용하지 않고 모든 기기가 새 기본값(3단계, 0.45cm)으로 시작한다.

### 2) 설정 화면 UI (`SettingsView.swift`)
- 기존 "조이스틱" 섹션의 0.20~1.00cm 연속 슬라이더(17단계)를 5단계 눈금 슬라이더(`Slider`, `in: 1...5, step: 1`)로 교체한다 (`FBT-Q2` 확정).
  - 상단에 "감도" 라벨과 현재 단계/거리(예: "3단계 (0.45cm)"), 슬라이더 양쪽에 기존처럼 "민감" / "둔감" 라벨, 하단에 "기본값으로 (3단계)" 버튼(3단계이면 비활성)을 둔다.
- 푸터 문구는 기존 의미를 유지해 감도(최소 이동 거리)와 모서리 이동(5배), 기기별 저장을 안내한다.
- 확인한 사실(2026-12-22): 기존 `SettingsView.swift`가 동일한 `Slider(value:in:step:label:minimumValueLabel:maximumValueLabel:)`를 사용 중이므로 iOS 15+(iPad Air 2 호환 포함)에서 그대로 동작한다.

### 3) 플로팅 버튼 탭/길게 누르기 교체 (`Site.swift`, `BrowserView.swift`)
- `Site.swift`:
  - `fabLongPressDelayNanoseconds: UInt64 = 200_000_000` (0.2초, `FBT-Q4` 확정. 기존 0.3초 `fabMenuDelayNanoseconds`를 대체).
  - `fabRelease(maxDisplacement:heldForNanoseconds:) -> FabRelease`:
    - `fabIsTap`이 거짓이면 `.drag`.
    - 참이면 `heldForNanoseconds >= fabLongPressDelayNanoseconds ? .list : .menu` (기존 `.menu`와 `.list`를 서로 교체).
- `BrowserView.swift`:
  - `FabPress` 상태의 `openedMenu`를 `triggeredLongPress` 등으로 의미에 맞게 바꾼다.
  - 길게 누르기 예약(`DispatchWorkItem`, 0.2초):
    - 0.2초 유지 시 손을 떼기 전에 즉시 목록 복귀(`(onListTap ?? onClose)()`) 실행 + 햅틱 피드백 (`FBT-Q4` 확정).
    - 즉시 실행 시 `triggeredLongPress = true`로 표시해 `onEnded`에서 중복 실행하지 않고, 진행 중인 드래그/말풍선도 종료한다.
  - 짧게 탭 후 `onEnded`: `fabRelease`가 `.menu`를 반환하면 `showMenu = true`로 팝오버 메뉴를 연다.
  - VoiceOver 접근성도 바뀐 기본 동작에 맞춘다:
    - `.accessibilityLabel("플로팅 메뉴")`, 기본 `.accessibilityAction`은 `showMenu = true`, 이름 있는 `.accessibilityAction(named: Text("목록으로"))`는 `(onListTap ?? onClose)()`.
  - `CWVApp.swift`의 `onListTap` / `onClose` 콜백 구조(iPhone/좁은 iPad 목록 복귀, 넓은 iPad 사이드바 표시 + 선택 해제)는 그대로 재사용한다.

### 4) 자체 검증과 문서 (`test_site.swift`, `cwv/README.md`, `cwv/Version.xcconfig`)
- 확인한 사실(2026-12-22): 기존 `swiftc -parse-as-library cwv/CWV/Site.swift cwv/CWV/SiteStore.swift cwv/test_site.swift -o build/test_site && build/test_site` 통과 (`test_site: OK`).
- `test_site.swift`:
  - 5단계 감도 보정(`clampJoystickLevel`), 단계별 cm 및 iPhone/iPad pt 환산, 모든 단계에서 `joystick > fabTapSlop(8pt)`, 단조 증가, `fabMoveDistance` 5배 관계, `fabMargin` 불변식 검증.
  - `fabRelease`의 탭/길게 누르기 반전 검증: 0.2초 미만 -> `.menu`, 0.2초 이상 -> `.list`, 8pt 이상 이동 후 원점 복귀 -> `.drag` + `.none`.
- `cwv/README.md`: 플로팅 버튼 조작(탭=메뉴, 길게 누르기=목록) 및 설정의 5단계 감도 설명 갱신.
- `cwv/Version.xcconfig`: `MARKETING_VERSION = 0.8.0`.

## 4. 공통 모듈
- `Site.swift`의 `fabIsTap`, `fabRelease`, `fabAction`, `joystickPtPerCm`, `joystickDistance`, `fabMoveDistance`, `fabMargin`, `FabCorner`를 재사용하고 확장한다. 새 파일은 만들지 않는다.

## 5. 구현 구조
- 수정 파일:
  - `cwv/CWV/Site.swift`: 5단계 감도 상수/보정/환산 함수, `fabRelease` 반전.
  - `cwv/CWV/SettingsView.swift`: 조이스틱 섹션을 5단계 선택 UI로 변경.
  - `cwv/CWV/BrowserView.swift`: 감도 단계 읽기, 탭=메뉴 / 길게 누르기=목록 교체, VoiceOver 접근성 갱신.
  - `cwv/test_site.swift`: 5단계 감도 및 반전된 `fabRelease` 테스트 갱신.
  - `cwv/Version.xcconfig`: `0.8.0`.
  - `cwv/README.md`: 바뀐 조작법과 5단계 감도 설명 반영.
- 의존성: 새 외부 의존성 없음.

## 6. 결정 사항
- **FBT-Q1** [확정] 5단계 감도의 거리(cm) 값과 기본값(3단계) 구성: `0.25 / 0.35 / 0.45 / 0.55 / 0.65cm` (0.1cm 간격, 기본 3단계 = 0.45cm)
- **FBT-Q2** [확정] 설정 화면의 5단계 선택 UI 방식: 5단계 눈금 슬라이더 (`Slider`, `in: 1...5, step: 1`, 기존 슬라이더 형태 유지) + 현재 단계/cm 표시
- **FBT-Q3** [확정] 기존 기기에 저장된 `joystickCm` 값 처리 방식: 새 키(`joystickLevel`, 기본 3)로 저장해 모든 기기가 새 기본값(3단계)으로 시작
- **FBT-Q4** [확정] 길게 누르기로 목록 이동할 때의 실행 시점 및 유지 시간: 0.2초(`200_000_000`ns) 유지 시 손을 떼기 전에 즉시 목록으로 이동 (+ 햅틱 피드백)

## 7. 마일스톤
| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| FBT-M1 | 순수 로직 및 단위 테스트 | `build/test_site` 통과: 5단계 감도 보정/환산/여백 불변식, 탭=메뉴 / 길게 누르기=목록 판정 경계(8pt, 0.2초) |
| FBT-M2 | 설정 UI 및 브라우저 동작 구현 | `xcodebuild` 시뮬레이터 빌드 성공, 설정 5단계 변경 시 즉시 반영, 탭=메뉴 / 길게 누르기=목록 및 VoiceOver 동작 확인 |
| FBT-M3 | 실기기 확인 (완료) | 기본값(3단계) 체감 감도, 1~5단계 전환, 탭으로 메뉴 열기 및 길게 눌러 목록 복귀 확인 |
