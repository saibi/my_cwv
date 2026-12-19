# [WRI] 리뷰 반영

## 2026-12-19 review/WRI_review_codex-gpt-6.3-astra.md

| ID | 판단 | 처리 |
| :--- | :--- | :--- |
| WRI-R1 | 타당 (코드 확인 및 스텁 재현) | [확정] 삭제 전 `embedded.mobileprovision`의 `application-identifier`를 `BUNDLE_ID`/`DEVELOPMENT_TEAM`과 대조해 검증된 정확 일치 프로파일만 삭제하도록 수정, 식별 불가 시 삭제 중단 및 실패 처리 |
| WRI-R2 | 타당 (코드 확인) | [확정] 고정 잠금 파일(`build/wri.lock`)에 `fcntl.flock(LOCK_EX \| LOCK_NB)` 배타 잠금 적용, `load_state()`를 잠금 획득 이후로 이동 |
| WRI-R3 | 타당 (코드 확인) | [확정] `Popen(..., start_new_session=True)`로 실행하고 타임아웃 시 `os.killpg`로 프로세스 그룹 전체 종료(`SIGTERM` 후 필요 시 `SIGKILL`) |
| WRI-R4 | 타당 (코드 확인) | [확정] 상태에 `udid_hash`(SHA-256 앞 16자) 저장 및 변경 시 상태 초기화, 설정 파싱 시 중복 UDID 거부 |
| WRI-R5 | 타당 (코드 확인) | [확정] 알림 본문에서 외부 CLI 원문 제거, 별칭/고정 실패 유형/연속 실패 횟수만 전달 |
| WRI-R6 | 타당 (코드 확인) | [확정] `send_notification()`이 `returncode == 0` 여부를 반환하도록 수정, 성공 시에만 `last_notified` 갱신 |
| WRI-R7 | 타당 (코드 확인) | [확정] `sanitize_device_state()`로 기기별 항목과 숫자 필드를 검증해 손상 항목만 격리 초기화, 전체 JSON 파싱 실패 시 로그 기록 |
| WRI-R8 | 타당 (코드 확인) | [확정] D1 A안: `REFRESH_AFTER_DAYS`, `MIN_FRESH_DAYS=5.0`, `WARN_AFTER_DAYS` 분리 및 비대상 기기 경고 알림 독립 평가 |
| WRI-R9 | 타당 (임시 LaunchAgent 실전 검증) | [확정] 임시 LaunchAgent(`PATH=/usr/bin:/bin:/usr/sbin:/sbin`, `--force`)로 실제 `xcodebuild`/서명/무선 설치/상태 저장 완료 확인 (전체 10초) |
| WRI-R10 | 타당 (코드 확인) | [확정] `case_stale_profile_fails` 스텁이 호출마다 임박 프로파일을 재생성하도록 수정해 실제 `< 5일` 검증 경로를 테스트 |
| WRI-R11 | 타당 (코드 확인) | [확정] `uninstall_agent()`에서 `launchctl bootout` 반환 코드와 미등록 메시지 구분, 실제 해제 실패 시 오류 반환 및 plist 보존 |
| WRI-R12 | 타당 (코드 확인) | [확정] 기기별 로그를 `build/wri_devices/<별칭>.log`로 분리, 대소문자 무시 중복 별칭 거부 |

### 결정
- [확정] **D1 (WRI-R8)** `REFRESH_AFTER_DAYS`, 최소 프로파일 잔여 기간(5일), `WARN_AFTER_DAYS` 관리 방식 -> 결정: A안 (세 기준을 분리 유지하고 비대상 기기에도 경고 임계값 도달 시 알림 전송)

### 검증
- `sh cwv/test_auto_reinstall.sh`: 14/14 `[PASS]`, `ALL WRI TESTS PASSED (14/14)`
- 임시 LaunchAgent(`local.cwv.auto-reinstall-wri-verify`, 최소 `PATH`, `--force`) 실행: 키체인 차단 없이 `xcodebuild` -> 서명 -> 무선 설치 -> `expires_at`/`udid_hash` 기록 성공 (`2026-12-26 06:17 UTC` 만료, 전체 10초)
- ASCII 문자 규칙 검사 및 개인 정보 미포함 검사 통과
