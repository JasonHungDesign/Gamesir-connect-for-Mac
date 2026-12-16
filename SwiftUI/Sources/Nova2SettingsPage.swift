import SwiftUI

struct Nova2SettingsPage: View {
    let page: Page
    @StateObject private var settings = NovaSettings()
    private var axes: [NovaAxis] { settings.axes }
    private var motors: [UInt8] { settings.motors }
    private var curve: [UInt8]? { settings.curve(side) }
    private var hasRange: Bool { simulated || settings.hasRange(side) }
    @State private var side = 0
    @State private var details = false
    @State private var sample: GamepadSample?
    @State private var monitor = NovaInputMonitor()
    @State private var testing = false
    private var simulated: Bool { NovaSimulation.enabled }
    private var isLeft: Bool { side == 0 }

    var body: some View {
        SuperNovaWorkspace {
            SuperNovaStage(hasLiveInput: true) { width, height in
                ZStack {
                    PhotoPadAngle(angle: page == .triggers ? .oblique : .front,
                                  active: highlighted, onSelect: page == .vibrations ? nil : select,
                                  selectableKeys: page == .sticks ? [6, 9] : [5, 8],
                                  highlightColor: Color(hex: 0x91C3FF))
                        .environment(\.controllerArtwork, PhotoPadArt.nova(.second))
                        .frame(width: width, height: height)
                    if page == .vibrations {
                        WorkspacePanel.motorMarkers(sample: sample, width: width, height: height)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .leading) {
                    if page == .triggers && (simulated || curve != nil) {
                        WorkspacePanel.response(simulated ? "扳机响应 · 模拟" : "扳机响应", points: points).padding(.leading, 42)
                    }
                }
                .overlay(alignment: .trailing) {
                    if page == .triggers {
                        WorkspacePanel.travel(left: isLeft, travel: isLeft ? sample?.lt : sample?.rt)
                            .padding(.trailing, 42)
                    }
                }
            }
            .overlay(alignment: .top) {
                if !simulated {
                    HStack {
                        Text(settings.message)
                        Button("重新读取") { Task { await settings.load(page) } }
                            .disabled(settings.busy)
                    }.font(.caption).foregroundStyle(P.text2)
                }
            }
        } controls: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(page.title)设置").font(.system(size: 14, weight: .semibold))
                    Text(simulated ? "模拟预览" : "启明星 2").font(.caption).foregroundStyle(P.text2)
                }
                .frame(width: 92, alignment: .leading)
                if simulated || !settings.original.isEmpty {
                    controls.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 5) {
                        if page != .vibrations {
                            Button(page == .sticks ? "高级设置" : "更多设置") { details.toggle() }
                                .buttonStyle(.borderless).font(.caption)
                                .popover(isPresented: $details) {
                                    VStack(alignment: .leading, spacing: 12) {
                                        Text(simulated ? "模拟预览 · 不写入手柄" : settings.message).font(.caption)
                                        if page == .sticks && (simulated || settings.original[.stickMode(side)] != nil) {
                                            choice("摇杆范围", ["方形", "圆形"], $settings.axes[side].stickMode)
                                        }
                                        sliders
                                    }.padding(18).frame(width: 330)
                                }
                        }
                        SuperNovaApply(enabled: !simulated && !settings.busy && !settings.changes.isEmpty) {
                            Task { await settings.apply() }
                        }
                    }
                } else {
                    Text(settings.busy ? "正在读取…" : "未读到可编辑参数").font(.caption).foregroundStyle(P.text2)
                    Spacer()
                }
            }.disabled(settings.busy)
        }
        .task {
            if !simulated { await settings.load(page) }
            if page == .triggers && simulated {
                let start = Date()
                while !Task.isCancelled {
                    sample = NovaSimulation.shared.input(Date().timeIntervalSince(start))
                    try? await Task.sleep(nanoseconds: 33_333_333)
                }
            }
        }
        .onChange(of: settings.busy) { busy in
            guard !simulated, page == .triggers else { return }
            if busy { monitor.stop(); sample = nil }
            else { _ = monitor.start { sample = $0 } }
        }
        .onDisappear { monitor.stop(); settings.stop() }
    }

    private var highlighted: Set<UInt8> {
        if page == .triggers { return [isLeft ? 5 : 8] }
        if page == .sticks { return [isLeft ? 6 : 9] }
        return []
    }

    private func select(_ key: UInt8) { side = key == 5 || key == 6 ? 0 : 1 }

    private var sidePicker: some View {
        WorkspacePanel.field(page == .sticks ? "选择摇杆" : "选择扳机") {
            Picker(page.title, selection: $side) {
                Text(page == .sticks ? "左" : "LT").tag(0)
                Text(page == .sticks ? "右" : "RT").tag(1)
            }.pickerStyle(.segmented).labelsHidden()
        }.frame(width: page == .sticks ? 88 : 68)
    }

    @ViewBuilder private var controls: some View {
        switch page {
        case .sticks:
            HStack(spacing: 14) {
                sidePicker
                deadSlider("内死区")
            }
        case .triggers:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 9) {
                    sidePicker
                    if simulated || settings.original[.modes] != nil {
                        choice("电子快速扳机", ["关闭", "开启"], $settings.axes[side].quick)
                    }
                    if simulated || (curve != nil && axes[side].preset <= 3) {
                        choice("曲线预设", ["线性", "凹凸", "S 曲线", "自定义"], $settings.axes[side].preset)
                    }
                }
                HStack(spacing: 12) { sliders }
            }
        case .vibrations:
            HStack(spacing: 12) {
                WorkspacePanel.motorLevel("左握把强度", value: motors[0]) { settings.motors[0] = UInt8($0) }
                WorkspacePanel.motorLevel("右握把强度", value: motors[1]) { settings.motors[1] = UInt8($0) }
                if simulated {
                    Button("测试震动") { testing = true }
                        .buttonStyle(.bordered).disabled(testing)
                        .help("仅预览马达位置，不驱动真机")
                        .task(id: testing) {
                            guard testing else { return }
                            sample = GamepadSample(pressed: [], left: .zero, right: .zero,
                                lt: motors[0] > 0 ? 1 : 0, rt: motors[1] > 0 ? 1 : 0)
                            try? await Task.sleep(nanoseconds: 600_000_000)
                            sample = nil
                            testing = false
                        }
                }
            }
        default: EmptyView()
        }
    }

    private func choice(_ title: String, _ options: [String], _ selection: Binding<Int>) -> some View {
        WorkspacePanel.field(title) {
            Picker(title, selection: selection) {
                ForEach(options.indices, id: \.self) { Text(options[$0]).tag($0) }
            }.labelsHidden()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func deadSlider(_ title: String) -> some View {
        if hasRange {
            WorkspaceSlider(title: title, binding: $settings.axes[side].dead,
                            limits: 0...(axes[side].end - 1), step: 1, unit: "%")
        } else {
            WorkspacePanel.field(title) { Text("—") }
        }
    }

    @ViewBuilder private var sliders: some View {
        deadSlider("死区")
        if curve != nil || simulated {
            WorkspaceSlider(title: "反死区", binding: $settings.axes[side].anti,
                            limits: 0...axes[side].antiEnd, step: 1, unit: "%")
            if page == .triggers && axes[side].curvature <= 100 {
                WorkspaceSlider(title: "曲率", binding: $settings.axes[side].curvature,
                                limits: 0...100, step: 1, unit: "")
                    .disabled(![1, 2].contains(axes[side].preset))
            }
        }
    }

    private var points: [CGPoint] {
        if let b = curve {
            return stride(from: 1, through: 9, by: 2).map { i in
                CGPoint(x: Double(b[i]) / 100, y: Double(b[i+1]) / 100)
            }
        }
        let axis = axes[side]
        var result = [CGPoint.zero]
        for i in 0...20 {
            let t = Double(i) / 20
            let x = (axis.dead + (100 - axis.dead) * t) / 100
            let bend = (axis.curvature - 50) / 50 * t * (1 - t)
            var y = t
            if axis.preset == 1 { y += bend }
            if axis.preset == 2 { y += bend * (2 * t - 1) }
            result.append(CGPoint(x: x, y: (axis.anti + (100 - axis.anti) * y) / 100))
        }
        return result
    }
}
