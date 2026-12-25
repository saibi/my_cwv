import Foundation

// 순수 로직. Foundation만 쓴다 (macOS에서 시뮬레이터 없이 테스트하기 위해). @main을 두지 않는다.

struct Site: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var url: URL
    var zoom: Double = 1.0
    /// 데스크톱 사이트로 볼지 (false면 모바일). 모든 기기에 적용.
    var desktop = false

    private enum CodingKeys: String, CodingKey { case id, name, url, zoom, desktop }

    init(id: UUID = UUID(), name: String, url: URL, zoom: Double = 1.0, desktop: Bool = false) {
        self.id = id; self.name = name; self.url = url; self.zoom = zoom; self.desktop = desktop
    }

    /// 이전 버전에 저장된 목록에는 desktop 키가 없다. 없다고 디코딩이 실패하면 목록 전체가 사라지므로 기본값(모바일)으로 읽는다.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        url = try c.decode(URL.self, forKey: .url)
        zoom = try c.decode(Double.self, forKey: .zoom)
        desktop = try c.decodeIfPresent(Bool.self, forKey: .desktop) ?? false
    }
}

/// 데스크톱 사이트용 User-Agent. 모바일이면 nil (웹뷰 설정의 기본 Safari 모바일 UA를 쓴다).
/// 글자 크기 주입 스크립트. N%는 body에만 걸고, 하위 요소는 모두 inherit !important로 그 값을 물려받게 한다 (TXZ).
/// - 사이트 CSS가 하위 요소(`*`, body)에 text-size-adjust: none을 걸어도 inherit !important가 덮는다 (TSA).
/// - 모든 요소에 N%를 직접 걸면 iOS 27의 WebKit은 선언한 요소마다 N%를 곱해 중첩될수록 커진다 (TXZ, iOS 27.3 실기기 측정).
/// - html이 아니라 body에 거는 이유: iOS 27.3에서 html에 걸면 rem 글자도 N%를 두 번 받았다.
/// `body:is(*,#cwv)`, `:is(*,#cwv)`로 id 수준의 우선순위(id가 cwv인 요소도 제외하지 않음)를 줘서, 사이트가 !important로 none을 걸어도 이긴다.
/// body 규칙은 `body:`로 시작해 `<html id="cwv">`인 페이지에서도 html에 N%가 걸리지 않는다 (TXZ-R1).
/// 같은 id의 사이트 요소를 덮어쓰지 않도록 style 요소만 재사용한다 (TXZ-R3).
func textSizeScript(percent: Int) -> String {
    "(function(){var d=document.documentElement;if(!d)return;var s=document.querySelector('style#cwv-tsa');if(!s){s=document.createElement('style');s.id='cwv-tsa';d.appendChild(s);}"
    + "s.textContent='body:is(*,#cwv){-webkit-text-size-adjust:\(percent)% !important;text-size-adjust:\(percent)% !important}"
    + "body:is(*,#cwv)::before,body:is(*,#cwv)::after,body:is(*,#cwv) :is(*,#cwv),body:is(*,#cwv) :is(*,#cwv)::before,body:is(*,#cwv) :is(*,#cwv)::after"
    + "{-webkit-text-size-adjust:inherit !important;text-size-adjust:inherit !important}';})();"
}

func customUserAgent(desktop: Bool) -> String? {
    desktop ? "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15" : nil
}

/// 백업을 만든 기기. 파일 안 `# device:` 주석으로 남긴다 (파일 이름은 바뀔 수 있어 쓰지 않는다).
enum CSVDevice: String { case iphone, ipad }

/// 백업 기본 파일 이름 (확장자 제외).
func backupFileName(date: String) -> String { "cwv_sites_\(date)" }

/// 첫 데이터 줄 앞의 주석 `# key: 값`들의 값(소문자)을 위에서부터 모은다. 데이터 줄 뒤의 주석은 보지 않는다 (외부 파일).
func csvHeader(_ text: String, key: String) -> [String] {
    var out: [String] = []
    let prefix = key.lowercased() + ":"
    for raw in text.replacingOccurrences(of: "\u{FEFF}", with: "").split(whereSeparator: \.isNewline) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty { continue }
        guard line.hasPrefix("#") else { break }
        let t = line.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
        if t.hasPrefix(prefix) { out.append(t.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)) }
    }
    return out
}

/// `# device: ipad|iphone`. 다른 값은 건너뛰고 다음 줄을 본다 (IPD-R5).
func csvDevice(_ text: String) -> CSVDevice? {
    csvHeader(text, key: "device").lazy.compactMap { CSVDevice(rawValue: $0) }.first
}

// MARK: - iPad 분할 화면 (SPL)

/// 분할 화면에서 목록(사이드바)이 놓이는 쪽.
enum SidebarSide: String { case leading, trailing }

/// 분할 화면 설정을 저장하는 UserDefaults 키 (@AppStorage와 같은 키).
enum SidebarKey {
    static let side = "sidebarSide", width = "sidebarWidth", hidden = "sidebarHidden"
}

let sidebarDefaultWidth = 320.0
let sidebarWidthRange = 240.0...480.0

/// 사이드바 표시 너비: 최소 240, 최대 min(창 폭의 절반, 480). 창이 아주 좁아도 최소는 지킨다 (SPL-Q4).
func clampSidebarWidth(_ w: Double, total: Double) -> Double {
    let maxW = max(min(total * 0.5, sidebarWidthRange.upperBound), sidebarWidthRange.lowerBound)
    return min(max(w, sidebarWidthRange.lowerBound), maxW)
}

/// 분할 화면 설정 (위치, 너비, 숨김). CSV 백업 헤더에 넣고 읽는다 (SPL-Q5).
struct SidebarLayout: Equatable {
    var side = SidebarSide.leading
    var width = sidebarDefaultWidth
    var hidden = false

    /// 파일에서 읽은 값. 없거나 잘못된 키는 nil이라 지금 값을 그대로 둔다.
    struct Partial: Equatable {
        var side: SidebarSide?
        var width: Double?
        var hidden: Bool?
        var isEmpty: Bool { side == nil && width == nil && hidden == nil }
        /// 적용될 항목 이름 (복원 확인창 안내용).
        var summary: String { [side == nil ? nil : "위치", width == nil ? nil : "너비", hidden == nil ? nil : "숨김"].compactMap { $0 }.joined(separator: ", ") }
    }

    static func load(_ d: UserDefaults = .standard) -> SidebarLayout {
        SidebarLayout(side: d.string(forKey: SidebarKey.side).flatMap(SidebarSide.init(rawValue:)) ?? .leading,
                      width: d.object(forKey: SidebarKey.width) as? Double ?? sidebarDefaultWidth,
                      hidden: d.bool(forKey: SidebarKey.hidden))
    }

    static func apply(_ p: Partial, to d: UserDefaults = .standard) {
        if let s = p.side { d.set(s.rawValue, forKey: SidebarKey.side) }
        if let w = p.width { d.set(w, forKey: SidebarKey.width) }
        if let h = p.hidden { d.set(h, forKey: SidebarKey.hidden) }
    }
}

/// 백업 헤더 `# sidebar-side/width/hidden:`. 외부 파일이므로 키마다 값을 검증하고 잘못된 값은 그 키만 무시한다. 너비는 240...480으로 자른다.
func csvSidebar(_ text: String) -> SidebarLayout.Partial {
    SidebarLayout.Partial(
        side: csvHeader(text, key: "sidebar-side").lazy.compactMap { SidebarSide(rawValue: $0) }.first,
        width: csvHeader(text, key: "sidebar-width").lazy.compactMap { Int($0) }.first.map {
            min(max(Double($0), sidebarWidthRange.lowerBound), sidebarWidthRange.upperBound) },
        hidden: csvHeader(text, key: "sidebar-hidden").lazy.compactMap { $0 == "1" ? true : $0 == "0" ? false : nil }.first)
}

/// 데스크톱 설정을 뺀 목록 (다른 기기 백업을 복원할 때의 선택지). 뺀 결과 주소/이름/확대%가 같아진 항목은 첫 항목만 남긴다 (IPD-R3:
/// 남겨 두면 다음 백업/복원에서 합쳐져 항목이 줄어든다).
func withoutDesktop(_ sites: [Site]) -> [Site] {
    var seen = Set<String>()
    return sites.compactMap { site in
        var s = site; s.desktop = false
        return seen.insert(s.url.absoluteString + "\u{0}" + s.name + "\u{0}" + String(s.zoom)).inserted ? s : nil
    }
}

extension Site {
    /// 목록에 보이는 이름: 직접 정한 이름(CSV 제목 포함) > 저장해 둔 페이지 타이틀 > 도메인.
    func displayName(cached: String?) -> String {
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? (cached ?? url.host ?? url.absoluteString) : n
    }
}

/// 페이지 타이틀로 쓸 수 있는 문자열. 비었거나 Cloudflare 확인 화면 제목이면 nil.
func usableTitle(_ raw: String?) -> String? {
    guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty,
          !t.lowercased().hasPrefix("just a moment"), !t.lowercased().hasPrefix("attention required") else { return nil }
    return t
}

/// 첫 페이지의 왼쪽 가장자리 스와이프를 "목록으로"로 볼 기준 (충분히 이동했거나 빠르게 밀었을 때).
func shouldCloseOnEdgeSwipe(translation: Double, velocity: Double) -> Bool {
    translation > 80 || velocity > 500
}

/// 분할 화면에서 웹 영역 스와이프의 결과 (SWB).
enum PaneSwipe { case back, forward }
let paneNativeEdge = 24.0  // 웹뷰가 화면 끝에 닿은 쪽: WebKit 기본 제스처가 쓰는 구역이라 비운다 (이중 이동 방지)
let paneDividerGap = 20.0  // 사이드바 구분선 쪽: 너비 조절 핸들 드래그와 겹치지 않게 비운다

/// 웹 영역 전체에서 시작할 수 있되, 양쪽 가장자리 구역은 비운다 (화면 끝에 닿은 쪽 24pt, 구분선 쪽 20pt).
/// startX는 웹뷰 안의 x, viewMinX/screenWidth는 창 좌표.
func paneStartAllowed(startX: Double, viewWidth: Double, viewMinX: Double, screenWidth: Double) -> Bool {
    let left = viewMinX <= 1 ? paneNativeEdge : paneDividerGap
    let right = screenWidth - (viewMinX + viewWidth) <= 1 ? paneNativeEdge : paneDividerGap
    return startX >= left && startX <= viewWidth - right
}

/// 웹 영역의 가로 스와이프를 뒤로(오른쪽으로 밀기)/앞으로(왼쪽으로 밀기)로 해석한다.
/// 이동량/속도 기준은 paneSwipeDone. 반대로 튕기면(이동량이 모자란데 속도가 반대) 취소다.
func paneSwipe(startX: Double, viewWidth: Double, viewMinX: Double, screenWidth: Double, dx: Double, dy: Double, vx: Double) -> PaneSwipe? {
    guard abs(dx) > abs(dy), paneStartAllowed(startX: startX, viewWidth: viewWidth, viewMinX: viewMinX, screenWidth: screenWidth) else { return nil }
    if dx > 0, paneSwipeDone(translation: dx, velocity: vx) { return .back }
    if dx < 0, paneSwipeDone(translation: -dx, velocity: -vx) { return .forward }
    return nil
}

/// 팬을 시작할지: 가로가 세로의 2배 이상 우세하고 방향이 이동 가능한 쪽(오른쪽으로=뒤로, 왼쪽으로=앞으로)일 때만. 웹 영역 전체에서 인식하므로 세로 스크롤과 구분하려고 우세 기준을 높였다.
/// 방향이 틀린 드래그(예: 왼쪽 끝의 슬라이더를 왼쪽으로)는 웹 콘텐츠의 터치를 취소시키지 않도록 시작하지 않는다 (SWB-R2).
/// dx/dy는 시작부터의 이동량이다. 속도는 천천히 밀면 시작 순간에 작고 흔들려서 방향 판단에 쓰면 빠르게 밀 때만 인식된다.
func paneSwipeStarts(canBack: Bool, canForward: Bool, dx: Double, dy: Double) -> Bool {
    abs(dx) >= 2 * abs(dy) && ((canBack && dx > 0) || (canForward && dx < 0))
}

/// 가장자리 스와이프를 이동으로 인정하는 기준: 천천히 밀어도 되도록 거리 50pt, 또는 그 방향으로 300pt/s.
func paneSwipeDone(translation: Double, velocity: Double) -> Bool {
    translation > 50 || velocity > 300
}

let zoomRange = 0.5...3.0

func clampZoom(_ z: Double) -> Double {
    (min(max(z, zoomRange.lowerBound), zoomRange.upperBound) * 10).rounded() / 10
}

/// 앱을 처음 설치했을 때의 기본 확대% (옵션에서 바꾼다).
let initialDefaultZoom = 1.2

/// CSV의 확대% 토큰("120" 또는 "120%") -> 배율(1.2). 숫자가 아니면 nil. 범위 밖이면 clampZoom으로 맞춘다.
func parseZoomToken(_ raw: String) -> Double? {
    var t = raw.trimmingCharacters(in: .whitespaces)
    if t.hasSuffix("%") { t.removeLast(); t = t.trimmingCharacters(in: .whitespaces) }
    guard !t.isEmpty, t.allSatisfy({ $0.isNumber && $0.isASCII || $0 == "." }), let v = Double(t) else { return nil }
    return clampZoom(v / 100)
}

/// 입력 문자열을 http/https URL로 정규화한다. 허용되지 않으면 nil.
func normalizeURL(_ input: String) -> URL? {
    let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return nil }
    let full = s.contains("://") ? s : "https://" + s
    guard var c = URLComponents(string: full),
          let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
          let host = c.host, !host.isEmpty else { return nil }
    c.scheme = scheme
    return c.url
}

private func bareHost(_ url: URL) -> String {
    let h = (url.host ?? "").lowercased()
    return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
}

/// base 사이트 기준으로 url이 다른 도메인인가. 같은 host, 하위 도메인, www 차이는 내부로 본다.
func isExternal(_ url: URL, base: URL) -> Bool {
    let h = bareHost(url), b = bareHost(base)
    return !(h == b || h.hasSuffix("." + b))
}

/// 기본 페이지 파일이 없거나 유효한 줄이 없을 때 쓰는 항상 접속 가능한 사이트.
func fallbackSites(defaultZoom: Double = 1.0) -> [Site] {
    let u = URL(string: "https://www.google.com")!
    return [Site(id: stableID(for: u), name: "Google", url: u, zoom: clampZoom(defaultZoom))]
}

/// 주소에서 만든 고정 UUID (FNV-1a 64비트 두 개). 기본 페이지를 매 실행 새로 읽어도 글자 크기 등이 같은 사이트에 붙는다.
func stableID(for url: URL) -> UUID {
    func fnv(_ seed: UInt64) -> UInt64 {
        url.absoluteString.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
    }
    let a = fnv(0xcbf29ce484222325), b = fnv(0x84222325cbf29ce4)
    var bytes = [UInt8](repeating: 0, count: 16)
    for i in 0..<8 { bytes[i] = UInt8(truncatingIfNeeded: a >> (8 * UInt64(i))); bytes[8 + i] = UInt8(truncatingIfNeeded: b >> (8 * UInt64(i))) }
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                       bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
}

/// CSV의 데이터 줄: 앞뒤 공백을 지우고 빈 줄과 `#` 주석 줄은 뺀다.
private func csvDataLines(_ text: String) -> [String] {
    text.replacingOccurrences(of: "\u{FEFF}", with: "").split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
}

/// 한 줄을 (주소 문자열, 제목)으로 나눈다. 주소가 따옴표로 시작하면 닫는 따옴표까지가 주소(안의 ""는 "), 아니면 첫 쉼표 앞이 주소.
/// 따옴표가 닫히지 않았거나 닫은 뒤 쉼표 말고 다른 글자가 오면 nil.
private func splitLine(_ line: String) -> (url: String, title: String)? {
    guard line.hasPrefix("\"") else {
        let parts = line.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        return (String(parts[0]), parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : "")
    }
    var url = "", i = line.index(after: line.startIndex)
    while i < line.endIndex {
        if line[i] == "\"" {
            let next = line.index(after: i)
            if next < line.endIndex, line[next] == "\"" { url.append("\""); i = line.index(after: next); continue }
            let rest = line[next...].trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { return (url, "") }
            guard rest.hasPrefix(",") else { return nil }
            return (url, String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
        }
        url.append(line[i])
        i = line.index(after: i)
    }
    return nil
}

/// CSV 형식 버전. 첫 줄이 `# v2` 같은 주석이면 그 번호, 없으면 1 (v1: `주소[,이름]`, v2: `주소,"이름",확대%`, v3: v2 + 레이아웃 칸 `m`/`d`).
let csvCurrentVersion = 3

func csvVersion(_ text: String) -> Int {
    guard let first = text.replacingOccurrences(of: "\u{FEFF}", with: "").split(whereSeparator: \.isNewline).first?.trimmingCharacters(in: .whitespaces),
          first.hasPrefix("#") else { return 1 }
    let t = first.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
    guard t.hasPrefix("v"), let n = Int(t.dropFirst()), n >= 1 else { return 1 }
    return n
}

/// v2 이름 칸의 이스케이프: `\\` -> `\`, `\"` -> `"`. 그 밖의 `\x`는 글자 그대로 둔다.
private func csvEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
}

/// v2/v3: 주소 뒤의 나머지 `"이름"[,확대%[,레이아웃]]`를 (이름, 확대%, 데스크톱)으로 나눈다. 레이아웃 칸(`d`=데스크톱)은 v3만 읽는다. 따옴표가 닫히지 않았거나 닫은 뒤 쉼표 말고 다른 글자가 오면 nil(그 줄은 건너뜀).
/// 따옴표 없이 손으로 쓴 `이름[,확대%]`도 받아 준다 (마지막 쉼표 뒤가 숫자면 확대%).
private func splitNameZoomV2(_ rest: String, version: Int) -> (name: String, zoom: Double?, desktop: Bool)? {
    guard rest.hasPrefix("\"") else {
        guard let comma = rest.lastIndex(of: ","), let z = parseZoomToken(String(rest[rest.index(after: comma)...])) else { return (rest, nil, false) }
        return (rest[..<comma].trimmingCharacters(in: .whitespaces), z, false)
    }
    var name = "", i = rest.index(after: rest.startIndex)
    while i < rest.endIndex {
        let c = rest[i]
        if c == "\\", case let n = rest.index(after: i), n < rest.endIndex, rest[n] == "\"" || rest[n] == "\\" {
            name.append(rest[n]); i = rest.index(after: n); continue
        }
        if c == "\"" {
            let tail = rest[rest.index(after: i)...].trimmingCharacters(in: .whitespaces)
            let name = name.trimmingCharacters(in: .whitespaces)
            if tail.isEmpty { return (name, nil, false) }
            guard tail.hasPrefix(",") else { return nil }
            let f = tail.dropFirst().split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            return (name, parseZoomToken(f[0]), version >= 3 && f.count > 1 && f[1].lowercased() == "d")
        }
        name.append(c); i = rest.index(after: i)
    }
    return nil
}

/// v1은 한 줄에 `주소[,이름]`(첫 쉼표 뒤가 모두 이름, 확대%는 없음), v2는 `주소,"이름",확대%`. 이름이 없으면 name은 빈 문자열(표시할 때 페이지 타이틀, 없으면 도메인). 확대%가 없으면 defaultZoom.
/// 잘못된 줄은 건너뛴다.
/// keepDuplicates가 false(기본 목록)면 같은 주소는 첫 줄만 남긴다. true(백업 복원)면 주소가 같아도 이름이 다르면 모두 남기고
/// (주소, 이름, 확대%, 레이아웃이 모두 같은 줄만 제거) 같은 주소의 두 번째 항목부터는 새 id를 준다.
private func parseSites(_ lines: [String], version: Int, keepDuplicates: Bool = false, defaultZoom: Double) -> [Site] {
    var seenIDs = Set<UUID>(), seenPairs = Set<String>()
    return lines.compactMap { line in
        guard let (urlText, rest) = splitLine(line), let url = normalizeURL(urlText) else { return nil }
        guard let (name, zoom, desktop) = version >= 2 ? splitNameZoomV2(rest, version: version) : (rest, nil, false) else { return nil }
        var id = stableID(for: url)
        if keepDuplicates {
            guard seenPairs.insert(url.absoluteString + "\u{0}" + name + "\u{0}" + String(zoom ?? clampZoom(defaultZoom)) + (desktop ? "d" : "m")).inserted else { return nil }
            if !seenIDs.insert(id).inserted { id = UUID() }
        } else {
            guard seenIDs.insert(id).inserted else { return nil }
        }
        return Site(id: id, name: name, url: url, zoom: zoom ?? clampZoom(defaultZoom), desktop: desktop)
    }
}

/// default_page.csv 해석 (앱 첫 실행과 초기화에 쓰는 기본 목록). 확대%를 쓰려면 첫 줄에 `# v2`가 있어야 한다. 확대%가 없는 줄은 defaultZoom.
func parseDefaultPages(_ text: String, defaultZoom: Double = 1.0) -> [Site] { parseSites(csvDataLines(text), version: csvVersion(text), defaultZoom: defaultZoom) }

/// 목록을 CSV(v3)로: 첫 줄 `# v3`, (기기를 알면) `# device: ipad|iphone`, 한 줄에 `주소,"이름",확대%,m|d` (d=데스크톱 사이트) (이름은 항상 큰따옴표로 감싸고 안의 `\` `"`는 `\`로 이스케이프). 이름이 비어 있으면 titles(사이트 id -> 저장해 둔 페이지 타이틀)의 값을 쓰고, 그것도 없으면 빈 칸.
/// 주소에 쉼표나 따옴표가 있으면 주소를 따옴표로 감싸고(안의 따옴표는 두 개) 손실 없이 보존한다. 이름의 줄바꿈은 공백으로 바꾼다.
func exportCSV(_ sites: [Site], titles: [String: String] = [:], device: CSVDevice? = nil, layout: SidebarLayout? = nil) -> String {
    let lines = sites.map { s -> String in
        var u = s.url.absoluteString
        if u.contains(",") || u.contains("\"") { u = "\"" + u.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var n = s.name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { n = titles[s.id.uuidString] ?? "" }
        n = n.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return "\(u),\"\(csvEscape(n))\",\(Int((s.zoom * 100).rounded())),\(s.desktop ? "d" : "m")"
    }
    let sidebar = layout.map { ["# sidebar-side: \($0.side.rawValue)", "# sidebar-width: \(Int(min(max($0.width, sidebarWidthRange.lowerBound), sidebarWidthRange.upperBound).rounded()))", "# sidebar-hidden: \($0.hidden ? 1 : 0)"] } ?? []
    let header = ["# v\(csvCurrentVersion)"] + (device.map { ["# device: \($0.rawValue)"] } ?? []) + sidebar + ["# CWV site list: one line per site, url,\"name\",zoom%,layout(m=mobile,d=desktop)"]
    return (header + lines).joined(separator: "\n") + "\n"
}

enum CSVImportError: Error, Equatable { case tooLarge, notUTF8, tooManyLines, noValidLines }

struct CSVImport {
    var sites: [Site]
    var skipped: Int  // 잘못된 주소나 중복이라 건너뛴 줄 수
    var device: CSVDevice?  // 백업을 만든 기기 (파일 안 `# device:`, 없으면 nil)
    var sidebar = SidebarLayout.Partial()  // iPad 분할 화면 설정 (파일에 있는 것만)
}

let csvImportMaxBytes = 1_000_000
let csvImportMaxLines = 500

/// 내보내기 전 검사: 가져오기 제한(크기/줄 수)을 넘는 파일은 만들지 않는다. 백업해 놓고 복원할 수 없는 일을 막는다.
func exportCSVChecked(_ sites: [Site], titles: [String: String] = [:], device: CSVDevice? = nil, layout: SidebarLayout? = nil) -> Result<String, CSVImportError> {
    guard sites.count <= csvImportMaxLines else { return .failure(.tooManyLines) }
    let text = exportCSV(sites, titles: titles, device: device, layout: layout)
    return text.utf8.count <= csvImportMaxBytes ? .success(text) : .failure(.tooLarge)
}

/// 파일을 최대 csvImportMaxBytes+1바이트까지만 읽는다 (크기 정보가 없거나 읽는 중 커져도 메모리를 제한).
/// 상한을 넘으면 csvImportMaxBytes+1바이트가 돌아오고 importCSV가 tooLarge로 거부한다.
func readLimited(_ url: URL) -> Data? {
    guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? h.close() }
    return try? h.read(upToCount: csvImportMaxBytes + 1) ?? Data()
}

/// 가져온 CSV 파일 검사와 해석. 외부 파일이므로 크기/줄 수 제한을 두고, 각 줄은 normalizeURL로 검증한다.
func importCSV(_ data: Data, defaultZoom: Double = 1.0) -> Result<CSVImport, CSVImportError> {
    guard data.count <= csvImportMaxBytes else { return .failure(.tooLarge) }
    guard let text = String(data: data, encoding: .utf8) else { return .failure(.notUTF8) }
    let lines = csvDataLines(text)
    guard lines.count <= csvImportMaxLines else { return .failure(.tooManyLines) }
    let sites = parseSites(lines, version: csvVersion(text), keepDuplicates: true, defaultZoom: defaultZoom)
    guard !sites.isEmpty else { return .failure(.noValidLines) }
    return .success(CSVImport(sites: sites, skipped: lines.count - sites.count, device: csvDevice(text), sidebar: csvSidebar(text)))
}

/// Safari로 열 주소: 지금 보는 페이지가 http/https면 그것, 아니면 사이트 기본 주소.
func safariTarget(current: URL?, fallback: URL) -> URL {
    if let c = current, let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https" { return c }
    return fallback
}

/// 사용자가 직접 누른 외부 도메인 링크만 Safari 시트로 보낸다 (리다이렉트, 로그인 흐름 제외).
func opensInSafariSheet(_ url: URL, base: URL, linkActivated: Bool) -> Bool {
    linkActivated && isExternal(url, base: base)
}

/// 플로팅 버튼을 눌러 끌었다가 뗄 때의 동작 (JOY). 왼쪽=뒤로, 오른쪽=앞으로, 위=글자 크게, 아래=글자 작게, 멀리=모서리 이동.
enum FabAction: Equatable { case none, back, forward, zoomIn, zoomOut, move }

/// 플로팅 버튼 터치에서 이 거리(pt) 이상 움직인 적이 한 번이라도 있으면 탭이 아니라 끌기다.
/// 끝 위치가 아니라 움직인 최대 거리로 판단해야 끌었다가 원래 자리로 돌아와 놓은 경우를 탭으로 오인하지 않는다.
let fabTapSlop = 8.0
func fabIsTap(maxDisplacement: Double) -> Bool { maxDisplacement < fabTapSlop }

/// 제자리에서 이 시간 이상 누르면 길게 누르기 (FBT-Q4, LPD-Q1: 9단계, 기본 5단계 = 0.18초).
/// 5단계 시절의 키 "fabLongPressLevel"은 단계의 뜻이 달라 읽지 않는다 (LPD-Q2).
let fabLongPressLevelKey = "fabLongPressLevel9"
let defaultFabLongPressLevel = 5
let fabLongPressLevelSeconds = [0.06, 0.09, 0.12, 0.15, 0.18, 0.21, 0.24, 0.27, 0.30]

/// 저장된 길게 누름 시간 단계를 1...9로 자른다.
func clampFabLongPressLevel(_ level: Int) -> Int { min(max(level, 1), fabLongPressLevelSeconds.count) }

func fabLongPressSeconds(forLevel level: Int) -> Double { fabLongPressLevelSeconds[clampFabLongPressLevel(level) - 1] }

func fabLongPressDelayNanoseconds(forLevel level: Int) -> UInt64 {
    UInt64((fabLongPressSeconds(forLevel: level) * 1_000_000_000).rounded())
}

let fabLongPressDelayNanoseconds: UInt64 = fabLongPressDelayNanoseconds(forLevel: defaultFabLongPressLevel)

enum FabRelease { case list, menu, drag }

/// 플로팅 버튼의 한 번 누름 / 길게 누름 동작 방식 (FBP-Q2). 기기별 UserDefaults에 저장.
let fabPressModeKey = "fabPressMode"
enum FabPressMode: String, CaseIterable {
    case menuOnTap  // 기본: 한 번 누름 = 메뉴, 길게 누름 = 목록
    case listOnTap  // 교체: 한 번 누름 = 목록, 길게 누름 = 메뉴

    var tapRelease: FabRelease { self == .menuOnTap ? .menu : .list }
    var longPressRelease: FabRelease { self == .menuOnTap ? .list : .menu }
}

/// 직전 이벤트까지 제자리(8pt 미만)를 유지한 채 길게 누름 시간이 먼저 도달했는지 판정한다 (FBP-R1).
func fabShouldTriggerLongPress(previousMaxDisplacement: Double, elapsedNanoseconds: UInt64,
                               delayNanoseconds: UInt64 = fabLongPressDelayNanoseconds) -> Bool {
    fabIsTap(maxDisplacement: previousMaxDisplacement) && elapsedNanoseconds >= delayNanoseconds
}

/// 탭/길게 누르기 판정 (FBT, FBP).
func fabRelease(maxDisplacement: Double, heldForNanoseconds: UInt64,
                delayNanoseconds: UInt64 = fabLongPressDelayNanoseconds,
                mode: FabPressMode = .menuOnTap) -> FabRelease {
    guard fabIsTap(maxDisplacement: maxDisplacement) else { return .drag }
    return heldForNanoseconds >= delayNanoseconds ? mode.longPressRelease : mode.tapRelease
}

// MARK: - 조이스틱 감도 (SNS, FBT)

/// 설정의 "조이스틱 감도" 단계 (1=민감 ... 5=둔감). 기기별 UserDefaults에 저장하고 CSV 백업에는 넣지 않는다.
/// 예전 키 joystickCm은 읽지 않는다: 모든 기기가 새 기본값으로 시작한다 (FBT-Q3).
let joystickLevelKey = "joystickLevel"
let defaultJoystickLevel = 3
/// 단계별로 조이스틱이 동작하는 최소 이동 거리(cm) (FBT-Q1).
let joystickLevelCm = [0.25, 0.35, 0.45, 0.55, 0.65]

/// 1cm에 해당하는 pt. 기기 화면 밀도 기준 근사값 (iPhone 약 60pt, iPad 약 52pt).
func joystickPtPerCm(isPad: Bool) -> Double { isPad ? 52 : 60 }

/// 저장된 단계를 1...5로 자른다 (읽을 때마다 거친다).
func clampJoystickLevel(_ level: Int) -> Int { min(max(level, 1), joystickLevelCm.count) }

func joystickCm(forLevel level: Int) -> Double { joystickLevelCm[clampJoystickLevel(level) - 1] }

/// 조이스틱이 동작하는 최소 이동 거리(pt). 기본 3단계(0.45cm)에서 iPhone 27pt, iPad 23pt.
func joystickDistance(isPad: Bool, level: Int = defaultJoystickLevel) -> Double {
    (joystickCm(forLevel: level) * joystickPtPerCm(isPad: isPad)).rounded()
}

/// 이 거리 이상 끌면 버튼 모서리 이동으로 본다: 감도의 5배. 기본에서 약 2.25cm (iPhone 135pt, iPad 117pt).
func fabMoveDistance(isPad: Bool, level: Int = defaultJoystickLevel) -> Double {
    (joystickCm(forLevel: level) * 5 * joystickPtPerCm(isPad: isPad)).rounded()
}

/// 버튼을 웹 영역 가장자리에서 띄우는 여백 = 조이스틱 거리 (기본 여백 16pt 아래로는 줄이지 않는다).
/// 손가락은 화면 밖으로 못 나가므로 끝에 가까우면 끝쪽 방향의 기준 거리에 닿을 수 없다 (JOY-R1).
/// 여백이 조이스틱 거리 이상이면 버튼 안 어디(중심에서 반지름 이내)를 잡고 시작해도 끝까지 거리가 조이스틱 거리 이상 남는다 (SNS-R1).
func fabMargin(joystick: Double) -> Double { max(16, joystick) }

/// 손을 뗀 위치(시작부터의 이동량 dx, dy)로 동작을 정한다. 튕기는 속도는 쓰지 않는다.
/// move 이상이면 모서리 이동, 최대축 이동이 joystick 미만이면(돌아온 경우 포함) 없음, 그 사이는 더 많이 움직인 축이 방향.
func fabAction(dx: Double, dy: Double, joystick: Double, move: Double) -> FabAction {
    if hypot(dx, dy) >= move { return .move }
    guard max(abs(dx), abs(dy)) >= joystick else { return .none }
    if abs(dx) >= abs(dy) { return dx < 0 ? .back : .forward }
    return dy < 0 ? .zoomIn : .zoomOut
}

/// 플로팅 버튼이 붙는 모서리.
enum FabCorner: String, CaseIterable {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    var title: String {
        switch self {
        case .topLeading: return "왼쪽 위"
        case .topTrailing: return "오른쪽 위"
        case .bottomLeading: return "왼쪽 아래"
        case .bottomTrailing: return "오른쪽 아래"
        }
    }

    /// 화면 크기 size 안의 점 p에서 가장 가까운 모서리 (화면 중심 기준 사분면).
    static func nearest(to p: CGPoint, in size: CGSize) -> FabCorner {
        let top = p.y < size.height / 2, leading = p.x < size.width / 2
        switch (top, leading) {
        case (true, true): return .topLeading
        case (true, false): return .topTrailing
        case (false, true): return .bottomLeading
        case (false, false): return .bottomTrailing
        }
    }
}

/// 오픈소스 라이선스 화면의 고지문 (INF). 빌드 단계 "Copy LICENSE"가 저장소 루트 LICENSE를 번들에 LICENSE.txt로 넣는다 (INF-Q2).
/// 외부 라이브러리가 없다는 한 줄을 앞에 붙이고 (INF-Q1), LICENSE의 80자 줄바꿈은 문단 안에서 공백으로 합쳐 화면 폭에 맞게 흐르게 한다.
func licenseNotice(_ license: String?) -> String {
    let body = license.map { text in
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n\n").map { $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n\n")
    }
    return "외부 오픈소스 라이브러리를 사용하지 않습니다.\n\n" + (body ?? "라이선스 파일을 찾지 못했습니다. 저장소의 LICENSE(MIT)를 참고하세요.")
}
