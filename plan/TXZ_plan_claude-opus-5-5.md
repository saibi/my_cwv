# [TXZ] iOS 27에서 글자 크기(%)가 지나치게 커지는 문제 수정

> 구현 메모 (2026-12-19): 계획대로 구현했다. 측정 결과는 impl/TXZ_impl_claude-opus-5-5.md "검증 결과".

## 1. 목표
iOS 27.3으로 업데이트한 뒤, 글자 크기를 100% -> 110%로만 올려도 대부분의 사이트에서 글자가 몇 배로 커진다 (사용자 제보, GeekNews 스크린샷). 글자 크기 %가 표시된 값만큼만 커지도록 고친다.
- 범위 밖: 글자 크기 UI(플로팅 버튼, 메뉴, 설정의 기본 확대%) 변경, 핀치 확대(TSA의 `ignoresViewportScaleLimits`), 사이트별 예외 목록.
- 버전: 0.7.0 -> 0.7.1 (기존 기능이 새 iOS에서 깨진 버그 수정, patch + 1)

## 2. 원인 (2026-12-19 실기기 실험으로 확인)
TSA에서 글자 크기를 `textSizeScript(percent:)`(`cwv/CWV/Site.swift`)로 넣는다. 이 스크립트는 **모든 요소**(`:is(html,#cwv) :is(*,#cwv)`와 ::before/::after)에 `-webkit-text-size-adjust: N% !important`를 건다. TSA 계획은 "요소마다 같은 N%가 붙어도 중첩 곱셈은 없다"를 전제로 했고, 당시(iOS 17)에는 맞았다.

iOS 27.3의 WebKit은 `text-size-adjust`를 선언한 요소마다 글자 크기에 N%를 곱한다. 그래서 요소가 중첩될수록 계속 곱해진다.

실험 방법: 확인용 임시 빌드를 iPhone 16(iOS 27.3)과 iPhone 15 Pro 시뮬레이터(iOS 17.2)에 설치했다. 앱이 실행되면 측정 페이지와 실제 사이트를 열고 `getComputedStyle(...).fontSize`와 글자 높이를 재서 `devicectl --console`로 받았다. 측정 뒤 임시 코드는 지우고 정상 빌드를 다시 설치했다.

| 측정 (16px 글자, 9단계 중첩) | iOS 17.2 시뮬레이터 | iOS 27.3 iPhone 16 |
| :--- | :--- | :--- |
| 현재 방식 110% | 모든 깊이 17.6px (정상) | 깊이에 따라 28px -> 143px (곱셈 누적) |
| 현재 방식 150% | 모든 깊이 24px | 182px -> 179,563px |

실제 사이트, iOS 27.3, 비율은 "글자 높이 / 100%일 때 높이":

| 사이트 | 현재 110% | A. CSS zoom 110% / 150% | B. body + inherit 110% / 150% |
| :--- | :--- | :--- | :--- |
| GeekNews (news.hada.io) | 1.33~1.46 | 1.10 / 1.50 | 대부분 1.10 / 1.50, 일부 요소 1.21 / 2.25 |
| clien (m.clien.net) | 1.6~3.1, 가로 넘침 | 1.08~1.13 / 약 1.5 | 1.07~1.22 / 1.33~2.25, 150%에서 가로 넘침 |
| damoang (/free) | 1.21, 가로 넘침(770 > 393) | 1.10 / 1.50, 150%에서 가로 넘침(444 > 393) | 1.10 / 1.50, 넘침 없음 |

후보 방식의 동작 (iOS 27.3 측정 페이지):
- **A. CSS zoom**: `document.documentElement.style.zoom = N/100`. 모든 단위(px, em, %, rem)가 정확히 N%로 커지고, 다시 배치되어(reflow) 기본 측정 페이지에서는 가로로 넘치지 않는다. 대신 글자만이 아니라 이미지, 여백, 버튼 등 페이지 전체가 커진다. iOS 17.2 시뮬레이터에서는 html의 zoom이 이상하게 동작해(150%인데 글자가 오히려 작아지는 경우가 있음) 옛 WebKit에서는 지금 방식을 유지하는 분기가 필요하다.
- **B. body에만 N%, 하위 요소는 inherit**: `:is(body,#cwv){text-size-adjust:N% !important}`, `:is(body,#cwv) :is(*,#cwv)(::before/::after){text-size-adjust:inherit !important}`. 깊이에 따른 누적은 사라지고 글자만 커진다. px나 상속으로 크기를 받는 글자는 정확히 N%다. 하지만 `em`/`%`로 크기를 직접 지정한 요소는 N%가 두 번 적용된다(110% -> 121%, 150% -> 225%). iOS 17.2 시뮬레이터에서는 모든 단위가 정확히 N%였으므로 분기 없이 한 가지 코드로 된다. 사이트가 `*{text-size-adjust:none}`을 걸어도 덮는다 (iOS 17.2와 27.3 모두 확인).
- 참고로 `WKWebView.pageZoom`은 iOS 27.3에서도 가로로 넘쳤다(scrollWidth 394 > innerWidth 357). CWV 계획에서 기각했던 이유와 같다.

## 3. 단계별 상세
TXZ-Q1 [확정] B안.

### 1) 글자 크기 스크립트 교체 (`textSizeScript(percent:)`)
- 스크립트를 주입하는 방식(`atDocumentStart` 사용자 스크립트, 값이 바뀌면 `evaluateJavaScript`, `<style id="cwv-tsa">` 재사용)과 `WebView.swift`의 `apply(zoom:)` 구조는 그대로 둔다. 함수가 돌려주는 스크립트 문자열만 바꾼다.
- 새 규칙 (판별 없이 모든 iOS에 같은 규칙):
  `:is(body,#cwv){-webkit-text-size-adjust:N% !important;text-size-adjust:N% !important}`
  `:is(body,#cwv) :is(*,#cwv),:is(body,#cwv) :is(*,#cwv)::before,:is(body,#cwv) :is(*,#cwv)::after{-webkit-text-size-adjust:inherit !important;text-size-adjust:inherit !important}`
  - `:is(...,#cwv)`로 id 수준 우선순위를 주는 것과 `:not(#cwv)`를 쓰지 않는 것은 TSA와 같다 (TSA-R1).
  - html이 아니라 body에 거는 이유: iOS 27.3에서 html에 걸면 rem 글자도 N%를 두 번 받았다 (2026-12-19 측정: html 110%에서 2rem이 38.7px = 32 x 1.21, body 110%에서는 35.2px = 32 x 1.1).
  - `<style>`은 지금처럼 `documentElement`에 붙인다. 규칙이 body를 선택자로 쓰므로, `atDocumentStart`에 body가 아직 없어도 나중에 생기면 적용된다.
- 100%는 아무것도 바꾸지 않은 페이지와 같아야 한다 (2026-12-19 측정: 현재 방식 100%가 none과 같았다. 새 규칙도 M2에서 확인한다).

### 2) 영향 확인
- iPhone 16(iOS 27.3) 실기기에서 GeekNews, clien, damoang, ppomppu를 110%, 150%로 열어 비율과 가로 넘침을 이 계획의 측정과 같은 방법으로 확인한다.
- iOS 17.2 시뮬레이터에서 기존 동작(모든 깊이에서 정확히 N%)이 유지되는지 확인한다.
- 데스크톱 사이트 모드(IPD)와 iPad 분할 화면에서도 같은 스크립트가 쓰인다.

## 4. 공통 모듈
- 새 파일은 없다. `Site.swift`의 `textSizeScript(percent:)`만 바꾼다. `WebView.swift`는 바꾸지 않을 예정이다.

## 5. 구현 구조
- 수정: `cwv/CWV/Site.swift`, `cwv/test_site.swift`(스크립트 문자열 검사를 새 규칙에 맞게 고치고 TSA-R1 검사는 유지), `cwv/Version.xcconfig`(0.7.1), 필요하면 `cwv/README.md`.
- 자체 검증: `test_site`는 스크립트 문자열만 검사할 수 있다. 실제 동작은 위 실험과 같은 방식(임시 측정 코드를 넣은 빌드를 `devicectl --console`로 실행)으로 실기기에서 확인하고, 임시 코드는 커밋하지 않는다.

## 6. 결정 사항
- **TXZ-Q1** iOS 27에서 글자 크기를 어떤 방식으로 키울까 - [확정] (B) body에 N%, 하위 요소는 inherit. 글자만 키우고, iOS 버전과 상관없이 규칙 하나로 처리한다. em/%로 크기를 지정한 일부 요소가 iOS 27에서 N%를 두 번 받는 것은 감수한다. (기각: A CSS zoom - 이미지와 여백까지 커지고 옛 iOS용 분기가 필요하다 / C JS로 다시 계산 - 무겁고 사이트 스크립트와 충돌하기 쉽다)

## 7. 마일스톤
| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| TXZ-M1 | `textSizeScript` 교체 + `test_site` | `test_site` OK, 시뮬레이터 빌드 성공 |
| TXZ-M2 | 실기기(iOS 27.3)와 iOS 17.2 시뮬레이터 측정 | iOS 27.3에서 깊이에 따른 누적이 없고, 측정 사이트의 110% 비율이 1.25 이하. iOS 17.2에서 모든 깊이가 정확히 N% |
| TXZ-M3 | 버전 0.7.1, 문서, 문자 규칙 검사 | 목록 제목 옆 `v0.7.1`, 검사 출력 없음 |
