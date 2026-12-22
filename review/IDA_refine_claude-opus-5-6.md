# [IDA] 리뷰 반영

## 2026-12-22 review/IDA_review_codex-gpt-6.3-astra.md

| ID | 판단 | 처리 |
| :--- | :--- | :--- |
| IDA-R1 | 타당 (재현: 스테이징한 뒤 작업 파일에서 되돌린 변경이 경로 지정 커밋 후 사라짐) | [확정] `m_idea` 6에서 쓰기 전에 `git status --porcelain -- plan/README.md`가 비었는지 본다. 상쇄된 변경도 `MM`으로 나온다. 7의 `git diff HEAD` 확인은 이것으로 대체 |
| IDA-R2 | 타당 | [확정] `m_idea`는 커밋 직전에 ID 중복을 다시 확인한다. `m_plan`은 아이디어 입력일 때 ID를 바꾸지 않고, 기존 계획에 그 아이디어 참조 줄이 없으면 건드리지 않고 알린다 |
| IDA-R3 | 타당 (재현: `git ls-tree`는 고친 문서를 통과시킴) | [확정] `git status --porcelain -- idea/<파일>`로 바꿔 새 문서와 고친 문서를 구분한다. 고친 내용은 보여주고 묻는다 |
| IDA-R4 | 타당 | [확정] `m_idea`가 루트로 이동하기 전에 입력 파일을 절대 경로로 바꾼다 |
| IDA-R5 | 일부 타당 | [확정] `test_merge.sh`가 `m_idea`의 커밋 명령을 문서에서 꺼내 파일 범위와 스테이징 보존을 확인한다. 인덱스 행 교체는 [기각]: 명령이 아니라 에이전트가 판단해 편집하는 규칙이라 스크립트로 돌릴 것이 없고, `m_merge` 3의 중복 ID 검사가 결과를 확인한다 |

### 결정
없음 (모두 확실한 문제).

### 검증
- `sh .agents/skills/m_merge/test_merge.sh` -> `test_merge: OK`. `m_idea`의 커밋 명령을 `git commit -a`로 바꾸면 테스트가 실패하는 것을 확인했다.
- 고친 문구로 에이전트 예행연습을 다시 하지는 않았다.
