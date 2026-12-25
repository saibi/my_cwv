# [LPD] 구현 노트

- 계획: plan/LPD_plan_agy-gemini-4-neon-medium.md
- 구현 커밋: 01c49ed (브랜치 기준. 병합 뒤에는 `git log --grep '(LPD)' main`으로 찾는다. 리뷰 반영은 review/LPD_refine_*.md)

## 아키텍처
| 파일 | 역할 |
| :--- | :--- |
| `cwv/CWV/Site.swift` | 9단계 시간 테이블, 기본 5단계, 새 저장 키 `fabLongPressLevel9`. 보정/환산 함수는 테이블 길이를 참조하므로 그대로 |
| `cwv/CWV/SettingsView.swift` | 변경 없음. 슬라이더 범위, 표시, 기본값 버튼이 위 상수를 참조 |
| `cwv/CWV/BrowserView.swift` | 주석만 변경. 키와 기본값은 위 상수를 참조 |
| `cwv/test_site.swift` | 9단계 보정/환산/범위와 전 단계 x 2개 프리셋 경계값 |

데이터 흐름:
```
SettingsView 슬라이더(1~9) -> UserDefaults "fabLongPressLevel9" -> BrowserView -> fabLongPressDelayNanoseconds(forLevel:)
```

## 핵심 설계 결정
- 상수 세 개(키, 기본값, 테이블)만 바꾼다 - 화면과 입력 처리가 이미 이 값을 참조한다.
- 이전 키 `fabLongPressLevel`은 읽지도 지우지도 않는다 (LPD-Q2) - 기기에 정수 하나가 남을 뿐 동작에 영향이 없다.

## 진행 기록
- LPD-M1: 테이블/기본값/키를 바꾸고 테스트를 9단계로 갱신. `build/test_site` 통과.
- LPD-M2: 시뮬레이터 빌드 성공, 빌드된 앱의 버전 0.10.0 확인. README 갱신.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| `BrowserView.swift` | 수정 파일에 없음 | 주석 한 줄 수정 | 주석에 이전 기본값(3단계 0.20초)이 적혀 있어 틀린 설명이 되기 때문 |
| 버전 | 0.9.0 -> 0.10.0 | 0.9.0 -> 0.10.0 | 구현 직전 버전이 0.9.0으로 계획과 같아 그대로 적용 |

## 검증 결과
- 자체 검증: `build/test_site` -> `test_site: OK`.
- 시뮬레이터 빌드: `** BUILD SUCCEEDED **`, `CFBundleShortVersionString` = 0.10.0.
- 확인하지 못한 것: 앱을 실행해 보지 않았다. 설정 화면의 9단계 슬라이더 표시와 짧은 단계(1~3단계) 체감(LPD-M3)은 실기기 확인이 필요하다.

## 남은 한계
- 1~2단계(0.06/0.09초)는 보통의 탭도 길게 누름으로 인식될 수 있다. 짧은 시간을 고를 수 있게 하는 것이 계획의 목적이라 그대로 두며, 불편하면 단계를 올리면 된다.
