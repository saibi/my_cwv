import SwiftUI

private struct ExternalLink: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct FabPress {
    let start = DispatchTime.now().uptimeNanoseconds
    var maxDisplacement: CGFloat = 0
    var triggeredLongPress = false
    var released = false  // 터치가 끝났거나 취소됨: 다음 입력은 새 터치다 (FBT-R1)
}

struct BrowserView: View {
    @EnvironmentObject var store: SiteStore
    let site: Site
    var closeTitle = "목록으로"  // 분할 화면에서는 "목록 숨기기"/"목록 보이기"
    let onClose: () -> Void
    var onListTap: (() -> Void)?  // 분할 화면에서는 목록을 보이고 사이트 선택도 해제
    var onSwipe: (() -> Void)?  // 첫 페이지 가장자리 스와이프 (없으면 onClose)
    var paneSwipe = false  // 분할 화면: 웹 영역 가장자리 스와이프로 뒤로/앞으로 (SWB)
    @State private var external: ExternalLink?

    @AppStorage("fabCorner") private var corner = FabCorner.bottomTrailing
    @AppStorage(joystickLevelKey) private var joystickLevel = defaultJoystickLevel  // 설정의 조이스틱 감도 단계 (기기별, SNS/FBT)
    @AppStorage(fabLongPressLevelKey) private var longPressLevel = defaultFabLongPressLevel  // 설정의 길게 누름 시간 단계 (기기별, FBP)
    @AppStorage(fabPressModeKey) private var pressMode = FabPressMode.menuOnTap  // 설정의 한 번/길게 누름 동작 방식 (기기별, FBP)
    // 끄는 중의 이동량. @GestureState라 정상 종료뿐 아니라 시스템이 제스처를 취소해도 자동으로 0으로 돌아온다 (JOY-R2).
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.2))) private var drag = CGSize.zero
    @GestureState private var active = false  // 터치 중 (끝나거나 취소되면 false)
    @State private var press: FabPress?
    @State private var longPressWork: DispatchWorkItem?
    @State private var showMenu = false
    @State private var toast: String?  // 놓은 뒤 결과 (1.2초)
    @State private var toastTask: DispatchWorkItem?
    private let fab: CGFloat = 64

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// 조이스틱 최소 이동(기본 약 0.45cm)과 모서리 이동 기준(그 5배). 설정의 감도가 바뀌면 바로 반영된다.
    private var joystick: Double { joystickDistance(isPad: isPad, level: joystickLevel) }
    /// 길게 누름 인식 시간(기본 3단계 0.20초). 설정이 바뀌면 바로 반영된다.
    private var longPressDelay: UInt64 { fabLongPressDelayNanoseconds(forLevel: longPressLevel) }
    /// 버튼은 화면 끝에서 조이스틱 거리 이상 안쪽에 둔다 (버튼 안 어디를 잡아도 끝쪽 방향으로 끌 거리가 남도록). 끝에 붙이면 뒤로/앞으로/글자 작게 중 일부가 안 된다 (JOY-R1, SNS-R1).
    private var margin: CGFloat { CGFloat(fabMargin(joystick: joystick)) }

    var body: some View {
        GeometryReader { g in
            let live = press?.triggeredLongPress == true ? .none : effective(drag, in: g.size)
            ZStack(alignment: alignment) {
                WebView(site: site, onExternal: { external = ExternalLink(url: $0) }, onBack: onSwipe ?? onClose,
                        onTitle: { store.setPageTitle(site.id, $0) }, paneSwipe: paneSwipe)
                if live == .move {  // 놓으면 가는 모서리 표시
                    Circle().strokeBorder(Color.accentColor, lineWidth: 2).frame(width: fab, height: fab)
                        .position(center(target(drag, in: g.size), in: g.size)).allowsHitTesting(false)
                }
                fabButton
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("browser"))
                        .updating($drag) { v, state, _ in state = v.translation }
                        .updating($active) { _, state, _ in state = true }
                        .onChanged { updatePress($0.translation) }
                        .onEnded { endPress($0.translation, in: g.size) })
                    .padding(margin)
                    .offset(press?.triggeredLongPress == false && (press?.maxDisplacement ?? 0) >= fabTapSlop ? drag : .zero)
            }
            .coordinateSpace(name: "browser")
            // 말풍선은 손가락/버튼에 가리지 않게 웹 영역의 가로 중앙, 버튼의 반대쪽(위/아래) 끝에 둔다 (화면 밖으로 나가지 않음, JOY-R3).
            .overlay(alignment: buttonInLowerHalf(in: g.size) ? .top : .bottom) { bubble(live).padding(.vertical, 24) }
            .onChange(of: live) { new in if new != .none { UISelectionFeedbackGenerator().selectionChanged() } }
            .onChange(of: active) { now in
                guard !now, let start = press?.start else { return }
                press?.released = true
                // 정상 종료는 onEnded에서 처리할 시간을 주고, 취소된 터치만 정리한다.
                DispatchQueue.main.async {
                    if press?.start == start { resetPress() }
                }
            }
        }
        .onDisappear(perform: resetPress)
        .sheet(item: $external) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private func updatePress(_ translation: CGSize) {
        if press?.released != false {  // 새 터치. 취소된 터치가 아직 정리되지 않았으면 그 상태를 이어받지 않는다
            longPressWork?.cancel()
            let newPress = FabPress()
            press = newPress
            toastTask?.cancel()
            toast = nil
            let work = DispatchWorkItem {
                guard active, press?.start == newPress.start,
                      let distance = press?.maxDisplacement, fabIsTap(maxDisplacement: distance) else { return }
                press?.triggeredLongPress = true  // 뒤이은 이동과 손 떼기는 무시한다
                performPress(pressMode.longPressRelease, haptic: true)
            }
            longPressWork = work
            let deadline = DispatchTime(uptimeNanoseconds: newPress.start + longPressDelay)
            DispatchQueue.main.asyncAfter(deadline: deadline, execute: work)
        }
        guard press?.triggeredLongPress == false, let current = press else { return }
        let elapsed = DispatchTime.now().uptimeNanoseconds - current.start
        // 타이머 실행이 늦어져 이동 이벤트가 먼저 들어와도, 이전까지 제자리에서 시간이 먼저 도달했다면 길게 누름을 우선한다 (FBP-R1).
        if fabShouldTriggerLongPress(previousMaxDisplacement: current.maxDisplacement, elapsedNanoseconds: elapsed, delayNanoseconds: longPressDelay) {
            longPressWork?.cancel()
            press?.triggeredLongPress = true
            performPress(pressMode.longPressRelease, haptic: true)
            return
        }
        let maximum = max(current.maxDisplacement, hypot(translation.width, translation.height))
        press?.maxDisplacement = maximum
        if !fabIsTap(maxDisplacement: maximum) { longPressWork?.cancel() }
    }

    private func endPress(_ translation: CGSize, in size: CGSize) {
        let completed = press
        resetPress()
        guard let completed, !completed.triggeredLongPress else { return }
        let elapsed = DispatchTime.now().uptimeNanoseconds - completed.start
        let delay = longPressDelay
        if fabShouldTriggerLongPress(previousMaxDisplacement: completed.maxDisplacement, elapsedNanoseconds: elapsed, delayNanoseconds: delay) {
            performPress(pressMode.longPressRelease, haptic: true)
            return
        }
        let maximum = max(completed.maxDisplacement, hypot(translation.width, translation.height))
        switch fabRelease(maxDisplacement: maximum, heldForNanoseconds: elapsed, delayNanoseconds: delay, mode: pressMode) {
        case .list: performPress(.list, haptic: elapsed >= delay)
        case .menu: performPress(.menu, haptic: elapsed >= delay)
        case .drag:
            switch effective(translation, in: size) {
            case .back: navigate(forward: false)
            case .forward: navigate(forward: true)
            case .zoomIn: zoom(0.1)
            case .zoomOut: zoom(-0.1)
            case .move:
                let destination = target(translation, in: size)
                show("버튼 위치: \(destination.title)")
                withAnimation { corner = destination }
            case .none: break
            }
        }
    }

    /// 한 번 누름 또는 길게 누름 동작 실행 (FBT-Q4, FBP-Q2).
    private func performPress(_ release: FabRelease, haptic: Bool = false) {
        if haptic { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        switch release {
        case .list: (onListTap ?? onClose)()
        case .menu: showMenu = true
        case .drag: break
        }
    }

    private func resetPress() {
        longPressWork?.cancel()
        longPressWork = nil
        press = nil
    }

    /// 지금 버튼(끄는 중이면 손가락 위치)이 웹 영역의 아래쪽 절반에 있는지.
    private func buttonInLowerHalf(in size: CGSize) -> Bool {
        center(corner, in: size).y + drag.height > size.height / 2
    }

    private func action(_ t: CGSize, move: Double? = nil) -> FabAction {
        fabAction(dx: t.width, dy: t.height, joystick: joystick, move: move ?? fabMoveDistance(isPad: isPad, level: joystickLevel))
    }

    /// 모서리 이동 거리 이상 끌었어도 가장 가까운 모서리가 지금 모서리면 이동할 곳이 없으므로 방향 동작(뒤로/앞으로/크기)으로 본다.
    /// (이동 기준이 짧아졌을 때 "많이 끌었는데 아무 일도 없는" 구간이 생기지 않게.)
    private func effective(_ t: CGSize, in size: CGSize) -> FabAction {
        let a = action(t)
        return a == .move && target(t, in: size) == corner ? action(t, move: .infinity) : a
    }

    /// 놓은 위치에서 가장 가까운 모서리.
    private func target(_ t: CGSize, in size: CGSize) -> FabCorner {
        let c = center(corner, in: size)
        return .nearest(to: CGPoint(x: c.x + t.width, y: c.y + t.height), in: size)
    }

    private func navigate(forward: Bool) {
        let w = WebCache.view(for: site).web
        if forward ? w.canGoForward : w.canGoBack {
            if forward { w.goForward() } else { w.goBack() }
            show(forward ? "앞으로" : "뒤로")
        } else {
            show(forward ? "앞으로 갈 곳이 없습니다" : "뒤로 갈 곳이 없습니다")
        }
    }

    private func zoom(_ delta: Double) {
        let z = clampZoom(site.zoom + delta)
        store.setZoom(site.id, z)
        show("글자 \(Int((z * 100).rounded()))%")
    }

    /// 결과 말풍선을 1.2초 보인다. 연속 조작에서 이전 것이 새 것을 지우지 않게 취소 가능하게 둔다.
    private func show(_ text: String) {
        toastTask?.cancel()
        toast = text
        let t = DispatchWorkItem { toast = nil }
        toastTask = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: t)
    }

    /// 끄는 중에는 지금 놓으면 일어날 일, 놓은 뒤에는 결과.
    private func bubbleText(_ live: FabAction) -> String? {
        switch live {
        case .back: return "뒤로"
        case .forward: return "앞으로"
        case .zoomIn: return "크게 \(Int((clampZoom(site.zoom + 0.1) * 100).rounded()))%"
        case .zoomOut: return "작게 \(Int((clampZoom(site.zoom - 0.1) * 100).rounded()))%"
        case .move: return "여기로 이동"
        case .none: return toast
        }
    }

    @ViewBuilder private func bubble(_ live: FabAction) -> some View {
        if let text = bubbleText(live) {
            Text(text).font(.caption.weight(.semibold)).foregroundStyle(.white).fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Color.black.opacity(0.75)))
                .allowsHitTesting(false)
        }
    }

    private var alignment: Alignment {
        switch corner {
        case .topLeading: return .topLeading
        case .topTrailing: return .topTrailing
        case .bottomLeading: return .bottomLeading
        case .bottomTrailing: return .bottomTrailing
        }
    }

    private func center(_ c: FabCorner, in size: CGSize) -> CGPoint {
        let o = margin + fab / 2
        let leading = c == .topLeading || c == .bottomLeading, top = c == .topLeading || c == .topTrailing
        return CGPoint(x: leading ? o : size.width - o, y: top ? o : size.height - o)
    }

    private var fabButton: some View {
        ZStack {
            VStack(spacing: 1) {
                Text("A+")
                AppGlyph().frame(width: 24, height: 24)
                Text("A-")
            }
            HStack {
                Image(systemName: "chevron.left")
                Spacer()
                Image(systemName: "chevron.right")
            }
            .padding(.horizontal, 8)
            .environment(\.layoutDirection, .leftToRight)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.primary)
        .frame(width: fab, height: fab)
        .background(.regularMaterial, in: Circle())
        .contentShape(Circle())
        .popover(isPresented: $showMenu) {
            if #available(iOS 16.4, *) {
                menuContent.presentationCompactAdaptation(.popover)
            } else {
                menuContent
            }
        }
        .accessibilityElement()
        .accessibilityLabel(pressMode == .menuOnTap ? "플로팅 메뉴" : "목록으로")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { performPress(pressMode.tapRelease) }
        .accessibilityAction(named: Text(pressMode == .menuOnTap ? "목록으로" : "플로팅 메뉴")) { performPress(pressMode.longPressRelease) }
    }

    /// 플로팅 버튼의 컨텍스트 메뉴.
    private var menuContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            menuItem("A+  크게") { store.setZoom(site.id, site.zoom + 0.1) }
            menuItem("A-  작게") { store.setZoom(site.id, site.zoom - 0.1) }
            menuItem("100%로") { store.setZoom(site.id, 1.0) }
            Text("현재 \(Int((site.zoom * 100).rounded()))%").font(.footnote).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.vertical, 6)
            Divider()
            menuItem("뒤로") { navigate(forward: false) }  // 조이스틱 조작이 어렵거나 VoiceOver일 때의 대안 (JOY-Q4)
            menuItem("앞으로") { navigate(forward: true) }
            Divider()
            menuItem(site.desktop ? "모바일 사이트로 보기" : "데스크톱 사이트로 보기") { store.setDesktop(site.id, !site.desktop) }
            menuItem("Safari에서 열기") {
                UIApplication.shared.open(safariTarget(current: WebCache.view(for: site).web.url, fallback: site.url))
            }
            DisclosureGroup("버튼 위치") {
                ForEach(FabCorner.allCases, id: \.self) { c in
                    Button { showMenu = false; withAnimation { corner = c } } label: {
                        HStack { Text(c.title); Spacer(); if c == corner { Image(systemName: "checkmark") } }
                            .padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            menuItem(closeTitle) { onClose() }
        }
        .frame(width: 240)
        .padding(.vertical, 6)
    }

    private func menuItem(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button { showMenu = false; action() } label: {
            HStack { Text(title); Spacer() }.padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
