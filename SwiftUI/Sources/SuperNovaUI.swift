import SwiftUI

private let workspaceBlue = Color(hex: 0x96B6E2)
private let workspaceSideGutter: CGFloat = 194

struct SuperNovaHeader: View {
    @EnvironmentObject private var model: AppModel
    let page: Page
    let testing: Bool
    let navigate: (Page) -> Void
    let toggleTest: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragPosition: CGFloat?
    @FocusState private var testButtonFocused: Bool
    @FocusState private var focusedBumper: String?
    @State private var showResetConfirmation = false
    @State private var showResetInstructions = false

    private let tabWidth: CGFloat = 94
    private let tabSpacing: CGFloat = 2
    private let tabInset: CGFloat = 7

    private var tabStride: CGFloat { tabWidth + tabSpacing }
    private var firstTabCenter: CGFloat { tabInset + tabWidth / 2 }
    private var tabs: [Page] {
        model.novaModel == .second ? [.buttons, .sticks, .triggers, .vibrations] : Page.tabs
    }
    private var selectedIndex: Int { tabs.firstIndex(of: page) ?? 0 }

    var body: some View {
        ZStack {
            if testing {
                Text("按键测试")
                    .font(.system(size: 23, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            } else {
                HStack(spacing: 16) {
                    bumper("LB", offset: -1)
                    glassTabs
                    bumper("RB", offset: 1)
                }
            }

            HStack(spacing: 8) {
                Image("GameSirLogo")
                    .resizable().scaledToFit()
                    .frame(width: 126, height: 27)
                    .accessibilityLabel("GameSir Connect")
                Spacer()
                if !testing {
                    Button("还原设置") { showResetConfirmation = true }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.05), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
                }
                testButton
                Menu {
                    Button("总览") { navigate(.dashboard) }
                    Button("重新扫描") { model.scheduleScan(after: 0) }
                    Button("HID 诊断") { model.showDiagnostics = true }
                    Menu("导出适配资料") {
                        ForEach(Array(HIDHub.shared.devices().filter {
                            $0.vendorID == 0x3537 || !ControllerCatalog.matches($0).isEmpty
                        }.enumerated()), id: \.offset) { _, device in
                            Button("\(device.product) · \(device.idString) · UP \(String(format: "%04X", device.usagePage))") {
                                HIDDiagnosticExport.save(device, model: model)
                            }
                        }
                    }
                    Menu(L10n.shared.t("Language")) {
                        ForEach(L10n.languages) { language in
                            Button(language.native) { L10n.shared.set(language.code) }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .fixedSize().accessibilityLabel("更多")
            }
            .font(.system(size: 12))
            .padding(.leading, 30).padding(.trailing, 26)
        }
        .frame(height: 66)
        .padding(.bottom, 85)
        .alert("是否要还原初始设置？", isPresented: $showResetConfirmation) {
            Button("取消", role: .cancel) {}
            Button("查看还原步骤") { showResetInstructions = true }
        } message: {
            Text("还原会清除手柄已保存的自定义功能设置。")
        }
        .sheet(isPresented: $showResetInstructions) {
            VStack(alignment: .leading, spacing: 16) {
                Text("还原手柄设置").font(.headline)
                Text("同时按住手柄的 Home 键和菜单（+）键，直到 Logo 指示灯闪烁。完成后点击「重新读取」同步手柄设置。")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("关闭", role: .cancel) { showResetInstructions = false }
                    Button("重新读取") {
                        showResetInstructions = false
                        model.scheduleScan(after: 0)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(22)
            .frame(width: 380)
        }
    }

    @ViewBuilder
    private var testButton: some View {
        let button = Button(action: toggleTest) {
            Text(testing ? "返回设置" : "按键测试")
                .padding(.horizontal, testing ? 22 : 13)
                .padding(.vertical, 8)
                .background(.white.opacity(0.05), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(.white.opacity(testButtonFocused ? 0.50 : 0.15))
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focused($testButtonFocused)

        if #available(macOS 14.0, *) {
            button.focusEffectDisabled()
        } else {
            button
        }
    }

    private var glassTabs: some View {
        let restingCenter = firstTabCenter + CGFloat(selectedIndex) * tabStride
        let center = dragPosition ?? restingCenter
        let isDragging = dragPosition != nil
        let previewIndex = tabIndex(at: center)
        let stretch = isDragging && !reduceMotion
            ? min(12, abs(center - firstTabCenter - CGFloat(previewIndex) * tabStride) * 0.28) : 0

        return ZStack(alignment: .leading) {
            glassTrack.frame(width: tabInset * 2 + CGFloat(tabs.count) * tabStride - tabSpacing,
                             height: 44 + tabInset * 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            glassLens(dragging: isDragging)
                .frame(width: tabWidth + stretch, height: isDragging && !reduceMotion ? 47 : 44)
                .offset(x: center - (tabWidth + stretch) / 2,
                        y: isDragging && !reduceMotion ? -1.5 : 0)
                .animation(isDragging || reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.71),
                           value: center)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            HStack(spacing: tabSpacing) {
                ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                    Button { navigate(tab) } label: {
                        Text(tab == .buttons ? "按键" : tab.title)
                            .font(.system(size: 13, weight: index == previewIndex ? .semibold : .medium))
                            .foregroundStyle(index == previewIndex ? .white : P.text2)
                            .frame(width: tabWidth, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == page ? .isSelected : [])
                }
            }
            .padding(tabInset)
        }
        .contentShape(Capsule())
        .simultaneousGesture(
            DragGesture(minimumDistance: 5)
                .updating($dragPosition) { value, position, _ in
                    guard tabIndex(at: value.startLocation.x) == selectedIndex else { return }
                    let lastCenter = firstTabCenter + CGFloat(tabs.count - 1) * tabStride
                    position = min(lastCenter, max(firstTabCenter, restingCenter + value.translation.width))
                }
                .onEnded { value in
                    guard tabIndex(at: value.startLocation.x) == selectedIndex else { return }
                    let target = tabIndex(at: restingCenter + value.translation.width)
                    navigate(tabs[target])
                }
        )
    }

    private func tabIndex(at center: CGFloat) -> Int {
        min(tabs.count - 1, max(0, Int(((center - firstTabCenter) / tabStride).rounded())))
    }

    @ViewBuilder
    private var glassTrack: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: .capsule)

        } else {
            Capsule().fill(.ultraThinMaterial)
                .background(Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
        }
    }

    @ViewBuilder
    private func glassLens(dragging: Bool) -> some View {
        if #available(macOS 26.0, *) {
            Color.clear
                .glassEffect(.clear, in: .capsule)
                .shadow(color: .black.opacity(dragging ? 0.34 : 0.15), radius: dragging ? 8 : 3, y: dragging ? 4 : 1)
        } else {
            Capsule().fill(.white.opacity(0.14))
                .overlay(Capsule().strokeBorder(.white.opacity(0.27)))
        }
    }

    @ViewBuilder
    private func bumper(_ label: String, offset: Int) -> some View {
        let outline = RoundedRectangle(cornerRadius: 9)
        let button = Button {
            guard let index = tabs.firstIndex(of: page) else { return }
            navigate(tabs[(index + offset + tabs.count) % tabs.count])
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 42, height: 28)
                .background(.white.opacity(0.05), in: outline)
                .overlay(outline.strokeBorder(.white.opacity(0.13))
                    .overlay(alignment: .bottom) {
                        if focusedBumper == label {
                            Capsule().fill(.white.opacity(0.65)).frame(width: 10, height: 1).padding(.bottom, 4)
                        }
                    })
                .contentShape(outline)
        }
        .buttonStyle(.plain)
        .focused($focusedBumper, equals: label)
        .accessibilityLabel(offset < 0 ? "上一页" : "下一页")

        if #available(macOS 14.0, *) {
            button.focusEffectDisabled()
        } else {
            button
        }
    }
}

struct ControllerBatteryStatus: View {
    @EnvironmentObject private var model: AppModel

    private var symbol: String {
        guard let level = model.batteryPercent else { return "battery.0percent" }
        switch level {
        case 0...10: return "battery.0percent"
        case 11...35: return "battery.25percent"
        case 36...60: return "battery.50percent"
        case 61...85: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    var body: some View {
        if model.connected {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                Text(model.batteryPercent.map { "\($0)%" } ?? "电量未知")
                    .monospacedDigit()
            }
            .font(.system(size: 12))
            .foregroundStyle(P.text2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.batteryPercent.map { "手柄电量 \($0)%" } ?? "手柄电量未知")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.leading, 26)
            .padding(.bottom, 55)
            .allowsHitTesting(false)
        }
    }
}

struct SuperNovaConnectionStatus: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Text(model.connectedDeviceName ?? SAPJoyHardwareProfile.superNova.displayName)
                .opacity(model.connectedDeviceName == nil ? 0 : 1)
                .accessibilityHidden(model.connectedDeviceName == nil)
            connection.frame(minWidth: 86, alignment: .trailing)
        }
        .font(.system(size: 12))
        .foregroundStyle(P.text2)
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, 26)
        .padding(.bottom, 55)
        .allowsHitTesting(false)
    }

    private var connection: some View {
        HStack(spacing: 6) {
            Circle().fill(model.connected ? Color(hex: 0x72D6B1) : P.text3)
                .frame(width: 7, height: 7).accessibilityHidden(true)
            Text(model.connected
                 ? (model.receiverConnection ? "2.4G 已连接" : model.info?.transport == "Bluetooth" ? "蓝牙已连接" : "USB 已连接")
                 : model.receiverInXInputMode ? "XInput 模式 · 再按 M＋Home 切回"
                 : NovaSimulation.enabled ? "模拟连接" : model.novaModel != nil ? "USB · 实验性改键"
                 : model.unsupportedDeviceDetected ? "已检测 · 待适配" : model.statusText)
        }
    }
}

struct SuperNovaWorkspace<Stage: View, Controls: View>: View {
    @ViewBuilder let stage: () -> Stage
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        stage()
            .padding(.bottom, 104)
            .overlay(alignment: .bottom) {
                controls().modifier(SuperNovaCard())
                    .padding(.horizontal, workspaceSideGutter - 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
    }
}

struct SuperNovaAnglePicker: View {
    @Binding var selection: PhotoPadArt.Angle
    var angles: [PhotoPadArt.Angle] = [.front, .rear]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(angles) { angle in option(angle) }
        }
        .padding(3)
        .background(Color(hex: 0x111C2C).opacity(0.9), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(hex: 0x2C3C50)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("手柄视角")
    }

    private func option(_ angle: PhotoPadArt.Angle) -> some View {
        let selected = angle == selection
        return Button {
            selection = angle
        } label: {
            Text(angle.title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : P.text2)
                .frame(width: 66, height: 25)
                .background {
                    if selected {
                        Capsule().fill(Color(hex: 0x26384D))
                            .overlay(Capsule().strokeBorder(Color(hex: 0x465D78)))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SuperNovaStage<Artwork: View>: View {
    @EnvironmentObject private var model: AppModel
    var hasLiveInput = false
    var centerOffset: CGFloat = -24
    @ViewBuilder let artwork: (CGFloat, CGFloat) -> Artwork

    var body: some View {
        GeometryReader { geo in
            let width = min(580, geo.size.width * 0.58, max(0, geo.size.height - 54) * 1.49)
            let height = width / 1.49
            ZStack {
                RadialGradient(colors: [Color(hex: 0x214878), Color(hex: 0x152940), .clear],
                               center: .center, startRadius: width * 0.08, endRadius: width * 0.77)
                    .frame(width: width * 1.54, height: width * 1.54)
                    .scaleEffect(x: 1, y: 0.69)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if model.connected || hasLiveInput {
                    artwork(width, height)
                } else {
                    SuperNovaConnectionGuide()
                        .frame(width: width, height: height)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: centerOffset)
        }
    }
}

private struct SuperNovaConnectionGuide: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let edge = Color(hex: 0x78B5F7)
        ZStack {
            if model.unsupportedDeviceDetected, let image = model.candidateArtwork?.image("front") {
                Image(nsImage: image).resizable().scaledToFit()
                    .opacity(0.16)
                    .accessibilityLabel("待验证型号外观预览")
                    .allowsHitTesting(false)
            } else {
                SuperNovaOutline()
                    .stroke(edge.opacity(0.34), style: StrokeStyle(lineWidth: 8, lineJoin: .round))
                    .blur(radius: 11)
                    .accessibilityHidden(true)
            }
            Text(model.connectionNotice)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(hex: 0xE5EFFF))
                .multilineTextAlignment(.center)
                .lineLimit(5)
                .minimumScaleFactor(0.75)
                .lineSpacing(6)
                .frame(maxWidth: 395)
                .padding(.horizontal, 8)
                .offset(y: -22)
            if model.unsupportedDeviceDetected {
                Button("导出适配资料") { model.showDiagnostics = true }
                    .buttonStyle(.bordered)
                    .offset(y: 90)
            }
        }
    }
}

private struct SuperNovaOutline: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }

        return Path { path in
            path.move(to: p(0.32, 0.047))
            path.addQuadCurve(to: p(0.68, 0.047), control: p(0.50, 0.038))
            path.addCurve(to: p(0.825, 0.084), control1: p(0.678, -0.004), control2: p(0.827, 0.013))
            path.addCurve(to: p(0.947, 0.395), control1: p(0.901, 0.154), control2: p(0.926, 0.268))
            path.addCurve(to: p(0.977, 0.895), control1: p(0.977, 0.55), control2: p(1.023, 0.777))
            path.addCurve(to: p(0.857, 0.977), control1: p(0.953, 0.964), control2: p(0.905, 0.999))
            path.addCurve(to: p(0.728, 0.746), control1: p(0.814, 0.95), control2: p(0.766, 0.811))
            path.addQuadCurve(to: p(0.665, 0.698), control: p(0.704, 0.698))
            path.addLine(to: p(0.335, 0.698))
            path.addQuadCurve(to: p(0.272, 0.746), control: p(0.296, 0.698))
            path.addCurve(to: p(0.143, 0.977), control1: p(0.234, 0.811), control2: p(0.186, 0.95))
            path.addCurve(to: p(0.023, 0.895), control1: p(0.095, 0.999), control2: p(0.047, 0.964))
            path.addCurve(to: p(0.053, 0.395), control1: p(-0.023, 0.777), control2: p(0.023, 0.55))
            path.addCurve(to: p(0.175, 0.084), control1: p(0.074, 0.268), control2: p(0.099, 0.154))
            path.addCurve(to: p(0.32, 0.047), control1: p(0.173, 0.013), control2: p(0.322, -0.004))
            path.closeSubpath()
        }
    }
}

struct SuperNovaCard: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 24).padding(.vertical, 14)
            .frame(maxWidth: 880)
            .background(Color(hex: 0x111C2C), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color(hex: 0x2C3C50)))
    }
}

struct SuperNovaApply: View {
    var enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("应用设置").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? Color(hex: 0x111C2C) : Color(hex: 0xC3D1E3))
                .frame(width: 148, height: 43)
                .background(enabled ? workspaceBlue : Color(hex: 0x27384E), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct SuperNovaPhoto: View {
    @EnvironmentObject private var model: AppModel
    let angle: PhotoPadArt.Angle
    var active: Set<UInt8> = []
    var sample: GamepadSample? = nil
    var previewsDraft = false
    var onSelect: ((UInt8) -> Void)? = nil
    var selectableKeys: Set<UInt8>? = nil

    var body: some View {
        let light = model.superNovaLightBytes(.light, draft: previewsDraft)
        let effect = light.flatMap { $0.count > 2 ? SuperNovaLightEffect(rawValue: $0[2]) : nil }
        if let light, let effect,
           angle != .rear, [.breathing, .colorful, .rainbow, .radar].contains(effect) {
            TimelineView(.animation(minimumInterval: 1.0 / 25)) { context in
                photo(color: color(light, effect, at: context.date))
            }
        } else {
            photo(color: effect.flatMap { mode in light.map { color($0, mode, at: .now) } })
        }
    }

    private func photo(color: Color?) -> some View {
        PhotoPadAngle(angle: angle, active: active, sample: sample, onSelect: onSelect, stripColor: color,
                      selectableKeys: selectableKeys, highlightColor: Color(hex: 0x91C3FF))
    }

    private func color(_ light: [UInt8], _ effect: SuperNovaLightEffect, at date: Date) -> Color {
        guard effect != .off else { return Color(hex: 0x152131) }
        let hsv = model.superNovaLightBytes(.lightColor(4), draft: previewsDraft)
        let speed = 1.0 + Double(light[1]) / 25
        let cycle = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 120) * speed / 8
        let animatedHue = effect == .colorful || effect == .rainbow
        let hue = animatedHue ? cycle.truncatingRemainder(dividingBy: 1) : Double(hsv?[1] ?? 150) / 255
        let saturation = Double(min(hsv?[2] ?? 90, 100)) / 100
        let brightness = Double(min(light[0], 100)) / 100
        let pulse = effect == .breathing || effect == .radar ? 0.18 + 0.82 * (1 + sin(cycle * 2 * .pi)) / 2 : 1
        return Color(hue: hue, saturation: saturation, brightness: brightness * pulse)
    }
}
