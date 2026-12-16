import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var l10n = L10n.shared
    @State private var page: Page = .dashboard
    @State private var testerReturnPage: Page = .buttons

    init() {
        // 便于截图验收：--page=buttons 之类直接落到指定面板
        if let arg = CommandLine.arguments.first(where: { $0.hasPrefix("--page=") }),
           let p = Page(rawValue: String(arg.dropFirst("--page=".count))) {
            _page = State(initialValue: p)
        } else if Bundle.main.bundleIdentifier?.hasPrefix("com.hung.gamesir.t4npro") == true {
            _page = State(initialValue: .buttons)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if usesWorkspace {
                SuperNovaHeader(page: page,
                                testing: page == .tester, navigate: navigate,
                                toggleTest: { navigate(page == .tester ? testerReturnPage : .tester) })
            } else {
                TopBar(page: page, onNavigate: navigate)
            }

            pageContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if page != .tester && !usesWorkspace { BottomBar(page: page) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if usesWorkspace { Color(hex: 0x0C121D).ignoresSafeArea(edges: .top) }
            else { P.bg }
        }
        .modifier(WorkspaceTitlebar(enabled: usesWorkspace))
        .overlay {
            if usesWorkspace {
                SuperNovaConnectionStatus()
                ControllerBatteryStatus()
            }
        }
        .task(id: model.connected) {
            guard model.connected else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { return }
                guard !Task.isCancelled else { return }
                await model.refreshBattery()
            }
        }
        .task(id: model.connected && model.sapJoyHardware == .superNova) {
            guard model.connected, model.sapJoyHardware == .superNova else { return }
            await model.readSAPJoyPanels([.light, .lightColor(4)], reportStatus: false)
        }
        .overlay(alignment: .bottom) { toastLayer }
        .sheet(isPresented: $model.showDiagnostics) {
            DiagnosticsView().environmentObject(model)
        }
        .environment(\.controllerArtwork, PhotoPadArt.artwork(for: model.sapJoyHardware ?? .superNova))
        .onChange(of: model.novaModel) { nova in
            if nova == .second && (page == .motion || page == .lights) { navigate(.buttons) }
        }
        .preferredColorScheme(.dark)
        .id(l10n.code)
    }

    private func navigate(_ destination: Page) {
        if destination == .tester && Page.tabs.contains(page) { testerReturnPage = page }
        page = destination
    }

    private var usesWorkspace: Bool { model.usesT4NProLayout && (Page.tabs.contains(page) || page == .tester) }

    @ViewBuilder
    private var pageContent: some View {
        if model.novaModel == .second && page.isPadSettings {
            Nova2SettingsPage(page: page).id(page)
        } else if model.usesT4NProLayout && page.isPadSettings {
            SAPJoySettingsPage(page: page).id(page)
        } else {
            switch page {
            case .dashboard:  DashboardPage(onNavigate: { page = $0 })
            case .buttons:
                if let nova = model.novaModel { NovaMappingPage(model: nova).id(nova.rawValue) }
                else { ButtonsPage() }
            case .sticks:     SticksPage()
            case .motion:     MotionPage()
            case .triggers:   TriggersPage()
            case .vibrations: VibrationsPage()
            case .lights:     LightsPage()
            case .tester:     GamepadTestPage(workspaceStyle: usesWorkspace)
            }
        }
    }

    private var toastLayer: some View {
        Group {
            if let text = model.toast {
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.black.opacity(0.72))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
                            )
                    )
                    .padding(.bottom, 52)
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
    }
}

private struct WorkspaceTitlebar: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbarBackgroundVisibility(enabled ? .hidden : .automatic, for: .windowToolbar)
        } else {
            content.toolbarBackground(enabled ? .hidden : .automatic, for: .windowToolbar)
        }
    }
}

// MARK: - 诊断

struct DiagnosticsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.shared.t("HID diagnostics"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(P.text)
                Spacer()
                Text(model.connected ? "\(L10n.shared.t("Connected short")) · \(model.modeLabel)" : model.offlineStatus)
                    .font(.system(size: 10.5))
                    .foregroundColor(model.connected ? P.accent : P.text3)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            SoftDivider()

            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.diagnostics.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(line.hasPrefix("✓") ? P.accent : P.text2)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }

            SoftDivider()

            HStack(spacing: 8) {
                GhostDarkButton(title: L10n.shared.t("Clear channel cache")) {
                    model.clearComboCache()
                    model.scheduleScan(after: 0)
                }
                GhostDarkButton(title: L10n.shared.t("Rescan")) { model.scheduleScan(after: 0) }
                Menu("导出适配资料") {
                    ForEach(Array(HIDHub.shared.devices().filter { $0.vendorID == 0x3537 || !ControllerCatalog.matches($0).isEmpty }.enumerated()), id: \.offset) { _, device in
                        Button("\(device.product) · \(device.idString) · UP \(String(format: "%04X", device.usagePage))") {
                            HIDDiagnosticExport.save(device, model: model)
                        }
                    }
                }
                Spacer(minLength: 0)
                GhostDarkButton(title: L10n.shared.t("Close")) { dismiss() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 620, height: 440)
        .background(P.bg)
        .preferredColorScheme(.dark)
    }
}
