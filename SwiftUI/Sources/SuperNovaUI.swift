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

    private let tabWidth: CGFloat = 94
    private let tabSpacing: CGFloat = 2
    private let tabInset: CGFloat = 7

    private var tabStride: CGFloat { tabWidth + tabSpacing }
    private var firstTabCenter: CGFloat { tabInset + tabWidth / 2 }
    private var selectedIndex: Int { Page.tabs.firstIndex(of: page) ?? 0 }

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

            HStack(spacing: 12) {
                Image("GameSirLogo")
                    .resizable().scaledToFit()
                    .frame(width: 126, height: 27)
                    .accessibilityLabel("GameSir Connect")
                Spacer()
                testButton.padding(.leading, 14)
                Menu {
                    Button("总览") { navigate(.dashboard) }
                    Button("重新扫描") { model.scheduleScan(after: 0) }
                    Button("HID 诊断") { model.showDiagnostics = true }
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
    }

    @ViewBuilder
    private var testButton: some View {
        let button = Button(action: toggleTest) {
            Text(testing ? "返回设置" : "按键测试")
                .padding(.horizontal, 22)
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
            glassTrack.frame(width: tabInset * 2 + CGFloat(Page.tabs.count) * tabStride - tabSpacing,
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
                ForEach(Array(Page.tabs.enumerated()), id: \.element) { index, tab in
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
                    let lastCenter = firstTabCenter + CGFloat(Page.tabs.count - 1) * tabStride
                    position = min(lastCenter, max(firstTabCenter, restingCenter + value.translation.width))
                }
                .onEnded { value in
                    guard tabIndex(at: value.startLocation.x) == selectedIndex else { return }
                    let target = tabIndex(at: restingCenter + value.translation.width)
                    navigate(Page.tabs[target])
                }
        )
    }

    private func tabIndex(at center: CGFloat) -> Int {
        min(Page.tabs.count - 1, max(0, Int(((center - firstTabCenter) / tabStride).rounded())))
    }

    @ViewBuilder
    private var glassTrack: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: .capsule)
                .background {
                    Ellipse()
                        .fill(Color(hex: 0x729DD6).opacity(0.48))
                        .frame(width: 315, height: 42)
                        .blur(radius: 20)
                        .offset(x: -56, y: -21)
                }
        } else {
            Capsule().fill(.ultraThinMaterial)
                .background(Color(hex: 0x26364C), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
        }
    }

    @ViewBuilder
    private func glassLens(dragging: Bool) -> some View {
        if #available(macOS 26.0, *) {
            Color.clear
                .glassEffect(.clear.tint(Color(hex: 0xAFCFFF).opacity(dragging ? 0.12 : 0.24)), in: .capsule)
                .shadow(color: .black.opacity(dragging ? 0.34 : 0.15), radius: dragging ? 8 : 3, y: dragging ? 4 : 1)
        } else {
            Capsule().fill(Color(hex: 0x5075A0))
                .overlay(Capsule().strokeBorder(.white.opacity(0.27)))
        }
    }

    private func bumper(_ label: String, offset: Int) -> some View {
        Button {
            guard let index = Page.tabs.firstIndex(of: page) else { return }
            navigate(Page.tabs[(index + offset + Page.tabs.count) % Page.tabs.count])
        } label: {
            Text(label).font(.system(size: 11, weight: .semibold)).frame(width: 42, height: 28)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.13)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(offset < 0 ? "上一页" : "下一页")
    }
}

struct SuperNovaConnectionStatus: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Text("Super Nova")
                .opacity(model.connected ? 1 : 0)
                .accessibilityHidden(!model.connected)
            connection.frame(width: 76, alignment: .trailing)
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
                 ? (model.info?.transport == "Bluetooth" ? "蓝牙已连接" : "USB 已连接")
                 : model.statusText)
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

struct SuperNovaStage<Artwork: View>: View {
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
                artwork(width, height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: -24)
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
