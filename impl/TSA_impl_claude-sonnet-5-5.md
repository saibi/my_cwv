# [TSA] 구현 노트

- 계획: plan/TSA_plan_claude-sonnet-5-5.md
- 구현 커밋: c830d3c (리뷰 반영은 review/TSA_refine_claude-sonnet-5-5.md)

## 아키텍처
- `Site.swift`: `textSizeScript(percent:)` (순수 함수). `<style id="cwv-tsa">`를 `<html>`에 만들거나 갱신하는 JS 문자열을 만든다.
- `WebView.swift`: `apply(zoom:)`가 이 스크립트를 `atDocumentStart` 사용자 스크립트로 등록하고 현재 페이지에도 바로 실행한다 (기존 구조 그대로). `SiteWebView.init`에서 `config.ignoresViewportScaleLimits = true`.

## 핵심 설계 결정
- `<html>` 인라인 스타일 대신 `!important` 스타일 요소 - 사이트 CSS(`*{...none}`, `body{...none}`)가 하위 요소에 직접 값을 줘서 상속이 끊기기 때문 (curl로 확인).
- `:is(html,#cwv) :is(*,#cwv)` (처음엔 `:not(#cwv)`, 리뷰 TSA-R1로 변경) - 사이트가 `!important`를 써도 이기도록 id 수준 우선순위. 사이트별 대응을 만들지 않으려는 일반화.
- 핀치는 JS로 viewport meta를 고치지 않고 공개 API `ignoresViewportScaleLimits` 사용 (iOS 16+).

## 진행 기록
- TSA-M1: 시뮬레이터(iPhone 15 Pro, iOS 17.2)에서 임시 launch 인자(`-testZoom`, 확인 후 제거)로 clien 100/150/250%, ppomppu 100/150%를 찍어 비교. clien은 100% 대비 150/250%에서 글자가 확실히 커지고, ppomppu도 150%에서 커진다. 곱해져서 중첩되는 현상은 없다.
- TSA-M2: `test_site` 통과 (스크립트 문자열 assert), 버전 0.3.0 -> 0.3.1.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| 선택자 | `*,*::before,*::after` | `:is(html,#cwv)`와 `:is(*,#cwv)` 형태 (::before/::after 포함) | 사용자가 다른 사이트에서도 같은 문제가 안 생기게 해 달라고 요청. `body{...!important}` 같은 사이트 CSS도 이기도록 우선순위를 올림 |

## 검증 결과
- 자체 검증 `test_site: OK`, 시뮬레이터 빌드 성공.
- 시뮬레이터 스크린샷으로 글자 크기 적용 확인 (clien, ppomppu).
- 핀치 확대/축소는 시뮬레이터에서 확인하지 못했고, 2026-11-22 실기기(iPhone 16, iPhone 13 mini)에서 사용자가 글자 크기와 함께 동작을 확인했다. 뽐뿌에서 핀치가 안 된 원인은 viewport가 아닐 수 있어 `ignoresViewportScaleLimits`로 해결되는지 모른다.
- 시뮬레이터 UI 조작이 안 돼서 `-lastSiteID` 인자로 사이트를 바로 열었다 (UserDefaults 인자 도메인).

## 남은 한계
- 인라인 `!important`나 id 선택자 + `!important`로 none을 거는 사이트는 못 덮는다.
- 로고 등 숨김 텍스트도 같이 커져 250% 같은 큰 값에서 헤더가 깨진다 (150%까지는 정상).
- 뽐뿌의 "앱으로 보기" 팝업은 사이트 자체 동작이다.
