# [TSA] 글자 크기/핀치 확대가 안 먹는 사이트 수정

## 1. 목표
- clien(`https://www.clien.net/service/board/cm_mac`)과 ppomppu(`https://www.ppomppu.co.kr/zboard/zboard.php?id=ppomppu`)에서 사이트별 글자 크기(%)가 적용되게 하고, 두 손가락 핀치 확대/축소가 되게 한다.
- 범위 밖: 고정 px 요소(아이콘 등) 확대, 레이아웃 재배치(pageZoom 방식, CWV에서 기각됨), 광고 차단 규칙.
- 버전: 0.3.0 -> 0.3.1 (버그 수정)

## 2. 원인 (2026-11-22 정적 분석, 실기기 확인 전)
현재 `SiteWebView.apply(zoom:)`(`cwv/CWV/WebView.swift`)는 `document.documentElement.style.webkitTextSizeAdjust = N%`를 `<html>`에만 건다. `text-size-adjust`는 상속 속성이라, 사이트 CSS가 하위 요소에 `none`을 직접 지정하면 상속값이 덮여 효과가 사라진다.

| 사이트 | 확인한 내용 (curl, iPhone Safari UA) |
| :--- | :--- |
| clien (m.clien.net로 리다이렉트) | `b.m.clien-list.css`에 `*{-webkit-text-size-adjust:none; ...}`: 모든 요소가 none을 직접 가짐. viewport가 `maximum-scale=1.0, minimum-scale=1.0, user-scalable=no`: 핀치 확대 차단 |
| ppomppu | `common.css`에 `body{... -webkit-text-size-adjust:none;}`: body가 none을 직접 가져 html의 값이 닿지 않음. 일부 `sub.css` 규칙도 none. www 페이지 viewport는 `width=device-width, initial-scale=1.0`이라 핀치가 막혀 있지 않아야 하는데 사용자는 안 된다고 함: **원인 미확인** (CSS를 나중에 `body`가 바꿨다면 글자 크기만 최근에 깨졌을 수 있음. 사용자 기억으로는 초기 버전에서 동작) |
- curl은 모바일 UA로 받은 HTML/CSS 분석이다. 앱 안에서 실제로 어떻게 보이는지(스크립트가 viewport를 바꾸는지 등)는 아직 확인하지 않았다 (TSA-M1).

## 3. 단계별 상세
### 1) 글자 크기: 모든 요소에 !important로 주입
- `apply(zoom:)`의 주입 스크립트를 `<html>` 인라인 스타일 대신, `<style>` 요소 하나를 `documentElement`에 넣는 방식으로 바꾼다:
  `html:not(#cwv),html:not(#cwv) *:not(#cwv)(,::before,::after){...N% !important}` (구현에서 `*` 선택자에 `:not(#cwv)`를 겹쳐 id 수준 우선순위를 준 형태로 바뀜. 아래 "일반화" 참고)
- `atDocumentStart` 사용자 스크립트로 주입한다 (`documentElement`가 있는 시점). 값이 바뀌면 이미 있는 `<style id="cwv-tsa">`의 내용만 갱신하고 없으면 만든다 (현재 페이지에도 `evaluateJavaScript`로 즉시 적용, 기존 구조 유지).
- 요소마다 같은 N%가 붙으므로 중첩 곱셈은 없다 (text-size-adjust는 상속 값이 아니라 요소 자신의 값이 쓰임). **이 전제는 TSA-M1에서 확인한다.** 곱해져서 너무 커지면 `html`과 `body`에만 `!important`를 거는 대안으로 바꾼다.

### 2) 핀치 확대 허용
- `WKWebViewConfiguration.ignoresViewportScaleLimits = true` (iOS 16+, 최소 iOS 17이므로 가능). viewport의 `user-scalable=no`와 `maximum-scale=1`을 무시하게 하는 공개 API라 JS로 meta를 고치는 것보다 단순하다.
- 이것으로 안 되면(M1) `documentEnd`에서 viewport meta의 `maximum-scale`, `user-scalable`을 JS로 제거하는 방식으로 바꾼다.
- ppomppu가 핀치가 안 되는 원인이 viewport가 아니면 M1에서 찾는다 (예: 페이지 JS가 meta를 바꿈, 제스처가 가로채임).

### 3) 영향 확인
- 글자 크기를 올리면 `*`에 !important가 붙어 이전에 되던 사이트(damoang 등)가 달라지지 않는지 본다. 광고 숨김/레이아웃과 겹치는 부분은 없다.
- 데스크톱 사이트 모드(IPD)에서도 같은 주입이 쓰인다.

## 4. 공통 모듈
- 새 파일 없이 `WebView.swift`의 `apply(zoom:)`와 `SiteWebView.init` 두 곳만 고친다.
- 자체 검증(`cwv/test_site.swift`)은 순수 함수만 다룬다. 주입 스크립트 문자열을 만드는 부분을 `Site.swift`의 작은 함수(`textSizeScript(percent:)`)로 빼서 N% 값이 문자열에 들어가는지, `!important`가 있는지 assert로 확인한다 (WKWebView 동작 자체는 시뮬레이터로 확인).

## 5. 구현 구조
- 수정: `cwv/CWV/WebView.swift`, `cwv/CWV/Site.swift`(스크립트 함수), `cwv/test_site.swift`, `cwv/Version.xcconfig`.
- 문서: `cwv/README.md`에 "일부 사이트가 글자 크기를 막아도 앱이 덮어쓴다"는 한 줄 보강 여부는 구현 때 판단.

## 5-1. 일반화 (다른 사이트에서도 같은 문제가 안 생기게)
- 수정은 clien/ppomppu 전용이 아니다. 모든 사이트의 모든 요소에 같은 규칙이 주입되고, 핀치 제한 해제도 웹뷰 설정이라 모든 사이트에 적용된다 (사이트 목록/예외 없음).
- 사이트가 하위 요소에 `text-size-adjust: none`을 거는 흔한 경우(`*`, `body`, 클래스 단위)는 다 덮는다. `!important`와 `:not(#cwv)` 겹침으로 id 수준 우선순위를 줘서, 사이트가 `body{...!important}`처럼 걸어도 이긴다.
- 알려진 한계: 요소의 인라인 `style="...!important"`나 `!important` + id 선택자로 none을 거는 사이트는 못 덮는다. 그런 사이트가 나오면 그 사이트에 한해 MutationObserver 등으로 인라인 important를 거는 방식을 따로 계획한다 (지금은 과설계라 하지 않음).
- 이미지 대체 텍스트(로고 등 `text-indent`/`font-size:0` 숨김 글자)도 같이 커져 큰 값(250%)에서는 헤더 레이아웃이 깨진다. 120~150%에서는 정상 (TSA-M1 스크린샷).

## 6. 결정 사항
- **TSA-Q1** 버전을 어떻게 올릴까 - 선택지: (a) 버그 수정이라 patch + 1(0.3.1) (추천: 이미 있던 글자 크기/핀치 기능이 일부 사이트에서 동작하지 않는 문제를 고치는 것이라 AGENTS.md 규칙상 버그 수정) / (b) 개선이라 minor + 1(0.4.0) / (c) 직접 지정. **[확정] (a) 0.3.1, 버그 수정 patch + 1**

## 7. 마일스톤
| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| TSA-M1 [완료 2026-11-22] | 시뮬레이터에서 두 사이트로 전제 확인 (`*`에 !important 주입, 핀치, ppomppu 핀치가 안 되는 원인) | clien/ppomppu에서 120%와 200%의 글자 크기가 다르게 보이고, 곱셈 중첩이 없다. 핀치가 된다 |
| TSA-M2 [완료 2026-11-22, 핀치는 실기기 확인 필요] | 구현 + 자체 검증 + 버전 | `test_site` 통과, 두 사이트와 damoang 시뮬레이터 확인, 실기기(saibi-13mini 등) 확인 |
