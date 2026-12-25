# [LPD] 조이스틱 길게 누름 시간 9단계 확장

> **변경 기록**
> - 2026-12-25 claude-opus-5-6: 구현 결과 반영 (LPD-M1/M2 완료, LPD-M3 실기기 확인 전, BrowserView 주석 수정 추가)

## 1. 목표
- 설정 화면의 "조이스틱 > 길게 누름 시간" 조절 막대를 기존 5단계(`0.10~0.30초`)에서 **9단계**로 확장한다.
- 기존 최소값(`0.10초`)보다 더 짧은 시간을 선택할 수 있게 하되, 최대 시간(`0.30초`)은 늘리지 않는다.
- 범위 밖: 조이스틱 감도(5단계) 변경, 누름 동작 프리셋 구조 변경, CSV 백업에 조이스틱 설정 포함 (기존과 동일하게 기기별 UserDefaults 저장 유지).
- 버전: 0.9.0 -> 0.10.0 (기존 기능 개선)

## 2. 전체 흐름
```
설정 화면 "조이스틱 > 길게 누름 시간": 9단계 눈금 슬라이더 (1=짧게 ... 5=기본 ... 9=길게)
   -> @AppStorage("fabLongPressLevel9") (기기별 저장, 1~9 정수, 기본 5 = 0.18초)
BrowserView: 단계 -> 나노초 환산 -> fabLongPressDelayNanoseconds(forLevel:)
```

## 3. 단계별 상세

### 1) 9단계 시간 테이블 및 저장 키 (`cwv/CWV/Site.swift`)
- 9단계 시간(초) 테이블 및 기본 단계 (`LPD-Q1` 확정):
  - `let defaultFabLongPressLevel = 5` (0.18초)
  - `let fabLongPressLevelSeconds = [0.06, 0.09, 0.12, 0.15, 0.18, 0.21, 0.24, 0.27, 0.30]` (0.03초 균등 간격, 최소 0.06초, 최대 0.30초)
- 저장 키 처리 (`LPD-Q2` 확정):
  - `let fabLongPressLevelKey = "fabLongPressLevel9"` (기존 5단계 키 `fabLongPressLevel`은 읽지 않고 모든 기기가 새 기본값 5단계 = `0.18초`로 시작).
- 기존 순수 함수 시그니처 재사용:
  - `clampFabLongPressLevel(_ level: Int) -> Int`: `1...fabLongPressLevelSeconds.count` (`1...9`) 범위로 보정.
  - `fabLongPressSeconds(forLevel level: Int) -> Double`: 보정된 단계의 초 반환.
  - `fabLongPressDelayNanoseconds(forLevel level: Int) -> UInt64`: 나노초 환산.
  - `fabLongPressDelayNanoseconds`: 기본 5단계의 나노초 값.
- `fabShouldTriggerLongPress`, `fabRelease`는 그대로 재사용한다.

### 2) 설정 화면 UI (`cwv/CWV/SettingsView.swift`)
- 기존 길게 누름 시간 `Slider`가 `in: 1...Double(fabLongPressLevelSeconds.count), step: 1`로 테이블 길이를 참조하므로 자동으로 9단계 눈금 슬라이더로 동작한다.
- 상단 표시(`\(clampFabLongPressLevel(longPressLevel))단계 (\(String(format: "%.2f", ...))초)`)와 통합 기본값 복원 버튼(`defaultFabLongPressLevel`)도 자동으로 9단계/기본 5단계에 맞춘다.
- 확인한 사실(2026-12-25): 기존 `SettingsView.swift`의 `Slider`는 `fabLongPressLevelSeconds.count`를 직접 참조하며 iOS 15+에서 정상 빌드된다.

### 3) 브라우저 입력 처리 (`cwv/CWV/BrowserView.swift`)
- `@AppStorage(fabLongPressLevelKey)`와 `defaultFabLongPressLevel`을 그대로 사용하므로 별도 로직 변경 없이 9단계 시간과 기본값이 반영된다.

### 4) 자체 검증과 문서 (`cwv/test_site.swift`, `cwv/README.md`, `cwv/Version.xcconfig`)
- 확인한 사실(2026-12-25): 워크트리 `LPD`에서 `build/test_site` 통과 (`test_site: OK`).
- `cwv/test_site.swift`:
  - `clampFabLongPressLevel` 1...9 경계 보정 (`Int.min`, `0`, `1`, `5`, `9`, `10`, `Int.max`).
  - 9단계 초/나노초 테이블 일치, 단조 증가, 최소 < `0.10초`, 최대 == `0.30초` 검증.
  - 9개 모든 단계 x 2개 프리셋에 대해 `fabRelease` 및 `fabShouldTriggerLongPress` 경계값 검증.
- `cwv/README.md`: 길게 누름 시간 9단계 설명 갱신.
- `cwv/Version.xcconfig`: `MARKETING_VERSION = 0.10.0`.

## 4. 공통 모듈
- `cwv/CWV/Site.swift`의 길게 누름 시간 상수/함수(`fabLongPressLevelKey`, `defaultFabLongPressLevel`, `fabLongPressLevelSeconds`, `clampFabLongPressLevel`, `fabLongPressSeconds`, `fabLongPressDelayNanoseconds`)를 그대로 확장한다. 새 파일은 만들지 않는다.

## 5. 구현 구조
- 수정 파일:
  - `cwv/CWV/Site.swift`: 9단계 시간 테이블, 기본 5단계, 저장 키(`LPD-Q2`에 따라) 갱신.
  - `cwv/CWV/BrowserView.swift`: 기본값을 적은 주석 한 줄 (구현 중 추가).
  - `cwv/test_site.swift`: 9단계 보정/환산/범위(최소 < 0.10초, 최대 = 0.30초) 및 경계값 테스트 갱신.
  - `cwv/Version.xcconfig`: `0.10.0`.
  - `cwv/README.md`: 9단계 길게 누름 시간 설명 반영.
- 의존성: 새 외부 의존성 없음.

## 6. 결정 사항
- **LPD-Q1** [확정] 9단계 시간(초) 테이블과 기본값(중간 5단계) 구성: 균등 0.03초 간격 (`0.06 / 0.09 / 0.12 / 0.15 / 0.18 / 0.21 / 0.24 / 0.27 / 0.30초`, 기본 5단계 = `0.18초`)
- **LPD-Q2** [확정] 기존 기기에 저장된 5단계 값(`fabLongPressLevel`, 1~5) 처리 방식: 새 키(`fabLongPressLevel9`)로 저장해 모든 기기가 새 기본값(5단계, `0.18초`)으로 시작

## 7. 마일스톤
| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| LPD-M1 | 9단계 시간 테이블 및 단위 테스트 | `build/test_site` 통과: 9단계 보정(1...9), 최소 < 0.10초, 최대 = 0.30초, 단조 증가, 전 단계 경계값 검증 |
| LPD-M2 | 시뮬레이터 빌드 및 문서/버전 반영 | `xcodebuild` 시뮬레이터 빌드 성공, `Version.xcconfig` `0.10.0` 및 `cwv/README.md` 갱신 |
| LPD-M3 | 실기기 확인 (구현 시점 미확인) | 설정 9단계 슬라이더 표시 및 짧은 단계(1~3단계) 체감 확인 |
