# [TXZ] 구현 노트

- 계획: plan/TXZ_plan_claude-opus-5-5.md
- 구현 커밋: 7e9728c (리뷰 반영 커밋은 review/TXZ_refine_*.md)

## 아키텍처
| 파일 | 변경 |
| :--- | :--- |
| `cwv/CWV/Site.swift` | `textSizeScript(percent:)`의 CSS만 교체: `:is(body,#cwv)`에 N% !important, `:is(body,#cwv) :is(*,#cwv)`(::before/::after 포함)에 `inherit !important` |
| `cwv/test_site.swift` | 새 규칙 문자열, N%가 body 규칙에만 있는지, html 규칙이 없는지 검사. TSA-R1(`:not(#cwv)` 금지) 유지 |
| `cwv/Version.xcconfig` | 0.7.0 -> 0.7.1 |

주입 경로(`WebView.swift`의 `apply(zoom:)` -> `atDocumentStart` 사용자 스크립트 + `evaluateJavaScript`, `<style id="cwv-tsa">` 재사용)는 바꾸지 않았다.

## 핵심 설계 결정
- N%를 선언하는 요소는 body 하나 (TXZ-Q1 B안) - iOS 27의 WebKit은 선언한 요소마다 곱하므로 선언을 한 곳으로 줄였다. 하위 요소의 `inherit !important`는 사이트의 `none`을 덮는 TSA의 역할을 한다.
- iOS 버전 분기 없음 - iOS 17.2 시뮬레이터에서도 새 규칙이 모든 단위에서 정확히 N%였다.

## 진행 기록
- TXZ-M1: `textSizeScript` 교체와 테스트. `test_site` OK, 시뮬레이터 빌드 성공.
- TXZ-M2: 계획의 실험과 같은 방식으로 측정했다. 임시 측정 코드를 넣은 빌드를 `devicectl --console`/`simctl launch --console-pty`로 실행했고, 측정 뒤 임시 코드는 지우고 정상 빌드를 다시 설치했다. 결과는 아래 "검증 결과".
- TXZ-M3: 버전 0.7.1. iPhone 16에 설치해 앱 버전 0.7.1을 확인했다(`devicectl device info apps`). README는 글자 크기 구현 방식을 설명하지 않아 고칠 곳이 없다.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| README | 필요하면 갱신 | 바꾸지 않음 | 사용자 문서에 text-size-adjust 방식 설명이 없어 사용법이 그대로다 |

## 검증 결과
- `build/test_site` OK, 시뮬레이터 Debug 빌드 성공.
- 측정 페이지(16px 글자, 9단계 중첩, 2026-12-19):

| | iOS 17.2 시뮬레이터 | iOS 27.3 iPhone 16 |
| :--- | :--- | :--- |
| 100% | 아무것도 넣지 않은 페이지와 같음 | 같음 |
| 110% | 모든 단위, 모든 깊이 17.6px (정확) | px/상속 17.6px, em/% 19.36px, rem 35.2px(정확). 깊이에 따른 누적 없음 |
| 150% | 24px (정확) | px/상속 24px, em/% 36px |
| 사이트 `*{text-size-adjust:none}` + 110% | 덮음 | 덮음 |

- 실제 사이트, iOS 27.3, 비율은 "글자 높이 / 100%일 때 높이" (수정 전 110%: GeekNews 1.33~1.46, clien 1.6~3.1, damoang 1.21):

| 사이트 | 110% | 150% | 가로 넘침 |
| :--- | :--- | :--- | :--- |
| GeekNews | 1.10, 첫 링크 1.21 | 1.50, 첫 링크 2.25 | 없음 |
| clien (m.clien.net) | 1.10~1.22 | 1.33~2.25 | 150%에서 있음 |
| damoang (/free) | 1.10 | 1.50 | 없음 |
| ppomppu | 1.10, `b` 요소 1.21 | 1.50, `b` 요소 2.25 | 없음 |

- iOS 17.2 시뮬레이터에서는 네 사이트 모두 110%, 150%가 정확히 1.10, 1.50이었다. 가로 넘침도 없었다.
- 확인하지 못한 것: iOS 15(iPad Air 2)와 iOS 26.x, iPad 분할 화면과 데스크톱 모드에서의 측정. 사용자가 직접 보는 화면 확인(스크린샷은 사용자에게 받아야 함).

## 남은 한계
- iOS 27에서 em/%로 크기를 직접 지정한 요소는 N%를 두 번 받는다 (110% -> 121%, 150% -> 225%). 계획에서 감수하기로 했다 (TXZ-Q1). 문제가 되면 C안(JS로 요소별 크기 재계산)을 따로 계획한다.
- clien은 iOS 27의 150%에서 가로로 넘친다 (em 기반 큰 글자가 두 배로 커지기 때문). damoang도 150%에서 페이지 내용에 따라 넘칠 때가 있었다 (리뷰 반영 후 재측정 467 > 393).
- 리뷰 반영(TXZ-R1~R4): 선택자를 `body:is(*,#cwv)`로 시작하게, body 자신의 ::before/::after 포함, `style#cwv-tsa`만 재사용. review/TXZ_refine_claude-opus-5-5.md
