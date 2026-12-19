# [INF] 목록 상단 버튼 순서, "설정" 메뉴, 정보(오픈소스 라이선스) 구역

> 구현 메모 (2026-12-19): 고지문은 LICENSE의 문단 안 줄바꿈을 합쳐 보이고, 고지문 함수는 테스트를 위해 `Site.swift`의 `licenseNotice`로 두었다 (impl/INF_impl_claude-opus-5-5.md "계획 대비 변경").

## 1. 목표
목록 화면 상단 버튼과 `...` 메뉴 순서를 바꾸고, "옵션"을 "설정"으로 이름을 바꾸며, 설정 화면 맨 아래에 "정보" 구역을 추가해 오픈소스 라이선스 고지문을 보인다.
- 상단 버튼: 지금 `[편집]        (...) +` -> `(...)        [편집] +` (왼쪽 `...` 메뉴, 오른쪽 편집과 +).
- `...` 메뉴: "옵션" 항목을 맨 아래로 내리고 이름을 "설정"으로 바꾼다. 설정 화면 제목도 "설정".
- 설정 화면 맨 아래 "정보" 구역: 오픈소스 라이선스 고지문.
- 범위 밖: 설정 항목 자체(기본 확대, 조이스틱, iPad 분할 화면)의 동작 변경, CSV 백업 형식 변경, 코드/주석/계획 문서 속 "옵션"이라는 용어 일괄 변경(사용자에게 보이는 문구와 README만 바꾼다).
- 버전: 0.6.0 -> 0.7.0 (기존 기능 개선, minor + 1)

## 2. 전체 흐름
```
목록 화면 (SiteListView)
  상단 왼쪽: (...) 메뉴 [CSV 백업 / CSV 복원 | 기본값으로 초기화 | 설정]
  상단 오른쪽: [iPad 목록 숨기기] [편집] [+]
      |
      +-- "설정" -> 설정 시트 (SettingsView, 제목 "설정")
                    기본 확대 / 조이스틱 / iPad 분할 화면 / 정보(맨 아래)
                                                         +-- 오픈소스 라이선스 -> 고지문 화면
```

## 3. 단계별 상세
### 1) 상단 버튼 순서 (`cwv/CWV/SiteListView.swift` toolbar)
- `ToolbarItem(placement: .navigationBarLeading)`에 `Menu { ... } label: { Image(systemName: "ellipsis.circle") }`를 둔다.
- `ToolbarItemGroup(placement: .navigationBarTrailing)`에 (iPad 분할 화면일 때만) 목록 숨기기 버튼, `EditButton()`, `+` 버튼 순서로 둔다. 목록 숨기기 버튼은 지금처럼 오른쪽 그룹 맨 앞이다 (INF-Q3).
- 목록이 비었을 때의 안내 문구 "오른쪽 위 +로 추가하거나 ... 메뉴에서 기본값으로 초기화하세요"를 `...`가 왼쪽으로 옮겨진 것에 맞게 "오른쪽 위 +로 추가하거나 왼쪽 위 ... 메뉴에서 기본값으로 초기화하세요"로 고친다.

### 2) `...` 메뉴 순서와 이름
- 새 순서: `CSV로 백업`, `CSV에서 복원`, Divider, `기본값으로 초기화`(destructive), Divider, `설정`(gearshape 아이콘).
- `Label("옵션", systemImage: "gearshape")` -> `Label("설정", systemImage: "gearshape")`.
- `SettingsView`의 `.navigationTitle("옵션")` -> `.navigationTitle("설정")`.

### 3) 정보 구역과 라이선스 고지 (`cwv/CWV/SettingsView.swift`)
- `Form`의 마지막(iPad 분할 화면 구역 다음)에 `Section(header: Text("정보"))`를 추가한다.
- 구역 안에 `NavigationLink("오픈소스 라이선스") { LicenseView() }`. 설정 시트는 이미 `CompatNavigation`(iOS 16+ NavigationStack, iOS 15 NavigationView)으로 감싸 있어 `NavigationLink`가 그대로 동작한다.
- `LicenseView`: `ScrollView` 안에 고지문 `Text`(`.font(.footnote)`, `.textSelection(.enabled)`, 좌측 정렬, 여백). 제목 "오픈소스 라이선스", `.inline`.
- 고지문 내용 (INF-Q1): 맨 위 "외부 오픈소스 라이브러리를 사용하지 않습니다." 한 줄, 빈 줄, 이 앱의 MIT 라이선스 전문.
- 출처 (INF-Q2): `project.pbxproj`에 셸 스크립트 빌드 단계 "Copy LICENSE"를 `Stamp build time`과 같은 모양으로 추가한다.
  - `shellScript = "cp \"${SRCROOT}/../LICENSE\" \"${SCRIPT_OUTPUT_FILE_0}\"\n"` (`SRCROOT`는 `cwv/`), `inputPaths = ("$(SRCROOT)/../LICENSE")`, `outputPaths = ("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/LICENSE.txt")`. 타깃의 `buildPhases`에 등록한다. 빌드 설정(Team ID 등)은 건드리지 않고 `git diff`로 확인한다.
  - 앱: `Bundle.main.url(forResource: "LICENSE", withExtension: "txt")`로 읽는다. 읽지 못하면 한 줄 문구 아래 "라이선스 파일을 찾지 못했습니다. 저장소의 LICENSE(MIT)를 참고하세요."를 보인다 (앱이 멈추지 않게).

## 4. 공통 모듈
- 없음. 기존 `CompatNavigation`, `SettingsView` 구조를 그대로 쓴다.

## 5. 구현 구조
- 수정: `cwv/CWV/SiteListView.swift`(toolbar, 빈 목록 안내 문구), `cwv/CWV/SettingsView.swift`(제목, 정보 구역, `LicenseView`), `cwv/Version.xcconfig`(0.7.0), `cwv/README.md`("`...` > 옵션" 표기를 "`...` > 설정"으로, 정보 구역 한 줄 추가).
- 전제 확인 (2026-12-19):
  - 앱은 외부 패키지/라이브러리를 쓰지 않는다: `project.pbxproj`에 `XCRemoteSwiftPackageReference`가 없고, `adblock.json`은 직접 작성한 규칙이다 (UXP 계획: 외부 필터 리스트는 범위 밖). 아이콘(`AppGlyph.swift`, `make_icon.swift`)도 직접 그린 것이다. 따라서 고지 대상은 이 앱 자신의 라이선스(저장소 루트 `LICENSE`, MIT)뿐이다.
  - 프로젝트는 파일 시스템 동기화 그룹(objectVersion 77)이라 `cwv/CWV/` 안의 파일은 자동으로 번들에 들어가지만 저장소 루트 `LICENSE`는 밖에 있다. 빌드 단계 스크립트로 번들에 파일을 쓰는 방식은 이미 `Stamp build time`(`BuildTime.txt`)에서 쓰고 있다.
- 자체 검증: 시뮬레이터 빌드 성공, 시뮬레이터 스크린샷으로 상단 버튼 순서, 메뉴 순서/이름, 설정 화면 정보 구역과 고지문 화면 확인. UI 배치만 바뀌어 `test_site.swift`에 넣을 논리는 없다 (빌드 산출물 `CWV.app/LICENSE.txt`가 저장소 `LICENSE`와 같은지 `cmp`로 확인).

## 6. 결정 사항
- **INF-Q1** 라이선스 고지문에 무엇을 보일까 - [확정] (A) 고지문 맨 위에 "외부 오픈소스 라이브러리를 사용하지 않습니다." 한 줄, 그 아래 이 앱의 MIT 라이선스 전문. (기각: MIT 전문만 / 라이브러리 목록 구조를 미리 만들기 - 지금 항목이 없어 과함)
- **INF-Q2** 고지문 텍스트의 출처 - [확정] (A) 빌드 단계에서 저장소 루트 `LICENSE`를 번들로 복사해 읽는다 (단일 출처, `BuildTime.txt`와 같은 방식). (기각: Swift 문자열 - `LICENSE`와 따로 관리해야 함)
- **INF-Q3** iPad 분할 화면의 "목록 숨기기" 버튼 위치 - [확정] (A) 오른쪽 그룹 맨 앞 `[숨기기] [편집] +` (지금 위치 유지). (기각: 왼쪽 `(...) [숨기기]`)

## 7. 마일스톤
| # | 내용 | 완료 기준 |
| :--- | :--- | :--- |
| INF-M1 | 상단 버튼 순서, `...` 메뉴 순서와 "설정" 이름, 빈 목록 안내 문구 | 시뮬레이터 빌드 성공, 스크린샷에서 `(...)` 왼쪽, `[편집] +` 오른쪽, 메뉴 맨 아래 "설정" |
| INF-M2 | 설정 화면 제목 "설정", 정보 구역과 라이선스 고지 화면 | 스크린샷에서 정보 구역이 맨 아래에 있고, 눌러서 고지문이 보임 |
| INF-M3 | 버전 0.7.0, `cwv/README.md` 갱신, 문자 규칙 검사 | 목록 제목 옆 `v0.7.0`, 검사 출력 없음 |
