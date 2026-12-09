import SwiftUI

// MARK: - 页面

enum Page: String, CaseIterable, Identifiable {
    case dashboard, buttons, sticks, motion, triggers, vibrations, lights, tester

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard:  return L10n.shared.t("Dashboard")
        case .buttons:    return L10n.shared.t("MappingsText")
        case .sticks:     return L10n.shared.t("SticksText")
        case .motion:     return L10n.shared.t("Motion")
        case .triggers:   return L10n.shared.t("TriggersText")
        case .vibrations: return L10n.shared.t("MotorsText")
        case .lights:     return L10n.shared.t("Lights")
        case .tester:     return L10n.shared.t("Gamepad test")
        }
    }

    var isPadSettings: Bool {
        [.sticks, .motion, .triggers, .vibrations, .lights].contains(self)
    }

    var icon: String {
        switch self {
        case .dashboard:  return "square.grid.2x2.fill"
        case .buttons:    return "circle.grid.cross.fill"
        case .sticks:     return "circle.dotted"
        case .motion:     return "cube.fill"
        case .triggers:   return "chart.bar.fill"
        case .vibrations: return "waveform"
        case .lights:     return "lightbulb.fill"
        case .tester:     return "gamecontroller"
        }
    }

    /// 顶栏里露出导航标签的页面（总览走配置档药丸，不参与）
    static var tabs: [Page] { allCases.filter { $0 != .dashboard && $0 != .tester } }
}

// MARK: - 顶栏

struct TopBar: View {
    @EnvironmentObject var model: AppModel
    let page: Page
    let onNavigate: (Page) -> Void

    var body: some View {
        HStack(spacing: 0) {
            // 无标题栏窗口下左边留给 macOS 的三个交通灯
            logo.padding(.leading, 64).frame(width: 212, alignment: .leading)

            if page == .dashboard {
                profilePills
                    .frame(maxWidth: .infinity)
            } else if page == .tester {
                Text(page.title).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(P.text)
                    .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 0) {
                    bumper("LB", prev: true)
                    navTabs
                    bumper("RB", prev: false)
                }
                .frame(maxWidth: .infinity)
            }

            iconCluster.frame(width: 218, alignment: .trailing).padding(.leading, 8)
        }
        .padding(.horizontal, 12)
        .frame(height: 74)
        .background(P.topBar)
    }

    // MARK: logo

    private var logo: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(Color.white)
                Text("G")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundColor(P.accentDeep)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 0) {
                Text("GAMESIR")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(.white)
                    .tracking(0.6)
                Text("CONNECT")
                    .font(.system(size: 8.5, weight: .heavy))
                    .foregroundColor(P.accent)
                    .tracking(2.4)
            }
        }
    }

    // MARK: 配置档药丸（总览页）

    private var profilePills: some View {
        HStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { i in
                let on = i == model.profile
                Text(profileName(i))
                    .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                    .foregroundColor(on ? .white : P.text2.opacity(0.85))
                    .frame(minWidth: 74)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(on ? Color.white.opacity(0.16) : Color.clear)
                    )
                    .overlay(alignment: .bottom) {
                        if on {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(P.accent)
                                .frame(height: 2)
                                .padding(.horizontal, 6)
                                .offset(y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { Task { await model.switchProfile(i) } }
            }
        }
    }

    private func profileName(_ i: Int) -> String { i < 4 ? "P\(i + 1)" : "Shift" }

    // MARK: 导航

    private var navTabs: some View {
        HStack(spacing: 0) {
            ForEach(Page.tabs) { p in
                let on = p == page
                VStack(spacing: 4) {
                    Image(systemName: p.icon)
                        .font(.system(size: 13, weight: .medium))
                    Text(p.title)
                        .font(.system(size: 10))
                }
                .foregroundColor(on ? .white : P.text2.opacity(0.8))
                .frame(width: 76, height: 74)
                .background(on ? Color.white.opacity(0.10) : Color.clear)
                .overlay(alignment: .bottom) {
                    if on {
                        Rectangle().fill(P.accent).frame(height: 2.5)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { onNavigate(p) }
            }
        }
    }

    /// 驱动里 subpage 顶栏两侧的 LB / RB 小牌子 = 上/下一档
    private func bumper(_ text: String, prev: Bool) -> some View {
        Text(text)
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundColor(P.text2)
            .frame(width: 22, height: 16)
            .background(
                RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.18))
            )
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
            .onTapGesture {
                let n = prev ? (model.profile + 4) % 5 : (model.profile + 1) % 5
                Task { await model.switchProfile(n) }
            }
            .help(prev ? L10n.shared.t("Prev profile") : L10n.shared.t("Next profile"))
    }

    // MARK: 右侧图标组

    private var iconCluster: some View {
        HStack(spacing: 7) {
            languageMenu
            IconButton(icon: "sun.max.fill", help: L10n.shared.t("Light")) { onNavigate(.lights) }
            if page != .tester && !(model.usesT4NProLayout && page.isPadSettings) {
                IconButton(icon: "arrow.up.circle", help: L10n.shared.t("Write pad")) {
                    Task { await model.apply() }
                }
            }
            Button { onNavigate(.tester) } label: {
                Label(L10n.shared.t("Gamepad test"), systemImage: "gamecontroller")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(page == .tester ? .white : P.text2)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(page == .tester ? P.accent : P.iconBG))
            }
            .buttonStyle(.plain)
            .help(L10n.shared.t("Gamepad test"))
            IconButton(icon: "arrow.clockwise", help: L10n.shared.t("Rescan")) {
                model.scheduleScan(after: 0)
            }
            IconButton(icon: "slider.horizontal.3", help: L10n.shared.t("Diagnostics")) {
                model.showDiagnostics = true
            }
            IconButton(icon: "house.fill", help: L10n.shared.t("Back to dashboard")) { onNavigate(.dashboard) }
        }
    }

    /// 照抄驱动设置面板里的 Language 选择器：地球图标 + 当前语言名，点开 12 种语言。
    private var languageMenu: some View {
        let l10n = L10n.shared
        return Menu {
            ForEach(L10n.languages) { lang in
                Button {
                    l10n.set(lang.code)
                } label: {
                    HStack {
                        Text(lang.native)
                        if l10n.code == lang.code {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe")
                    .font(.system(size: 11, weight: .medium))
                Text(l10n.code.uppercased())
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            }
            .foregroundColor(P.text2)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Capsule().fill(P.iconBG))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help(L10n.shared.t("Language"))
    }
}

struct IconButton: View {
    let icon: String
    var help: String = ""
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(hover ? .white : P.text2)
            .frame(width: 26, height: 26)
            .background(
                Circle().fill(hover ? Color.white.opacity(0.22) : P.iconBG)
            )
            .contentShape(Circle())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
            .help(help)
    }
}

// MARK: - 底栏

struct BottomBar: View {
    @EnvironmentObject var model: AppModel
    var page: Page = .dashboard

    var body: some View {
        HStack(spacing: 18) {
            hint("cursorarrow", L10n.shared.t("Click or drag"))
            if model.usesT4NProLayout && page.isPadSettings {
                hint("checkmark", "修改后点击写入并保存")
            } else if !model.usesT4NProLayout {
                hint("checkmark", L10n.shared.t("Live apply"))
            }
            Spacer(minLength: 0)
            if !model.connected {
                HStack(spacing: 6) {
                    Circle().fill(P.accent).frame(width: 5, height: 5)
                    Text(model.offlineStatus)
                        .font(.system(size: 10.5))
                        .foregroundColor(P.text2)
                }
            } else if let info = model.info {
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: 0x3DDC84)).frame(width: 5, height: 5)
                    Text(info.model.isEmpty ? L10n.shared.t("Connected short") : info.model)
                        .font(.system(size: 10.5))
                        .foregroundColor(P.text2)
                    Text("FW \(firmwareVersion(info.fw))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(P.text3)
                }
            }
            Text(model.usesT4NProLayout
                 ? (page.isPadSettings ? "SAPJoy · 机内设置" : L10n.shared.t("SAPJoy onboard mapping"))
                 : (model.configLoaded ? L10n.shared.t("Synced") : "C3 · 0x2B"))
                .font(.system(size: 10.5))
                .foregroundColor(P.text3)
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(
            LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private func firmwareVersion(_ version: Int) -> String {
        guard model.sapJoyController else { return String(version) }
        let minor = (version >> 8) & 0xFF
        return "\(version & 0xFF).\(minor / 10).\(minor % 10)"
    }

    private func hint(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(P.text2)
                .frame(width: 15, height: 15)
                .background(Circle().fill(Color.white.opacity(0.25)))
            Text(text)
                .font(.system(size: 10.5))
                .foregroundColor(P.text2.opacity(0.9))
        }
    }
}

// MARK: - 舞台：手柄图 + 光晕 + 型号

struct PadStage: View {
    var glow: Color? = nil
    var title: String? = nil
    var subtitle: String? = nil
    var scaleLimit: CGFloat = 0.86
    var realistic = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width * scaleLimit
            let h = geo.size.height * scaleLimit
            ZStack {
                RadialGradient(colors: [(glow ?? Color.white).opacity(glow == nil ? 0.06 : 0.55),
                                        (glow ?? Color.white).opacity(0)],
                               center: .center, startRadius: 8, endRadius: max(w, h) * 0.52)
                    .frame(width: w * 1.25, height: h * 1.3)
                    .blur(radius: glow == nil ? 30 : 24)
                VStack(spacing: 10) {
                    PadFaceImage(realistic: realistic)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let title {
                        HStack(spacing: 8) {
                            Text(title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .tracking(0.8)
                            if let subtitle {
                                Text(subtitle)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(P.text2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.white.opacity(0.16)))
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// 只负责把手柄图按比例摆进可用空间
struct PadFaceImage: View {
    @Environment(\.controllerArtwork) private var artwork
    var realistic = false

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / PadArt.imageW, geo.size.height / PadArt.imageH)
            if let ns = (realistic ? artwork.image("front") : nil) ?? PadArt.coverImage {
                Image(nsImage: ns)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: PadArt.imageW * s, height: PadArt.imageH * s)
                    .shadow(color: .black.opacity(0.55), radius: 26, x: 0, y: 14)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
    }
}
