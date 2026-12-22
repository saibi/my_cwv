# [IDA] 구현 노트

- 계획: plan/IDA_plan_claude-opus-5-6.md
- 구현 커밋: b4a41df (브랜치 기준. 병합 뒤에는 `git log --grep '(IDA)' main`으로 찾는다. 리뷰 반영은 review/IDA_refine_*.md)

## 아키텍처
| 파일 | 역할 |
| :--- | :--- |
| `.agents/skills/m_idea/SKILL.md` | my_btpad 원본(커밋 3019bfa) + 루트 main에서 진행, 병합 전 계획까지 ID 확인, 자기 파일만 커밋 |
| `.agents/skills/m_plan/SKILL.md` | 아이디어 ID/파일을 입력으로 받아 같은 ID의 워크트리에서 계획 작성 |
| `.agents/skills/m_merge/SKILL.md` | 인덱스 충돌 때 main에 같은 ID의 행이 있으면 그 자리에서 바꿈 |
| `AGENTS.md`, `plan/README.md`, `README.md` | 단계 표, 상태 흐름, 폴더 안내 |

## 핵심 설계 결정
- 아이디어는 main에 바로 커밋한다 (IDA-Q1) - 새 워크트리는 main에 커밋된 문서만 본다.
- 경로 지정 커밋(`git commit -- <파일>`)을 쓴다 - 루트에 스테이징된 사용자의 다른 변경이 섞이지 않는다.
- 아이디어 커밋 제목을 `(<ID>)`로 끝내지 않는다 - `m_review`가 구현 커밋을 찾는 규칙과 구분한다.

## 진행 기록
- IDA-M1: 원본을 복사하고 고쳤다. 원본과의 diff가 계획 3절 1)의 항목뿐임을 확인했다.
- IDA-M2: `m_plan`, `m_merge`, 문서를 연동했다. `test_merge.sh` 통과.
- IDA-M3: 임시 클론에서 대화 맥락이 없는 별도 에이전트(claude-opus-5-6)가 문서만 보고 `m_idea`(LVT) -> `m_plan LVT` -> main에 다른 아이디어 추가 -> 인덱스 충돌 해결까지 진행했다. 아이디어 커밋 1개에 두 파일만, 루트의 스테이징/수정 상태 보존, 충돌 해결 뒤에도 ID마다 한 행.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| 문자 규칙 검사 명령 | 변경 없음 | `AGENTS.md`의 `git grep`에 `--untracked` 추가 | `git grep`은 추적 중인 파일만 본다. `git add` 전에 검사하면 새 문서가 통째로 빠지는 것을 예행연습에서 확인했다 (기존 스킬도 같은 문제) |
| `m_merge` 충돌 커밋 | 변경 없음 | `git add <파일>` 명시 | 적힌 대로 하면 `unmerged files`로 커밋이 거부됐다 |
| 커밋 안 된 변경 확인 | `git diff HEAD`, `git ls-tree` | `git status --porcelain` | 교차리뷰 IDA-R1, R3: 앞의 두 명령은 상쇄된 스테이징 변경과 고친 문서를 놓친다 |

## 검증 결과
- 별도 에이전트 예행연습(M3) 통과, `sh .agents/skills/m_merge/test_merge.sh` -> `test_merge: OK`.
- 임시 파일로 `--untracked` 검사가 추적 안 된 새 파일의 화살표를 찾는 것을 확인했다.
- 예행연습에서는 사용자 질문에 추천안을 고른 것으로 가정했다. 판정 `[축소하면 가능]`, `[실현 어려움]`과 `보류` 상태에서 `m_plan`으로 가는 경로, codex/agy로 `m_idea`를 실행하는 것은 확인하지 못했다.

## 남은 한계
- 스킬은 세션을 시작한 디렉토리의 것이 로드되므로 `/m_idea`는 main에 병합한 뒤부터 쓸 수 있다.
- 원본에서 온 모호함은 범위 밖이라 그대로 두었다: 기존 대안을 알릴 때 답을 기다리는지, 그 질문이 최대 3개에 드는지.
- my_btpad의 원본과는 따로 관리된다. 한쪽을 고쳐도 다른 쪽에 반영되지 않는다.
