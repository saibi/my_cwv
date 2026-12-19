# [WRI] 다중 기기 무선 자동 재설치

## 1. 목표
무료 Apple 개발자 계정의 7일 만료 전에 Mac의 `LaunchAgent`가 Wi-Fi(`localNetwork`)로 연결된 등록 기기를 자동으로 찾아 CWV 앱을 재설치한다. 우선 iPhone 1대(1단계 검증)로 동작을 확정한 뒤, 설정 파일에 기기를 추가하는 것만으로 여러 iPhone/iPad로 확장할 수 있게 한다.
- 버전: 변경 없음 (`cwv/Version.xcconfig`의 `0.6.0` 유지; 앱 동작을 바꾸지 않고 설치 자동화 스크립트/문서만 추가)
- 범위 밖:
  - 앱 소스 코드 및 서명 정책 변경
  - iPadOS 15/16 이하(iloader USB 수동 설치 대상) 자동화
  - SideStore/AltStore 도입 및 유료 Apple Developer Program 전환
  - 개인 정보(UDID, 시리얼, Team ID, 개인 기기명)의 저장소 커밋

## 2. 전제 검증 (2026-12-19)
- `xcrun devicectl list devices --json-output -`: Wi-Fi로 페어링된 실기기가 유휴 상태일 때는 `transportType: localNetwork`, `tunnelState: disconnected` (`available (paired)`)로 보인다.
- `xcrun devicectl device info details --device <UDID>`: 위 상태의 기기에 실행하면 터널이 자동으로 열리며 `Device State: connected` (`transportType: localNetwork`)로 전환됨을 실기기로 확인했다.
- `xcodebuild -project cwv/CWV.xcodeproj -scheme CWV -showdestinations`: 페어링된 실기기들이 `platform:iOS, arch:arm64` 대상으로 모두 표시됨을 확인했다.
- `~/Library/LaunchAgents` 존재, `/usr/bin/osascript` 사용 가능, `/usr/bin/python3`와 Homebrew `python3` 존재(단 `LaunchAgent` 기본 `PATH`에는 `/opt/homebrew/bin`이 없으므로 스크립트에서 명시적으로 경로를 지정하거나 `/usr/bin/python3`을 써야 한다).
- `LaunchAgent`는 쉘 프로필(`.zshrc` 등)을 읽지 않으므로 `DEVELOPMENT_TEAM`과 `PATH`를 명시적으로 주입해야 한다.
- 로컬 프로비저닝 프로파일 저장 경로(`~/Library/Developer/Xcode/UserData/Provisioning Profiles/*.mobileprovision`)에서 `security cms -D -i`로 `local.saibi.cwv`의 `CreationDate`/`ExpirationDate`를 직접 읽을 수 있음을 확인했다 (확인 결과: 생성 7일 후 만료).
- 기존 개인 스크립트 `cwv/sreinstall.sh`(git 제외)가 기기 목록을 순회하며 `cwv/reinstall.sh <UDID>`를 호출하는 구조를 이미 사용하고 있다.
- 구현 단계에서 추가 검증할 항목: (1) `LaunchAgent` 비대화형 세션에서 키체인 서명 허용 창 없이 `xcodebuild`가 통과하는지 여부, (2) 기존 CWV 프로파일 캐시를 지우고 `-allowProvisioningUpdates`로 다시 빌드했을 때 `ExpirationDate`가 실제로 새 시점 + 7일로 연장되는지 여부.

## 3. 전체 흐름
```text
LaunchAgent (주기적 실행)
  -> 중복 실행 잠금(lock) 획득
  -> 로컬 설정(기기 목록, Team ID, 주기/알림 옵션) 로드
  -> 기기별 상태 파일(마지막 성공 시각, 연속 실패 수) 확인
  -> 재설치 대상 기기만 순회:
       1) xcrun devicectl device info details --device <UDID> 로 무선 깨우기/연결 확인
       2) 연결 실패 시 건너뜀 (만료 임박 기준 초과 시 알림)
       3) 빌드/설치 실행 (CWV.app/embedded.mobileprovision 의 ExpirationDate 검증:
          남은 기간이 5일 미만이면 로컬 CWV 캐시 프로파일 삭제 후 재빌드/재설치)
       4) 성공 시 해당 기기 마지막 성공 시각과 실제 ExpirationDate 갱신
  -> 잠금 해제 및 요약 로그 기록
```

## 4. 단계별 상세
### 1) 로컬 설정 및 기기 목록 (git 제외)
- 개인 값(기기 이름, UDID, `DEVELOPMENT_TEAM`)은 공개 저장소에 절대 커밋하지 않는다.
- 확정된 설정 파일 `cwv/auto_reinstall.conf` (git 제외)에 기기 목록과 `DEVELOPMENT_TEAM`을 두고, 저장소에는 개인 값이 없는 견본 `cwv/auto_reinstall.conf.example`만 커밋한다.
- 첫 검증 대상 기기 1대만 활성 상태로 두고, 검증이 끝나면 주석 해제 또는 줄 추가로 다른 기기를 늘린다.

### 2) 상태 파일 및 중복 실행 방지
- 상태 파일 `build/wri_state.json`(git 제외)에 기기별 마지막 성공 epoch 시각, 실제 `expires_at`(embedded.mobileprovision의 `ExpirationDate` epoch), 마지막 시도 시각, 마지막 결과, 연속 실패 횟수, `last_notified` 시각을 JSON으로 저장한다.
- 마지막 성공 시각/`expires_at`이 없거나 `REFRESH_AFTER_DAYS`(기본 `5`)일 이상 경과(또는 `expires_at`까지 남은 기간이 `7 - REFRESH_AFTER_DAYS` = 2일 이하)한 기기만 재설치 대상으로 삼는다. `LaunchAgent`는 `StartInterval = 3600`(1시간)마다 실행하되, 기준이 지나지 않은 기기는 곧바로 건너뛴다.
- 잠금 디렉터리(`mkdir` 기반 원자적 lock)로 실행 중인 작업이 겹치지 않게 한다.

### 3) 무선 연결 확인 및 재설치
- `xcrun devicectl device info details --device <UDID>`로 기기 연결을 시도하고, 타임아웃 또는 오류 시 미연결로 간주해 건너뛴다.
- `cwv/reinstall.sh <UDID>`를 기기별로 호출해 기존 빌드/서명/설치 로직을 재사용한다 (새 기기 추가 시에도 `-allowProvisioningUpdates`로 프로비저닝 갱신이 확실하다).
- 빌드/설치 후 `build/dev/Build/Products/Debug-iphoneos/CWV.app/embedded.mobileprovision`의 `ExpirationDate`를 읽어 실제 만료일을 검증한다. 만약 캐시된 기존 프로파일이 재사용되어 만료일이 갱신되지 않았으면(남은 기간이 5일 미만이면), `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`(및 구버전 `~/Library/MobileDevice/Provisioning Profiles/`)에서 해당 앱 번들 ID(`local.saibi.cwv`) 프로파일만 골라 삭제한 뒤 `cwv/reinstall.sh <UDID>`를 1회 재실행한다.
- 재실행 후에도 남은 기간이 5일 미만이면 성공으로 간주하지 않고 실패로 기록해 알림을 띄운다 (무한 재시도 방지).
- 기존 `cwv/reinstall.sh`는 `build/reinstall.log`를 매번 덮어쓰므로, 자동 실행 래퍼에서는 기기별 로그(`build/wri_<label>.log`)를 남기거나 실패 시 로그를 복사해 원인을 추적할 수 있게 한다.
- 수동 실행(`sh cwv/reinstall.sh`, `sh cwv/reinstall.sh <UDID>`, `sh cwv/sreinstall.sh`) 호환성을 깨뜨리지 않는다.

### 4) 알림 및 만료 임박 경고
- 실패(빌드/서명/설치 오류, 또는 프로파일 갱신 재시도 후에도 만료일 미연장) 및 만료 임박(`expires_at`까지 1.5일 이하 남음, 또는 `expires_at`이 없을 때 마지막 성공 후 `WARN_AFTER_DAYS=5.5`일 이상 미갱신)일 때만 `osascript -e 'display notification ...'`로 macOS 알림을 보낸다. 성공 시에는 로그 파일에만 기록한다.
- 같은 기기의 중복 알림 스팸을 막기 위해 상태 파일에 `last_notified` 시각을 저장하고 일정 간격(예: 6시간) 이내에는 반복 알림을 생략한다.
- 알림 문구에는 UDID나 Team ID를 넣지 않고 기기 별칭과 상태/경과일만 적는다.

### 5) LaunchAgent 등록/해제 보조
- 저장소에는 개인 경로/환경변수가 들어가지 않은 템플릿과 등록/해제 안내(또는 생성 스크립트)를 둔다.
- 실제 `~/Library/LaunchAgents/<label>.plist`는 로컬에서만 생성하고 `launchctl bootstrap` / `bootout`으로 관리한다.
- 수동 테스트용 `--dry-run`, `--force`, `--device <이름>` 옵션을 지원해 실제 재설치 없이 판정 로직과 특정 기기 1대 검증을 쉽게 한다.

## 5. 공통 모듈
- `cwv/reinstall.sh`: 기존 빌드/설치 로직 재사용 (필요 최소한으로만 수정).
- 새 래퍼 스크립트(예: `cwv/auto_reinstall.sh`): 설정 로드, 잠금, 상태 파일 갱신, 무선 확인, 알림, 로깅 담당.
- 상태 파일 포맷(JSON)과 설정 파일 견본: 개인 값 없이 문서화.
- 자체 검증 테스트(예: `cwv/test_auto_reinstall.sh`): 가짜 `devicectl`/`reinstall.sh`/프로파일 픽스처 스텁으로 쿨다운 판정, 미연결 건너뜀, `ExpirationDate` 미연장 시 캐시 삭제 후 1회 재시도, 성공 시 `expires_at` 갱신, 실패/만료 임박 알림, 잠금 충돌 방지를 검증한다.

## 6. 구현 구조
- 커밋할 파일 (개인 정보 없음):
  - `cwv/auto_reinstall.sh` (자동 재설치 래퍼)
  - `cwv/auto_reinstall.conf.example` (설정 견본)
  - `cwv/test_auto_reinstall.sh` (스텁 기반 자체 검증)
  - `.gitignore` (`cwv/auto_reinstall.conf` 추가)
  - `cwv/README.md` (무선 자동 재설치 섹션 추가)
- 커밋하지 않을 로컬 파일:
  - `cwv/auto_reinstall.conf` (개인 기기 목록 및 `DEVELOPMENT_TEAM`)
  - `~/Library/LaunchAgents/*.plist`
  - 상태 파일 및 로그 파일 (`build/` 아래)
- CLI 초안:
  - `sh cwv/auto_reinstall.sh` (주기 실행용: 기준일 지난 기기만 시도)
  - `sh cwv/auto_reinstall.sh --dry-run` (대상 판정만 출력)
  - `sh cwv/auto_reinstall.sh --force --device <별칭>` (지정 기기 즉시 테스트)
  - `sh cwv/auto_reinstall.sh --install-agent` / `--uninstall-agent` (또는 `cwv/README.md` 명령 안내)

## 7. 결정 사항
- **WRI-Q1** 기기 목록 및 `DEVELOPMENT_TEAM` 설정 파일 위치 - `[확정]` A안: 저장소 안의 git 제외 파일 `cwv/auto_reinstall.conf` 사용, 견본 `cwv/auto_reinstall.conf.example`만 커밋 (기존 `default_page.csv` / `cwv/sreinstall.sh` 패턴과 일치).
- **WRI-Q2** 실행 주기 및 기기별 재설치 기준일 - `[확정]` A안: `StartInterval = 3600`(1시간마다 체크), 기기별 마지막 성공 후 **5일** 경과 시 재설치 시도 (실패/미연결 시 다음 주기에 재시도).
- **WRI-Q3** macOS 알림 정책 - `[확정]` A안: 성공 시 로그만 기록, **빌드/설치 실패 및 만료 임박(마지막 성공 후 5.5일 이상 경과)** 시에만 macOS 알림(`osascript`) 표시 (중복 알림은 기기별 6시간 쿨다운).
- **WRI-Q4** 다중 기기 빌드 방식 - `[확정]` A안: 기기별로 기존 `cwv/reinstall.sh <UDID>` 호출 (기존 스크립트 재사용 및 새 기기 프로비저닝 갱신 안정성 확보).

## 8. 마일스톤
| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| WRI-M1 | 설정 견본/래퍼 스크립트 구현 | `--dry-run`으로 설정 파싱과 대상 판정 확인 |
| WRI-M2 | 자체 검증 테스트 통과 | `sh cwv/test_auto_reinstall.sh`로 쿨다운/만료일 검증 및 캐시 삭제 재시도/실패/알림/잠금 시나리오 전부 통과 |
| WRI-M3 | 1차 실기기(iPhone 1대) 무선 설치 검증 | `--force --device <별칭>`으로 무선 재설치 성공, `embedded.mobileprovision`의 `ExpirationDate` 연장 및 상태 파일 기록 확인 |
| WRI-M4 | `LaunchAgent` 등록 및 비대화형 실행 검증 | `launchctl kickstart`로 수동 트리거 시 키체인 차단 없이 완료 또는 실패 시 알림 확인 |
| WRI-M5 | 다중 기기 확장 확인 및 문서 정리 | `cwv/README.md`에 기기 추가 방법 기록, 개인 정보 커밋 없음(`git diff` 확인) |
