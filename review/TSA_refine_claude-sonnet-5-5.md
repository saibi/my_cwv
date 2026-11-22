# [TSA] 리뷰 반영

## 2026-11-22 review/TSA_review_codex-gpt-6.2-astra.md

| ID | 판단 | 처리 |
| :--- | :--- | :--- |
| TSA-R1 | 타당 (`:not(#cwv)`는 id가 cwv인 요소를 제외하므로 `<html id="cwv">`면 전체가 실패하고, 그런 요소는 사이트의 none을 못 덮는다. 선택자 문자열로 확인) | [확정] `:is(html,#cwv)`와 `:is(*,#cwv)`로 교체. 모든 요소에 일치하면서 id 수준 우선순위는 유지 |

### 검증
- `test_site`: `:not(#cwv)`가 없고 `:is(html,#cwv) :is(*,#cwv)::after{...}`가 있는지 assert (회귀 방지).
- 시뮬레이터(iPhone 15 Pro): 새 선택자로 clien/ppomppu 150%가 이전 선택자와 같게 적용됨 (스크린샷).
- 리뷰어가 확인하지 못했다고 한 핀치 제스처는 시뮬레이터에서도 못 보냈다. 실기기 확인이 남아 있다.
