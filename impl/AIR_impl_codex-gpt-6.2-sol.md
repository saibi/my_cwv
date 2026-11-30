# [AIR] 구현 노트

- 계획: plan/AIR_plan_codex-gpt-6.2-sol.md
- 구현 커밋: bb6a28b (리뷰 반영 커밋은 review/AIR_refine_*.md)

## 아키텍처

하나의 CWV 타깃에서 iOS/iPadOS 15.0 이상을 빌드한다. 목록, 편집, 옵션 화면은 내비게이션 컨테이너의 OS별 선택을 공유한다. 플로팅 버튼은 모든 OS에서 같은 단조 시계와 예약 작업을 사용한다. Air 2는 Release IPA를 iloader로 서명해 USB 설치한다.

## 핵심 설계 결정

- iOS 15에는 스택 스타일의 `NavigationView`를 적용하고, iOS 16 이상에는 같은 화면을 `NavigationStack`으로 제공한다.
- 메뉴 예약과 놓기 판단은 모두 `DispatchTime`의 단조 나노초와 공통 300ms 기준을 사용한다. 작업 취소와 터치 시작 시각 확인으로 이전 터치가 메뉴를 다시 열지 않게 한다.

## 진행 기록

- AIR-M1: 최소 배포 대상을 15.0으로 바꾸고 내비게이션, 툴바, 팝오버 및 플로팅 버튼을 호환 API로 연결했다. `test_site: OK`와 iOS 시뮬레이터 빌드를 확인했다.
- AIR-M2: Release IPA의 앱 버전 0.5.0, 최소 OS 15.0, Mach-O `minos 15.0`과 arm64를 검증했다. iloader 2.4.3으로 USB 설치한 뒤 Air 2의 사용자 앱 목록에서 CWV 0.5.0을 확인했다.

## 계획 대비 변경

- 구현 전에 버전 0.4.0을 확인하고 계획대로 0.5.0으로 올렸다.

## 검증 결과

- `test_site: OK`. 299/300/301ms와 이동량 경계, 드래그 후 원점 복귀를 포함한다.
- `sh cwv/make_ipa.sh`와 프로젝트의 iOS 시뮬레이터 빌드 성공. Air 2는 USB 기기 조회에서 iPadOS 15.8.8로 확인했다.

## 남은 한계

- Air 2에서 설치 목록을 확인했다. Xcode 27.2의 실기기 지원 범위 밖이며 `idevicedebug`로 구동할 개발자 디스크 이미지도 현재 환경에 없어, 실기기 실행과 터치 확인은 iPad 화면에서 진행한다.
