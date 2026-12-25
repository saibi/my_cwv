import SwiftUI

func zoomStepper(_ title: String, _ zoom: Binding<Double>) -> some View {
    Stepper("\(title) \(Int((zoom.wrappedValue * 100).rounded()))%", value: Binding(get: { zoom.wrappedValue }, set: { zoom.wrappedValue = clampZoom($0) }),
            in: zoomRange, step: 0.1)
}

struct SettingsView: View {
    @EnvironmentObject var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SidebarKey.side) private var side = SidebarSide.leading
    @AppStorage(SidebarKey.width) private var sidebarWidth = sidebarDefaultWidth
    @AppStorage(joystickLevelKey) private var joystickLevel = defaultJoystickLevel
    @AppStorage(fabLongPressLevelKey) private var longPressLevel = defaultFabLongPressLevel
    @AppStorage(fabPressModeKey) private var pressMode = FabPressMode.menuOnTap

    private var joystickText: String {
        "\(clampJoystickLevel(joystickLevel))단계 (\(String(format: "%.2f", joystickCm(forLevel: joystickLevel)))cm)"
    }

    private var longPressText: String {
        "\(clampFabLongPressLevel(longPressLevel))단계 (\(String(format: "%.2f", fabLongPressSeconds(forLevel: longPressLevel)))초)"
    }

    private var isJoystickDefault: Bool {
        clampJoystickLevel(joystickLevel) == defaultJoystickLevel
            && clampFabLongPressLevel(longPressLevel) == defaultFabLongPressLevel
            && pressMode == .menuOnTap
    }

    var body: some View {
        CompatNavigation {
            Form {
                Section(footer: Text("새로 추가하는 사이트와, 확대%가 없는 CSV 줄에 적용됩니다. 이미 있는 사이트는 바뀌지 않습니다.")) {
                    zoomStepper("기본 확대", $store.defaultZoom)
                }
                Section(header: Text("조이스틱"), footer: Text("플로팅 버튼을 누른 채 감도 거리 이상 끌었다 놓으면 뒤로/앞으로/글자 크기가 동작합니다. 모서리 이동은 5배 거리입니다. 제자리에서 길게 누름 시간 이상 누르면 길게 누름 동작이 실행됩니다. 설정은 기기마다 따로 저장됩니다.")) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("감도")
                            Spacer()
                            Text(joystickText).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(get: { Double(clampJoystickLevel(joystickLevel)) }, set: { joystickLevel = clampJoystickLevel(Int($0.rounded())) }),
                               in: 1...Double(joystickLevelCm.count), step: 1) {
                            Text("조이스틱 감도")
                        } minimumValueLabel: {
                            Text("민감").font(.caption)
                        } maximumValueLabel: {
                            Text("둔감").font(.caption)
                        }
                        .accessibilityValue(joystickText)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("길게 누름 시간")
                            Spacer()
                            Text(longPressText).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(get: { Double(clampFabLongPressLevel(longPressLevel)) }, set: { longPressLevel = clampFabLongPressLevel(Int($0.rounded())) }),
                               in: 1...Double(fabLongPressLevelSeconds.count), step: 1) {
                            Text("길게 누름 시간")
                        } minimumValueLabel: {
                            Text("짧게").font(.caption)
                        } maximumValueLabel: {
                            Text("길게").font(.caption)
                        }
                        .accessibilityValue(longPressText)
                    }
                    Picker("누름 동작", selection: $pressMode) {
                        Text("한 번: 메뉴 / 길게: 목록").tag(FabPressMode.menuOnTap)
                        Text("한 번: 목록 / 길게: 메뉴").tag(FabPressMode.listOnTap)
                    }
                    Button("조이스틱 기본값으로") {
                        joystickLevel = defaultJoystickLevel
                        longPressLevel = defaultFabLongPressLevel
                        pressMode = .menuOnTap
                    }
                    .disabled(isJoystickDefault)
                }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Section(header: Text("iPad 분할 화면"), footer: Text("넓은 화면에서 목록과 사이트를 같이 보입니다. 너비는 목록과 사이트 사이의 경계를 끌어서 바꿉니다.")) {
                        Picker("목록 위치", selection: $side) {
                            Text("왼쪽").tag(SidebarSide.leading)
                            Text("오른쪽").tag(SidebarSide.trailing)
                        }.pickerStyle(.segmented)
                        Button("목록 너비 기본값으로 (\(Int(sidebarDefaultWidth))pt)") { sidebarWidth = sidebarDefaultWidth }
                            .disabled(sidebarWidth == sidebarDefaultWidth)
                    }
                }
                Section(header: Text("정보")) {
                    NavigationLink("오픈소스 라이선스") { LicenseView() }
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
    }
}

struct LicenseView: View {
    private let text = licenseNotice(Bundle.main.url(forResource: "LICENSE", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) })

    var body: some View {
        ScrollView {
            Text(text).font(.footnote).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .navigationTitle("오픈소스 라이선스")
        .navigationBarTitleDisplayMode(.inline)
    }
}
