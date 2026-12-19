# [TXZ] 리뷰 반영

## 2026-12-19 review/TXZ_review_codex-gpt-6.3-astra.md

| ID | 판단 | 처리 |
| :--- | :--- | :--- |
| TXZ-R1 | 타당 (`:is(body,#cwv)`가 `<html id="cwv">`에도 일치함을 선택자로 확인) | [확정] body 규칙을 `body:is(*,#cwv)`로 시작하게 바꿨다 (id 수준 우선순위는 유지). iPhone 16(iOS 27.3)에서 `<html id="cwv">` 페이지의 2rem 글자가 110%에서 35.2px(= 32 x 1.1)로, html 규칙 없이 정확함을 측정 |
| TXZ-R2 | 타당 (body 자신의 ::before/::after가 선택자에 없음) | [확정] `body:is(*,#cwv)::before`, `::after`를 inherit 규칙에 추가 |
| TXZ-R3 | 타당 (기존 TSA 코드부터 있던 문제, `getElementById` 결과의 종류를 확인하지 않음) | [확정] `document.querySelector('style#cwv-tsa')`로 앱의 style 요소만 재사용. 사이트의 `<div id="cwv-tsa">keep</div>`가 두 번 적용해도 그대로 남고 style은 하나임을 iOS 27.3과 17.2에서 측정 |
| TXZ-R4 | 타당 (`::before` 선택자를 지워도 기존 검사가 통과) | [확정] `test_site`에서 스크립트의 CSS 전체(선택자 목록 포함)를 그대로 비교하고, `getElementById`/`:is(body`/`html`이 없는지 검사 |

### 검증
- `build/test_site` OK, 시뮬레이터 빌드 성공.
- 임시 측정 빌드(커밋하지 않음)로 다시 쟀다: iOS 27.3 iPhone 16과 iOS 17.2 시뮬레이터에서 측정 페이지(기본, html id=cwv, 사이트 none, 같은 id의 div)와 GeekNews, damoang을 110%/150%로 열었다. 앞선 측정과 비율이 같았다. 다만 iOS 27.3의 damoang 150%는 이번에 가로로 넘쳤다(467 > 393). 앞선 측정에서는 넘치지 않았으므로 페이지 내용에 따라 달라지는 것으로 보고 구현 노트 "남은 한계"에 적었다. 측정 뒤 iPhone 16에는 정상 빌드를 다시 설치했다.
- 앱 동작을 같은 기능 안에서 고친 것이라 버전은 0.7.1을 유지한다 (AGENTS.md "버전 관리").
