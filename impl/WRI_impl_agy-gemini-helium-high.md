# [WRI] 구현 노트

- 계획: plan/WRI_plan_agy-gemini-helium-high.md
- 구현 커밋: `1c9bf1c` (리뷰 반영 커밋은 review/WRI_refine_*.md)

## 아키텍처
```text
LaunchAgent (local.cwv.auto-reinstall, StartInterval=3600)
  -> cwv/auto_reinstall.sh (/usr/bin/python3 -I 실행)
       |-- 설정 로드: cwv/auto_reinstall.conf (git 제외, 단순 key=value/device 파싱, 중복 별칭/UDID 거부)
       |-- 배타 잠금: build/wri.lock (fcntl.flock LOCK_EX|LOCK_NB)
       |-- 상태 로드: build/wri_state.json (잠금 획득 후 로드, 손상 항목 격리, udid_hash 검증)
       |-- 기기별 순회:
       |     1) 재설치 필요 여부 판정 (--force, 미설치, 경과일 >= 5일, 남은 만료일 <= 2일)
       |        -> 비대상 기기여도 경고 기준(WARN_AFTER_DAYS) 도달 시 알림 전송
       |     2) xcrun devicectl device info details --device <UDID> (무선 깨우기/확인)
       |     3) cwv/reinstall.sh <UDID> 호출 (별도 프로세스 그룹, 타임아웃 시 killpg 정리)
       |     4) CWV.app/embedded.mobileprovision ExpirationDate/application-identifier 검증
       |        -> 남은 기간 < 5일(MIN_FRESH_DAYS)이면 검증된 정확 일치 캐시만 삭제 후 1회 재실행
       |     5) 실패(고정 문구, 외부 원문 미노출) 또는 만료 임박 시 osascript 알림 (성공 시에만 6시간 쿨다운)
       |     6) 기기별 로그(build/wri_devices/<alias>.log) 및 요약 로그(build/wri_history.log) 저장
       +-- 상태 원자적 저장 + 잠금 해제
```

| 파일 | 역할 | 커밋 여부 |
| :--- | :--- | :--- |
| `cwv/auto_reinstall.sh` | 다중 기기 무선 자동 재설치 래퍼 및 LaunchAgent 등록/해제 | 커밋 |
| `cwv/auto_reinstall.conf.example` | 개인 설정 견본 | 커밋 |
| `cwv/test_auto_reinstall.sh` | 가짜 스텁 기반 자체 검증 테스트 | 커밋 |
| `.gitignore` | `cwv/auto_reinstall.conf` 제외 추가 | 커밋 |
| `cwv/README.md` | 무선 자동 재설치 사용법 및 기기 추가 방법 | 커밋 |
| `cwv/auto_reinstall.conf` | 개인 기기 목록 및 Team ID | git 제외 |
| `~/Library/LaunchAgents/local.cwv.auto-reinstall.plist` | macOS 주기 실행 에이전트 | 로컬 전용 |

## 핵심 설계 결정
- POSIX `sh` 진입점 + `/usr/bin/python3 -I` 본문 - `LaunchAgent`의 최소 `PATH`에서도 항상 동작하고 JSON, UTC `plistlib` 만료일 파싱, 원자적 파일 교체를 안전하게 처리하기 위함.
- 설정 파일 `eval`/`source` 금지 - 단순 파싱으로 임의 코드 실행 방지. 별칭은 `^[A-Za-z0-9._-]+$`로 제한해 로그 파일 경로 탈출 방지.
- `osascript` 인자를 `argv`로 전달 - 알림 본문/제목의 따옴표나 특수문자로 인한 스크립트 인젝션 방지.
- 프로파일 캐시 삭제는 `<TEAM_ID>.<BUNDLE_ID>`(Team ID 미지정 시 `.<BUNDLE_ID>`)로 정확히 일치하는 파일만 대상으로 제한.
- `reinstall.sh` 호출 시 `CWV.app/embedded.mobileprovision`이 기존 프로파일로 남아 있으면 캐시 삭제 후 `CWV.app/embedded.mobileprovision`도 함께 지우고 1회 재빌드해 새 프로파일 임베딩을 보장.

## 진행 기록
- WRI-M1: `cwv/auto_reinstall.conf.example`, `cwv/auto_reinstall.sh`, `.gitignore` 구현 완료. `/usr/bin/python3 -I` 최소 `PATH` 환경 동작 확인.
- WRI-M2: `cwv/test_auto_reinstall.sh` 작성 및 7개 시나리오(dry-run, 정상 성공, 만료일 미연장 시 캐시 삭제 재시도, 재시도 후에도 미연장 시 실패/알림, 미연결+만료 임박 알림 쿨다운, 잠금 충돌/죽은 PID 회수, 별칭 경로 탈출 거부) 전체 통과.
- WRI-M3: 로컬 `cwv/auto_reinstall.conf`(chmod 600, git 제외) 작성 후 1차 검증 기기(iPhone 16) 무선 `--force` 실행 성공 (16초). 첫 실행에서 기존 캐시 프로파일(남은 1.20일) 재사용을 감지해 삭제 후 자동 재실행 -> 만료일 `2026-12-26 06:17 UTC`(새 7일)로 연장 및 `build/wri_state.json` 기록 확인.
- WRI-M4: `sh cwv/auto_reinstall.sh --install-agent`로 `~/Library/LaunchAgents/local.cwv.auto-reinstall.plist` 등록 및 `launchctl kickstart -k` 실행 확인 (`runs = 1`, `last exit code = 0`, `build/wri_launchd.log` 정상 기록).
- WRI-M5: `cwv/README.md` 무선 자동 재설치 안내 및 기기 추가 방법 추가, `plan/README.md` 상태 갱신.

## 계획 대비 변경
| 항목 | 계획 | 최종 구현 | 상황과 근본 이유 |
| :--- | :--- | :--- | :--- |
| 프로파일 캐시 삭제 범위 | `local.saibi.cwv` 캐시 프로파일 삭제 | `<TEAM_ID>.<BUNDLE_ID>` 일치 프로파일 + 빌드 산출물 `embedded.mobileprovision` 삭제 | 다른 팀의 동일 번들 프로파일을 잘못 삭제하지 않기 위함과 재빌드 시 새 프로파일 임베딩 보장 |
| `reinstall.log` 병합 | 기기별 로그 복사 | 이번 실행 시작 시각 이후 갱신된 `build/reinstall.log`만 `wri_<alias>.log`에 추가 | 스텁 테스트나 실패 직후 이전 실행의 오래된 로그가 섞이는 것을 방지 |
| 잠금 회수 | `mkdir` 원자적 lock | `lock/pid`에 PID 기록, 죽은 PID이거나 60초 넘은 깨진 잠금만 회수 | 강제 종료/재부팅 후 자동 재설치가 영구 정지되지 않게 하기 위함 |
| LaunchAgent 인자 | 기본 경로 실행 | 기본과 다른 `--config`/`--state`/`--log-dir` 지정 시 plist 인자에 자동 전달 | 커스텀 경로로 운영해도 동일 설정을 유지하도록 함 |

## 검증 결과
- `sh cwv/test_auto_reinstall.sh`: 리뷰 반영 후 14/14 `[PASS]`, `ALL WRI TESTS PASSED (14/14)`
- 실기기 무선 재설치(`--force --device <1차 기기>`): 첫 실행 시 기존 캐시 프로파일(남은 1.20일) 재사용을 감지 -> 캐시 삭제 후 1회 재실행 -> `** BUILD SUCCEEDED **`, `App installed:`, 만료일 `2026-12-26 06:17 UTC`로 연장 확인 (총 16초)
- `--dry-run`: 성공 직후 `[SKIP] ... 마지막 성공 후 0.00일 경과 (갱신 불필요)` 출력 확인
- `launchctl kickstart -k gui/<uid>/local.cwv.auto-reinstall`: `last exit code = 0`, `build/wri_launchd.log` 및 `build/wri_history.log` 기록 확인
- 임시 LaunchAgent(`local.cwv.auto-reinstall-wri-verify`, 최소 `PATH`, `--force`) 실전 검증: 키체인 차단 없이 `xcodebuild` -> 서명 -> 무선 설치 -> `expires_at`/`udid_hash` 기록 성공 (전체 10초, 임시 plist/상태 파일 정리 완료)
- 미검증: 2대 이상 기기 동시 등록 실전 테스트

## 남은 한계
- Mac이 깨어 있고 대상 기기가 같은 Wi-Fi에 있어야 갱신된다.
- iPadOS 15/16 이하 기기는 Xcode 실기기 지원 범위 밖이라 기존 iloader USB 수동 설치를 유지한다.
- 기기별 `reinstall.sh` 호출 구조라 기기가 늘면 총 빌드 시간이 선형으로 늘어난다 (현재 단일 기기 1회 약 6~8초 수준).
