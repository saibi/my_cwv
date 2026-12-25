# [FBP] 리뷰 반영

## 2026-12-25 review/FBP_review_codex-gpt-6.3-astra.md

| ID | 판단 | 처리 |
| :--- | :--- | :--- |
| FBP-R1 | 타당 (`BrowserView.swift`의 `updatePress`/`endPress`에서 타이머 실행 전 경과 시간 확인 없이 이동량을 먼저 반영하는 코드 확인) | [확정] `Site.swift`에 `fabShouldTriggerLongPress(previousMaxDisplacement:elapsedNanoseconds:delayNanoseconds:)`를 추가하고, `BrowserView.swift`의 `updatePress`/`endPress`에서 새 이동량을 반영하기 전에 길게 누름 시간 도달 여부를 먼저 판정하도록 수정. 회귀 테스트 추가 |
| FBP-R2 | 타당 (`test_site.swift` 반복문에서 `7.9pt`와 `.menuOnTap`의 `8pt` 경계 검증 누락 확인) | [확정] 두 프리셋과 5개 시간 단계 모두에 대해 `0.0 / 7.9 / 8.0pt` x `delay - 1 / delay` 조합 검증 추가 |
| FBP-R3 | 타당 (`impl/FBP_impl_agy-gemini-4-neon-medium.md`의 미확인 항목에 `FBP-M2` 런타임 UI/VoiceOver 항목이 빠져 있음 확인) | [확정] 구현 노트의 `검증 결과`와 `남은 한계`에 `FBP-M2` 런타임 UI/VoiceOver 미확인 항목을 명시적으로 구분 기록 |

### 결정
- 결정이 필요한 항목 없음 (모두 확실한 문제로 즉시 반영).

### 검증
- 단위 테스트: `swiftc -parse-as-library cwv/CWV/Site.swift cwv/CWV/SiteStore.swift cwv/test_site.swift -o build/test_site && build/test_site` -> 통과 (`test_site: OK`).
- 시뮬레이터 빌드: `xcodebuild -project cwv/CWV.xcodeproj -scheme CWV -sdk iphonesimulator -configuration Debug -derivedDataPath build/sim CODE_SIGNING_ALLOWED=NO build` -> 성공 (`** BUILD SUCCEEDED **`).
