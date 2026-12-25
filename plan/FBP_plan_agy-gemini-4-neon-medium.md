# [FBP] 조이스틱 길게 누름 시간 및 누름 동작 방식 설정

## 1. 목표
- 설정 화면의 "조이스틱" 섹션에서 플로팅 버튼의 **길게 누름 인식 시간**을 조절 막대(슬라이더)로 조정할 수 있게 한다.
  - 현재 기본값(0.20초)이 막대의 중간이며, 오른쪽으로 옮길수록 더 길게 눌러야 인식된다.
- 설정 화면에서 플로팅 버튼의 **한 번 누름(탭)과 길게 누름의 동작 방식**을 선택할 수 있게 한다.
  - 기본 동작은 현재와 동일하게 `한 번 누름 = 컨텍스트 메뉴 보이기`, `길게 누름 = 목록으로 가기`이며, 설정에서 `한 번 누름 = 목록으로 가기`, `길게 누름 = 컨텍스트 메뉴 보이기`로 바꿀 수 있다.
- 범위 밖: 방향별 감도 조절, 탭 판정 거리(8pt) 조절, 모서리 이동 배율(5배) 변경, CSV 백업에 조이스틱 설정 포함 (기존 조이스틱 감도와 동일하게 기기별 UserDefaults 저장 유지).
- 버전: 0.8.0 -> 0.9.0 (기존 기능 개선)

## 2. 전체 흐름

### 설정 저장 (기기별 UserDefaults)
```
설정 화면 "조이스틱" 섹션
  |- 감도 (기존, 1~5단계, 기본 3)           -> @AppStorage("joystickLevel")
  |- 길게 누름 시간 (1~5단계, 기본 3=0.20초) -> @AppStorage("fabLongPressLevel")
  |- 누름 동작 방식 (2가지 프리셋)           -> @AppStorage("fabPressMode")
```

### 플로팅 버튼 입력 판정 (`BrowserView` + `Site.swift`)
1. 터치 시작: 설정된 `fabLongPressLevel`에 해당하는 지연 시간(나노초)으로 길게 누르기 예약(`DispatchWorkItem`)을 건다.
2. 지연 시간 도달 전 최대 이동량이 `fabTapSlop`(8pt) 이상이 되면 예약을 취소하고 조이스틱 드래그 모드로 전환한다.
3. 제자리(8pt 미만)에서 지연 시간에 도달하면 손을 떼기 전에 즉시 **길게 누름에 지정된 동작**(목록으로 가기 또는 컨텍스트 메뉴 보이기)을 실행하고 햅틱 피드백을 준다. 이후 이동과 손 떼기는 무시한다.
4. 지연 시간 전에 제자리에서 손을 떼면 **한 번 누름에 지정된 동작**(컨텍스트 메뉴 보이기 또는 목록으로 가기)을 실행한다.

## 3. 단계별 상세

### 1) 길게 누름 시간 및 동작 모드 순수 로직 (`cwv/CWV/Site.swift`)
- 길게 누름 시간 단계 (`FBP-Q1` 확정):
  - 키: `let fabLongPressLevelKey = "fabLongPressLevel"`
  - 기본 단계: `let defaultFabLongPressLevel = 3` (0.20초)
  - 5단계 균등 간격 테이블(초): `let fabLongPressLevelSeconds = [0.10, 0.15, 0.20, 0.25, 0.30]` (0.05초 간격)
  - 순수 함수:
    - `clampFabLongPressLevel(_ level: Int) -> Int`: `min(max(level, 1), fabLongPressLevelSeconds.count)` (1...5)
    - `fabLongPressSeconds(forLevel level: Int) -> Double`: `fabLongPressLevelSeconds[clampFabLongPressLevel(level) - 1]`
    - `fabLongPressDelayNanoseconds(forLevel level: Int) -> UInt64`: `UInt64((fabLongPressSeconds(forLevel: level) * 1_000_000_000).rounded())` (100ms / 150ms / 200ms / 250ms / 300ms)
  - 기존 상수 `fabLongPressDelayNanoseconds`는 기본 3단계 값(`200_000_000`)과 일치시킨다.
- 누름 동작 모드 (`FBP-Q2` 확정):
  - 키: `let fabPressModeKey = "fabPressMode"`
  - 타입:
    ```swift
    enum FabPressMode: String, CaseIterable {
        case menuOnTap  // 기본: 한 번 누름 = 메뉴, 길게 누름 = 목록
        case listOnTap  // 교체: 한 번 누름 = 목록, 길게 누름 = 메뉴
    }
    ```
  - 계산 프로퍼티(또는 헬퍼):
    - `tapRelease: FabRelease` (`.menuOnTap` -> `.menu`, `.listOnTap` -> `.list`)
    - `longPressRelease: FabRelease` (`.menuOnTap` -> `.list`, `.listOnTap` -> `.menu`)
  - `fabRelease(maxDisplacement: Double, heldForNanoseconds: UInt64, delayNanoseconds: UInt64 = fabLongPressDelayNanoseconds, mode: FabPressMode = .menuOnTap) -> FabRelease`:
    - `fabIsTap(maxDisplacement:)`이 거짓이면 `.drag`.
    - 참이면 `heldForNanoseconds >= delayNanoseconds ? mode.longPressRelease : mode.tapRelease`를 반환한다.
    - 기본 인자를 두어 기존 호출(`fabRelease(maxDisplacement:heldForNanoseconds:)`)과 호환된다.

### 2) 설정 화면 UI (`cwv/CWV/SettingsView.swift`)
- 기존 "조이스틱" 섹션에 다음 항목을 추가한다 (`@AppStorage(fabLongPressLevelKey)`, `@AppStorage(fabPressModeKey)`):
  1. **길게 누름 시간**:
     - 기존 "감도" 슬라이더와 동일한 형태의 5단계 눈금 `Slider` (`in: 1...Double(fabLongPressLevelSeconds.count), step: 1`).
     - 상단 라벨: 왼쪽 `길게 누름 시간`, 오른쪽 현재 단계와 시간 표시 (예: `3단계 (0.20초)`, `.monospacedDigit().foregroundStyle(.secondary)`).
     - 슬라이더 양쪽 라벨: `짧게` / `길게`.
     - `.accessibilityValue(...)`에 현재 단계와 시간을 지정한다.
  2. **누름 동작**:
     - `Picker("누름 동작", selection: $fabPressMode)` (기본 메뉴 스타일 또는 인라인 선택, 2가지 선택지):
       - `FabPressMode.menuOnTap`: `"한 번: 메뉴 / 길게: 목록"`
       - `FabPressMode.listOnTap`: `"한 번: 목록 / 길게: 메뉴"`
  3. **기본값 복원 버튼**:
     - 기존 감도 기본값 버튼을 유지하거나 조이스틱 설정 전체(`joystickLevel = defaultJoystickLevel`, `fabLongPressLevel = defaultFabLongPressLevel`, `fabPressMode = .menuOnTap`)를 한 번에 초기화하는 버튼(`"조이스틱 기본값으로"`)으로 통합한다 (세 값 모두 기본값이면 `.disabled(true)`).
- 섹션 푸터에 감도(최소 이동 거리, 모서리 이동 5배), 길게 누름 시간, 누름 동작, 기기별 저장 안내를 간결하게 반영한다.
- 확인한 사실(2026-12-25): 기존 `SettingsView.swift`에서 `Slider(value:in:step:label:minimumValueLabel:maximumValueLabel:)`와 `Picker`를 사용 중이므로 iOS 15+(iPad Air 2 호환 포함)에서 그대로 동작한다.

### 3) 플로팅 버튼 동작 반영 (`cwv/CWV/BrowserView.swift`)
- `@AppStorage(fabLongPressLevelKey) private var longPressLevel = defaultFabLongPressLevel`
- `@AppStorage(fabPressModeKey) private var pressMode = FabPressMode.menuOnTap`
- `updatePress(_:)`:
  - `let delay = fabLongPressDelayNanoseconds(forLevel: longPressLevel)`로 `DispatchWorkItem` 실행 시각을 계산한다.
  - 타이머 발동 시 `triggerLongPress()`를 호출한다:
    - 공통으로 `UIImpactFeedbackGenerator(style: .medium).impactOccurred()` 실행.
    - `pressMode.longPressRelease`가 `.list`이면 `(onListTap ?? onClose)()`, `.menu`이면 `showMenu = true`.
- `endPress(_:in:)`:
  - `fabRelease(maxDisplacement: maximum, heldForNanoseconds: elapsed, delayNanoseconds: fabLongPressDelayNanoseconds(forLevel: longPressLevel), mode: pressMode)` 결과에 따라:
    - `.list`: `(onListTap ?? onClose)()` (타이머 발동 전 손을 뗀 길게 누름인 경우 햅틱 포함 여부는 `elapsed >= delay`로 구분하거나 `triggerLongPress()` 호출)
    - `.menu`: `showMenu = true`
    - `.drag`: 기존 조이스틱 동작 그대로.
- VoiceOver 접근성:
  - 기본 `.accessibilityAction`은 `pressMode.tapRelease`에 맞춰 실행 (`.menu` -> `showMenu = true`, `.list` -> `(onListTap ?? onClose)()`).
  - 보조 `.accessibilityAction(named:)`는 `pressMode.longPressRelease`에 맞춰 라벨(`"목록으로"` 또는 `"플로팅 메뉴"`)과 동작을 연결한다.
  - `.accessibilityLabel`도 기본 동작에 맞춰 `"플로팅 메뉴"` 또는 `"목록으로"`로 자연스럽게 유지한다.

### 4) 자체 검증과 문서 (`cwv/test_site.swift`, `cwv/README.md`, `cwv/Version.xcconfig`)
- 확인한 사실(2026-12-25): 워크트리 `FBP`에서 `swiftc -parse-as-library cwv/CWV/Site.swift cwv/CWV/SiteStore.swift cwv/test_site.swift -o build/test_site && build/test_site` 통과 (`test_site: OK`).
- `cwv/test_site.swift`:
  - `clampFabLongPressLevel` 경계 보정 (`Int.min`, `0`, `1...N`, `N+1`, `Int.max`).
  - `fabLongPressSeconds` / `fabLongPressDelayNanoseconds` 단조 증가 및 중간 단계 = `0.20초` (`200_000_000`ns) 검증.
  - `fabRelease`에 각 동작 모드와 각 지연 시간 단계를 넣었을 때의 경계값(지연 시간 - 1ns vs 지연 시간, 8pt 미만 vs 이상) 검증.
- `cwv/README.md`: 설정 화면의 길게 누름 시간 조절 및 누름 동작 선택 기능 안내 추가.
- `cwv/Version.xcconfig`: `MARKETING_VERSION = 0.9.0`.

## 4. 공통 모듈
- `cwv/CWV/Site.swift`의 `fabIsTap`, `fabRelease`, `FabRelease`, `joystickLevelKey` 패턴을 재사용하고 확장한다. 새 파일은 만들지 않는다.

## 5. 구현 구조
- 수정 파일:
  - `cwv/CWV/Site.swift`: 길게 누름 시간 단계 상수/보정/환산 함수, 누름 동작 모드 타입 및 `fabRelease` 확장.
  - `cwv/CWV/SettingsView.swift`: 조이스틱 섹션에 길게 누름 시간 슬라이더와 누름 동작 선택 UI 추가.
  - `cwv/CWV/BrowserView.swift`: `@AppStorage` 연동, 길게 누름 지연 시간 및 탭/길게 누름 동작 분기, VoiceOver 접근성 갱신.
  - `cwv/test_site.swift`: 길게 누름 시간 및 누름 동작 모드 단위 테스트 추가.
  - `cwv/Version.xcconfig`: `0.9.0`.
  - `cwv/README.md`: 새 조이스틱 설정 설명 반영.
- 의존성: 새 외부 의존성 없음.

## 6. 결정 사항
- **FBP-Q1** [확정] 길게 누름 시간 조절 막대의 단계 수와 시간(초) 구성: 5단계 균등 간격 (`0.10 / 0.15 / 0.20 / 0.25 / 0.30초`, 0.05초 간격, 기본 3단계 = 0.20초)
- **FBP-Q2** [확정] 한 번 누름 / 길게 누름 동작 방식의 선택 구조: 2가지 프리셋 중 선택 (`한 번: 메뉴 / 길게: 목록`(기본) vs `한 번: 목록 / 길게: 메뉴`)

## 7. 마일스톤
| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| FBP-M1 | 순수 로직 및 단위 테스트 | `build/test_site` 통과: 길게 누름 시간 단계 보정/환산(중간=0.20초), 누름 동작 모드별 `fabRelease` 경계 검증 |
| FBP-M2 | 설정 UI 및 브라우저 동작 구현 | `xcodebuild` 시뮬레이터 빌드 성공, 설정에서 길게 누름 시간/동작 변경 시 즉시 반영 및 VoiceOver 일관성 확인 |
| FBP-M3 | 실기기 확인 | 길게 누름 시간 슬라이더 체감 차이, 한 번 누름/길게 누름 동작 교체 동작 확인 |
