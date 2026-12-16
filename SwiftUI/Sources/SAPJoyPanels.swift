import SwiftUI

enum SAPJoyHardwareProfile: UInt8, CaseIterable {
    case superNova = 3

    init?(deviceID: UInt8) {
        self.init(rawValue: deviceID)
    }

    var displayName: String {
        switch self {
        case .superNova: return "Super Nova"
        }
    }

    var artworkFolder: String {
        switch self {
        case .superNova: return "SuperNovaArt"
        }
    }

    var lightingBlocks: [SAPJoyPanelBlock] {
        switch self {
        // Connect uses its PanelLight channel for both Super Nova RGB strips.
        case .superNova: return [.light, .lightColor(4), .dpad]
        }
    }

    func supports(_ block: SAPJoyPanelBlock) -> Bool {
        switch block {
        case .light, .lightColor: return lightingBlocks.contains(block)
        default: return true
        }
    }
}

enum SuperNovaLightEffect: UInt8, CaseIterable {
    case off, steady, breathing, colorful, rainbow, radar

    static let titles = ["关闭", "单色", "呼吸", "幻彩", "彩虹", "雷达"]
    var hasColor: Bool { self == .steady || self == .breathing || self == .radar }
    var hasSpeed: Bool { self == .breathing || self == .colorful || self == .rainbow }
}

// Configuration blocks used by GameSir Connect's T4NPro proxy via SAPJoyUni 1.0.16.
enum SAPJoyPanelBlock: Hashable {
    case stickCurve(UInt8), stickOutput(UInt8), trigger(UInt8)
    case motionCurve, motionOutput, vibration, light, lightColor(UInt8), dpad, direction(UInt8)

    var wire: (object: UInt8, get: UInt8, set: UInt8, args: [UInt8], sizes: ClosedRange<Int>) {
        switch self {
        case let .stickCurve(side):  return (2, 2, 1, [side, 0], 21...21)
        case let .stickOutput(side): return (2, 4, 3, [side], 12...12)
        case let .trigger(side):     return (3, 2, 1, [side], 16...16)
        case .motionCurve:           return (4, 2, 1, [0], 19...19)
        case .motionOutput:          return (4, 4, 3, [], 11...11)
        case .vibration:             return (6, 2, 1, [], 6...6)
        case .light:                 return (7, 2, 1, [], 3...3)
        case let .lightColor(zone):  return (7, 4, 3, [zone], 13...13)
        case .dpad:                  return (9, 2, 1, [], 4...6)
        case let .direction(key):   return (5, 2, 1, [0, key], 16...16)
        }
    }

    func accepts(_ bytes: [UInt8]) -> Bool {
        guard wire.sizes.contains(bytes.count) else { return false }
        switch self {
        case let .stickCurve(side): return bytes[0] == side && bytes[1] == 0
        case let .stickOutput(side), let .trigger(side), let .lightColor(side):
            return bytes[0] == side
        case .motionCurve: return bytes[0] == 0
        case let .direction(key): return bytes[0] == 0 && bytes[6] == key
        default: return true
        }
    }

    func matchesReadback(_ bytes: [UInt8], expected: [UInt8]) -> Bool {
        guard accepts(bytes), accepts(expected) else { return false }
        guard self == .lightColor(4) else { return bytes == expected }
        // Super Nova uses the first HSV entry. The firmware quantizes hue,
        // and a read after SET can differ by one 8-bit step, including wrap.
        let hueDelta = abs(Int(bytes[1]) - Int(expected[1]))
        return bytes[0] == expected[0] && min(hueDelta, 256 - hueDelta) <= 1
            && bytes[2] == expected[2] && bytes[3] == expected[3]
    }

    var pointsOffset: Int? {
        switch self {
        case .stickCurve: return 9
        case .trigger: return 4
        case .motionCurve: return 7
        default: return nil
        }
    }

    func validate(_ updated: [UInt8], against original: [UInt8]) -> Bool {
        guard accepts(updated), original.count == updated.count else { return false }
        guard let p = pointsOffset, updated[p..<(p+10)] != original[p..<(p+10)]
        else { return true }
        let x = [0, 2, 4, 6, 8].map { updated[p + $0] }
        return x[4] <= 100 && x[0] < x[4] && x == x.sorted()
            && [1, 3, 5, 7, 9].allSatisfy { updated[p + $0] <= 100 }
    }

    var title: String {
        switch self {
        case let .direction(key):
            let direction = ["左", "右", "上", "下"][Int(key) % 4]
            if key >= 32 { return "体感朝\(direction)" }
            return key >= 24 ? "摇杆外圈 · \(direction)" : "摇杆内圈 · \(direction)"
        default: return ""
        }
    }

    enum Control {
        case slider(ClosedRange<Int>)
        case choices([(Int, String)])
    }

    struct Field: Identifiable {
        let id: Int
        let name: String
        let control: Control

        init(_ offset: Int, _ name: String, _ range: ClosedRange<Int> = 0...100) {
            id = offset
            self.name = name
            control = .slider(range)
        }

        init(_ offset: Int, _ name: String, _ options: [String], first: Int = 0) {
            self.init(offset, name, choices: options.enumerated().map { ($0.offset + first, $0.element) })
        }

        init(_ offset: Int, _ name: String, choices: [(Int, String)]) {
            id = offset
            self.name = name
            control = .choices(choices)
        }
    }

    func fields(for bytes: [UInt8]) -> [Field] {
        switch self {
        case .stickCurve:
            return [Field(7, "摇杆轨迹", choices: [(1, "纯圆"), (0, "经典（原始）")])]
        case .stickOutput:
            var fields = [Field(6, "输出", ["原摇杆", "鼠标", "方向映射", "另一摇杆"]),
                          Field(4, "水平方向", ["正常", "反转"]),
                          Field(5, "垂直方向", ["正常", "反转"])]
            if bytes[6] == 1 { fields.append(Field(8, "鼠标灵敏度")) }
            if bytes[6] == 2 { fields.append(Field(1, "重叠区域")) }
            return fields
        case .trigger:
            var fields = [Field(1, "快速扳机", ["关闭", "自适应", "固定"])]
            if bytes[1] == 1 || bytes[1] == 2 {
                fields += [Field(2, "按下阈值", 10...100), Field(3, "松开阈值", 10...100)]
            }
            return fields
        case .motionCurve:
            return [Field(6, "X/Y 轴比例")]
        case .motionOutput:
            let keys = PadKey.all.filter { $0.id <= 15 || [36, 37, 45].contains($0.id) }
                .map { (Int($0.id), PadArt.backKeyLabel($0.id, t4nPro: true)) }
            var fields = [Field(3, "体感模式", ["瞄准", "倾斜"])]
            if bytes[3] == 0 { fields.append(Field(4, "X 轴输出模式", ["偏航", "横滚", "偏航与横滚"])) }
            fields += [Field(6, "激活方式", ["关闭", "按一下切换", "按住", "始终开启"]),
                       Field(5, "激活键", choices: [(255, "无")] + keys),
                       Field(2, "输出", ["关闭", "左摇杆", "右摇杆", "方向映射", "鼠标"])]
            if bytes[2] == 3 { fields.append(Field(0, "重叠区域")) }
            if bytes[2] == 4 { fields.append(Field(7, "鼠标灵敏度")) }
            return fields
        case .vibration, .light, .lightColor, .dpad, .direction: return []
        }
    }

    func set(_ field: Int, to value: UInt8, in bytes: inout [UInt8]) {
        guard bytes.indices.contains(field) else { return }
        let previous = bytes[field]
        bytes[field] = value
        if let p = pointsOffset, previous != value, [p, p+1, p+8, p+9, p+10, p+11].contains(field) {
            updateCurvePoints(in: &bytes, startingAt: p)
        }
        if case .stickOutput = self {
            if field == 4 || field == 5 { bytes[field + 6] = value }
            if field == 8 { bytes[9] = value }
        }
        if self == .motionOutput && field == 7 { bytes[8] = value }
    }

    private func updateCurvePoints(in bytes: inout [UInt8], startingAt p: Int) {
        let mode = bytes[p + 10]
        guard mode <= 2 else { return }
        let start = CGPoint(x: Int(bytes[p]), y: Int(bytes[p+1]))
        let end = CGPoint(x: Int(bytes[p+8]), y: Int(bytes[p+9]))
        let curve = CGFloat(min(100, bytes[p+11])) / 100
        let dx = (end.x - start.x) / 2
        let dy = (end.y - start.y) / 2
        let first: CGPoint
        let second: CGPoint
        if mode == 0 {
            first = start
            second = end
        } else {
            first = CGPoint(x: start.x + dx * (mode == 1 ? curve : 1 - curve),
                            y: start.y + dy * (mode == 1 ? 1 - curve : curve))
            second = CGPoint(x: end.x - dx * (1 - curve), y: end.y - dy * curve)
        }
        func sample(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ t: CGFloat) -> UInt8 {
            let u = 1 - t
            return UInt8(clamping: Int((u*u*u*a + 3*u*u*t*b + 3*u*t*t*c + t*t*t*d).rounded()))
        }
        for i in 1...3 {
            let t = CGFloat(i) / 4
            bytes[p + i*2] = sample(start.x, first.x, second.x, end.x, t)
            bytes[p + i*2 + 1] = sample(start.y, first.y, second.y, end.y, t)
        }
    }

}

struct SAPJoySettingsPage: View {
    let page: Page
    @EnvironmentObject private var model: AppModel
    @State private var side: UInt8 = 0
    @State private var advancedStick = false
    @State private var sample: GamepadSample?
    @State private var tryVibration = false
    @State private var showDetails = false

    private let stripColor = SAPJoyPanelBlock.lightColor(4)

    private var curve: SAPJoyPanelBlock? {
        switch page {
        case .sticks: return .stickCurve(side)
        case .triggers: return .trigger(side)
        case .motion: return .motionCurve
        default: return nil
        }
    }

    private var sharedOption: Int? {
        switch page {
        case .lights: return 3
        case .triggers: return 4
        default: return nil
        }
    }

    private func stickDirections(_ side: UInt8) -> [SAPJoyPanelBlock] {
        guard model.sapJoyPanelDrafts[.stickOutput(side)]?[6] == 2 else { return [] }
        let inner = UInt8(16) + side * 4
        return (inner..<(inner + 4)).map(SAPJoyPanelBlock.direction)
            + ((inner + 8)..<(inner + 12)).map(SAPJoyPanelBlock.direction)
    }

    private var motionDirections: [SAPJoyPanelBlock] {
        guard model.sapJoyPanelDrafts[.motionOutput]?[2] == 3 else { return [] }
        return (UInt8(32)...35).map(SAPJoyPanelBlock.direction)
    }

    private var blocks: [SAPJoyPanelBlock] {
        guard let hardware = model.sapJoyHardware else { return [] }
        switch page {
        case .sticks:
            return [.stickCurve(0), .stickOutput(0), .stickCurve(1), .stickOutput(1)]
                + stickDirections(0) + stickDirections(1)
        case .triggers: return [.trigger(0), .trigger(1), .dpad]
        case .motion: return [.motionOutput, .motionCurve] + motionDirections
        case .vibrations: return [.vibration]
        case .lights: return hardware.lightingBlocks
        default: return []
        }
    }

    private var watchesInput: Bool { [.sticks, .triggers, .vibrations].contains(page) }

    var body: some View {
        SuperNovaWorkspace {
            stage
        } controls: {
            workspaceControls
        }
        .tint(Color(hex: 0x96B6E2))
        .onAppear { load(); startInput() }
        .onDisappear { if watchesInput { model.stopGamepadInput() } }
        .onChange(of: blocks) { _ in load() }
        .onChange(of: model.phase) { phase in
            if phase == .connected { load(); startInput() }
            else { sample = nil }
        }
    }

    private var stage: some View {
        SuperNovaStage { width, height in
            ZStack {
                SuperNovaPhoto(angle: page == .triggers ? .oblique : .front,
                               active: highlightedKeys, sample: sample, previewsDraft: page == .lights,
                               onSelect: page == .sticks || page == .triggers ? selectSide : nil,
                               selectableKeys: page == .sticks ? [6, 9] : [5, 8])
                    .frame(width: width, height: height)
                if page == .vibrations { WorkspacePanel.motorMarkers(sample: sample, width: width, height: height) }
                if page == .motion {
                    Ellipse().stroke(Color(hex: 0x93BBEF).opacity(0.65),
                                     style: StrokeStyle(lineWidth: 1.4, dash: [4, 4]))
                        .frame(width: width * 0.23, height: height * 0.17)
                        .rotationEffect(.degrees(-16))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                if page == .motion || page == .triggers {
                    responseCard.padding(.leading, 42)
                }
            }
            .overlay(alignment: .trailing) {
                if page == .triggers { travelCard.padding(.trailing, 42) }
            }
        }
    }

    private var highlightedKeys: Set<UInt8> {
        switch page {
        case .sticks: return [side == 0 ? 6 : 9]
        case .triggers: return [side == 0 ? 5 : 8]
        default: return []
        }
    }

    private func selectSide(_ key: UInt8) {
        if (page == .sticks && key == 6) || (page == .triggers && key == 5) { side = 0 }
        if (page == .sticks && key == 9) || (page == .triggers && key == 8) { side = 1 }
    }

    private var responseCard: some View {
        let points = {
            guard let curve, let p = curve.pointsOffset, let bytes = model.sapJoyPanelDrafts[curve] else {
                return [CGPoint.zero, CGPoint(x: 1, y: 1)]
            }
            return stride(from: 0, to: 10, by: 2).map {
                CGPoint(x: Double(bytes[p + $0]) / 100, y: Double(bytes[p + $0 + 1]) / 100)
            }
        }()
        return WorkspacePanel.response(page == .motion ? "体感响应" : "扳机响应", points: points)
    }

    private var travelCard: some View {
        let travel = side == 0 ? sample?.lt : sample?.rt
        return WorkspacePanel.travel(left: side == 0, travel: travel)
    }

    private var workspaceControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(page.title)设置").font(.system(size: 14, weight: .semibold))
                    Text(panelSubtitle).font(.caption).foregroundStyle(P.text2)
                }
                .frame(width: 92, alignment: .leading)
                if page == .lights {
                    quickControls.frame(maxWidth: .infinity, alignment: .leading)
                        .disabled(model.sapJoyConfigBusy || blocks.isEmpty)
                } else {
                    quickControls.frame(maxWidth: .infinity, alignment: .leading)
                        .disabled(model.sapJoyConfigBusy || blocks.isEmpty)
                    panelActions
                }
            }
            if page == .lights {
                HStack(alignment: .bottom, spacing: 14) {
                    lightAdjustments.frame(maxWidth: .infinity, alignment: .leading)
                        .disabled(model.sapJoyConfigBusy || blocks.isEmpty)
                    panelActions
                }
                if let message = model.sapJoyPanelMessage {
                    Text(message).font(.caption).foregroundStyle(P.text2)
                }
            }
        }
        .help(model.sapJoyPanelMessage ?? (blocks.isEmpty ? model.offlineStatus : ""))
    }

    private var panelSubtitle: String {
        switch page {
        case .sticks: return side == 0 ? "左摇杆" : "右摇杆"
        case .motion: return "陀螺仪"
        case .triggers: return "模拟行程"
        case .vibrations: return "握把马达"
        case .lights: return "两侧灯条"
        default: return ""
        }
    }

    private var panelActions: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Button(page == .sticks ? "高级设置" : "更多设置") {
                advancedStick = page == .sticks && model.sapJoyPanelDrafts[.stickOutput(side)] != nil
                showDetails.toggle()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .disabled(blocks.isEmpty)
            .popover(isPresented: $showDetails, arrowEdge: .top) { detailedControls }
            SuperNovaApply(enabled: !model.sapJoyConfigBusy
                           && model.hasSAPJoyPanelEdits(blocks, sharedOption: sharedOption)) {
                Task { await model.saveSAPJoyPanels(blocks, sharedOption: sharedOption) }
            }
        }
    }

    private var detailedControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { controls }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("重新读取") {
                Task { await model.readSAPJoyPanels(blocks, force: true, sharedOption: sharedOption) }
            }
            .help("用手柄当前的参数替换本页未保存的改动")
        }
        .padding(18)
        .frame(width: 370, height: 420)
        .disabled(model.sapJoyConfigBusy)
    }

    @ViewBuilder
    private var quickControls: some View {
        switch page {
        case .sticks:
            let block = SAPJoyPanelBlock.stickCurve(side)
            HStack(spacing: 14) {
                WorkspacePanel.field("选择摇杆") {
                    sidePicker(left: "左", right: "右")
                }
                .frame(width: 88)
                if let bytes = model.sapJoyPanelDrafts[block], let p = block.pointsOffset {
                    slider("内死区", block, p, value: bytes[p],
                           range: 0...max(0, Int(bytes[p + 8]) - 1), unit: "%")
                } else {
                    unavailableField("内死区")
                }
            }
        case .triggers:
            triggerSettings
        case .motion:
            motionSettings
        case .vibrations:
            HStack(spacing: 12) {
                motorLevel("左握把强度", offset: 0)
                motorLevel("右握把强度", offset: 1)
                Button("测试震动") { Task { await model.previewSAPJoyVibration(left: true, right: true) } }
                    .buttonStyle(.bordered)
                    .disabled(model.sapJoyPanelDrafts[.vibration] == nil)
            }
        case .lights:
            let effect = model.sapJoyPanelDrafts[.light]?[2]
            Picker("灯效", selection: Binding(
                get: { (model.sapJoyPanelDrafts[.light]?[2]).map(Int.init) ?? -1 },
                set: { model.editSAPJoyPanel(.light, offset: 2, value: $0) }
            )) {
                ForEach(SuperNovaLightEffect.allCases, id: \.rawValue) { item in
                    Text(SuperNovaLightEffect.titles[Int(item.rawValue)]).tag(Int(item.rawValue))
                }
            }
            .pickerStyle(.segmented).labelsHidden()
            .disabled(effect == nil)
        default: EmptyView()
        }
    }

    private var triggerSettings: some View {
        let block = SAPJoyPanelBlock.trigger(side)
        let p = block.pointsOffset ?? 4
        let bytes = model.sapJoyPanelDrafts[block]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                WorkspacePanel.field("选择扳机") { sidePicker(left: "LT", right: "RT") }.frame(width: 68)
                panelChoice("快速扳机", .init(1, "快速扳机", ["关闭", "自适应", "固定"]), block, bytes: bytes)
                panelChoice("曲线预设", .init(p + 10, "曲线预设", ["线性", "凹凸", "S 曲线", "自定义"]),
                            block, bytes: bytes)
                panelChoice("行程自动校准", .init(4, "行程自动校准", ["开启", "关闭"]),
                            .dpad, bytes: model.sapJoyPanelDrafts[.dpad])
            }
            HStack(spacing: 12) {
                if let bytes {
                    slider("死区", block, p, value: bytes[p],
                           range: 0...max(0, Int(bytes[p + 8]) - 1), unit: "%")
                    slider("反死区", block, p + 1, value: bytes[p + 1],
                           range: 0...Int(bytes[p + 9]), unit: "%")
                    slider("曲率", block, p + 11, value: bytes[p + 11])
                        .disabled(![1, 2].contains(bytes[p + 10]))
                } else {
                    unavailableField("死区")
                    unavailableField("反死区")
                    unavailableField("曲率")
                }
            }
        }
    }

    private var motionSettings: some View {
        let bytes = model.sapJoyPanelDrafts[.motionOutput]
        let choices = bytes.map { SAPJoyPanelBlock.motionOutput.fields(for: $0) } ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                motionChoice("体感模式", offset: 3, choices: choices, bytes: bytes)
                motionChoice("横轴输出", offset: 4, choices: choices, bytes: bytes)
                motionChoice("激活方式", offset: 6, choices: choices, bytes: bytes)
                motionChoice("输出", offset: 2, choices: choices, bytes: bytes)
                motionChoice("激活按键", offset: 5, choices: choices, bytes: bytes)
            }
            HStack(spacing: 12) {
                if let curve = model.sapJoyPanelDrafts[.motionCurve], let p = SAPJoyPanelBlock.motionCurve.pointsOffset {
                    if let bytes, bytes[2] == 3 {
                        slider("重叠区域", .motionOutput, 0, value: bytes[0])
                    }
                    slider("死区", .motionCurve, p, value: curve[p],
                           range: 0...max(0, Int(curve[p + 8]) - 1), unit: "%")
                    if let bytes, bytes[2] == 4 {
                        slider("鼠标灵敏度", .motionOutput, 7, value: bytes[7])
                    } else {
                        slider("X/Y 轴比例", .motionCurve, 6, value: curve[6])
                    }
                } else {
                    unavailableField("死区")
                    unavailableField("X/Y 轴比例")
                }
            }
        }
    }

    private func motionChoice(_ title: String, offset: Int, choices: [SAPJoyPanelBlock.Field],
                              bytes: [UInt8]?) -> some View {
        panelChoice(title, choices.first { $0.id == offset }, .motionOutput, bytes: bytes)
    }

    private func panelChoice(_ title: String, _ field: SAPJoyPanelBlock.Field?, _ block: SAPJoyPanelBlock,
                             bytes: [UInt8]?) -> some View {
        WorkspacePanel.field(title) {
            if let field, let bytes, bytes.indices.contains(field.id) {
                choice(field, block, value: bytes[field.id]).labelsHidden()
            } else {
                missingValue
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var missingValue: some View {
        Text("—").font(.caption).foregroundStyle(P.text3)
            .frame(maxWidth: .infinity, minHeight: 19, alignment: .leading)
    }

    private func unavailableField(_ title: String) -> some View {
        WorkspacePanel.field(title) { missingValue }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func motorLevel(_ title: String, offset: Int) -> some View {
        let value = model.sapJoyPanelDrafts[.vibration]?[offset]
        return WorkspacePanel.motorLevel(title, value: value) { percent in
            model.editSAPJoyPanel(.vibration, offset: offset, value: percent)
        }
    }

    @ViewBuilder
    private var lightAdjustments: some View {
        if let bytes = model.sapJoyPanelDrafts[.light], let effect = SuperNovaLightEffect(rawValue: bytes[2]) {
            if effect != .off {
                VStack(alignment: .leading, spacing: 6) {
                    if effect.hasColor, let color = model.sapJoyPanelDrafts[stripColor] { hueSlider(color[1]) }
                    HStack(spacing: 12) {
                        if effect.hasColor, let color = model.sapJoyPanelDrafts[stripColor] {
                            slider("饱和度", stripColor, 2, value: color[2], range: 1...100, unit: "%")
                        }
                        slider("亮度", .light, 0, value: bytes[0], range: 1...100, unit: "%")
                        if effect.hasSpeed {
                            slider("速度", .light, 1, value: bytes[1], range: 1...100, unit: "%")
                        }
                    }
                    .frame(maxWidth: 390, alignment: .leading)
                }
            }
        } else {
            HStack(spacing: 12) {
                unavailableField("色相")
                unavailableField("饱和度")
                unavailableField("亮度")
                unavailableField("速度")
            }
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch page {
        case .sticks:
            sidePicker(left: "左摇杆", right: "右摇杆")
            if advancedStick {
                Button { advancedStick = false } label: {
                    Label("返回摇杆设置", systemImage: "chevron.left")
                }
                fields(.stickOutput(side))
                if let bytes = model.sapJoyPanelDrafts[.stickCurve(side)] {
                    slider("X/Y 轴比例", .stickCurve(side), 8, value: bytes[8])
                }
                directions(stickDirections(side))
            } else {
                curveControls(.stickCurve(side))
                fields(.stickCurve(side))
                Button("高级设置") { advancedStick = true }
                    .disabled(model.sapJoyPanelDrafts[.stickOutput(side)] == nil)
            }
        case .triggers:
            sidePicker(left: "左扳机", right: "右扳机")
            curveControls(.trigger(side))
            fields(.trigger(side))
            sharedToggle(title: "扳机自动校准", detail: "切到短行程后按三次扳机，切回长行程后按一次。")
        case .motion:
            fields(.motionOutput)
            if motionDirections.count == 4 { motionPad }
            curveControls(.motionCurve)
            fields(.motionCurve)
            if let bytes = model.sapJoyPanelDrafts[.motionOutput] {
                choice(.init(9, "水平方向", ["正常", "反转"]), .motionOutput, value: bytes[9])
                choice(.init(10, "垂直方向", ["正常", "反转"]), .motionOutput, value: bytes[10])
            }
        case .vibrations:
            vibrationControls
        case .lights:
            lightingControls
        default:
            EmptyView()
        }
    }

    private func load() {
        let target = blocks
        Task { await model.readSAPJoyPanels(target) }
    }

    private func startInput() {
        guard watchesInput, model.connected else { return }
        _ = model.startGamepadInput { input in
            MainActor.assumeIsolated {
                let old = sample
                guard input != old else { return }
                sample = input
                if page == .vibrations && tryVibration {
                    let left = input.lt >= 0.5 && (old?.lt ?? 0) < 0.5
                    let right = input.rt >= 0.5 && (old?.rt ?? 0) < 0.5
                    if left || right {
                        Task { await model.previewSAPJoyVibration(left: left, right: right) }
                    }
                }
            }
        }
    }

    private func sidePicker(left: String, right: String) -> some View {
        Picker(page.title, selection: $side) {
            Text(left).tag(UInt8(0))
            Text(right).tag(UInt8(1))
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var waiting: some View {
        Text(model.sapJoyConfigBusy ? "读取中…" : "尚未收到这组参数")
            .font(.caption).foregroundStyle(P.text2)
    }

    @ViewBuilder
    private func fields(_ block: SAPJoyPanelBlock) -> some View {
        if let bytes = model.sapJoyPanelDrafts[block] {
            ForEach(block.fields(for: bytes).filter { bytes.indices.contains($0.id) }) { field in
                if field.id == 7 && block == .stickCurve(side) {
                    GroupLabel(text: field.name)
                    choice(field, block, value: bytes[field.id], segmented: true)
                        .labelsHidden()
                } else if field.id == 1 && block == .trigger(side) {
                    GroupLabel(text: field.name)
                    choice(field, block, value: bytes[field.id], segmented: true)
                        .labelsHidden()
                } else {
                    editor(field, block, value: bytes[field.id])
                }
            }
        } else if block.pointsOffset == nil {
            waiting
        }
    }

    @ViewBuilder
    private func editor(_ field: SAPJoyPanelBlock.Field, _ block: SAPJoyPanelBlock, value: UInt8) -> some View {
        switch field.control {
        case let .slider(range):
            slider(field.name, block, field.id, value: value, range: range)
        case .choices:
            choice(field, block, value: value)
        }
    }

    @ViewBuilder
    private func choice(_ field: SAPJoyPanelBlock.Field, _ block: SAPJoyPanelBlock, value: UInt8,
                        segmented: Bool = false) -> some View {
        if case let .choices(options) = field.control {
            let picker = Picker(field.name, selection: Binding(
                get: { Int(model.sapJoyPanelDrafts[block]?[field.id] ?? value) },
                set: { model.editSAPJoyPanel(block, offset: field.id, value: $0) }
            )) {
                if !options.contains(where: { $0.0 == Int(value) }) {
                    Text("设备值 \(value)").tag(Int(value))
                }
                ForEach(options.indices, id: \.self) { index in
                    Text(options[index].1).tag(options[index].0)
                }
            }
            if segmented { picker.pickerStyle(.segmented) }
            else { picker.font(.system(size: 12)) }
        }
    }

    private func valueBinding(_ block: SAPJoyPanelBlock, _ offset: Int, fallback: UInt8) -> Binding<Double> {
        Binding(
            get: { Double(model.sapJoyPanelDrafts[block]?[offset] ?? fallback) },
            set: { model.editSAPJoyPanel(block, offset: offset, value: Int($0.rounded())) }
        )
    }

    private func slider(_ title: String, _ block: SAPJoyPanelBlock, _ offset: Int, value: UInt8,
                        range: ClosedRange<Int> = 0...100, step: Double = 1,
                        unit: String = "") -> some View {
        let limits = Double(min(range.lowerBound, Int(value)))...Double(max(range.upperBound, Int(value)))
        return WorkspaceSlider(title: title, binding: valueBinding(block, offset, fallback: value),
                               limits: limits, step: step, unit: unit)
    }

    private func range(_ title: String, _ block: SAPJoyPanelBlock, _ lower: Int, _ upper: Int,
                       bytes: [UInt8]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            GroupLabel(text: title)
            HStack {
                Text("起始  \(bytes[lower])%")
                Spacer()
                Text("末端  \(bytes[upper])%")
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(P.text2)
            DRange(lo: valueBinding(block, lower, fallback: bytes[lower]),
                   hi: valueBinding(block, upper, fallback: bytes[upper]), range: 0...100)
                .accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private func curveControls(_ block: SAPJoyPanelBlock) -> some View {
        if let bytes = model.sapJoyPanelDrafts[block], let p = block.pointsOffset {
            range("死区", block, p, p + 8, bytes: bytes)
            range("反死区", block, p + 1, p + 9, bytes: bytes)
            GroupLabel(text: "曲线调整")
            choice(.init(p + 10, "曲线调整", ["线性", "凹凸", "S 曲线", "自定义"]),
                   block, value: bytes[p + 10], segmented: true)
                .labelsHidden()
            if bytes[p + 10] == 1 || bytes[p + 10] == 2 {
                slider("曲率", block, p + 11, value: bytes[p + 11])
            } else if bytes[p + 10] == 3 {
                ForEach(0..<3) { index in
                    let x = p + 2 + index * 2
                    slider("点 \(index + 1) · X", block, x, value: bytes[x])
                    slider("点 \(index + 1) · Y", block, x + 1, value: bytes[x + 1])
                }
            }
        } else {
            waiting
        }
    }

    @ViewBuilder
    private func directions(_ blocks: [SAPJoyPanelBlock]) -> some View {
        ForEach(blocks, id: \.self) { block in
            directionPicker(block)
        }
    }

    private var motionPad: some View {
        VStack(spacing: 7) {
            directionPicker(.direction(34), compact: true)
            HStack(spacing: 26) {
                directionPicker(.direction(32), compact: true)
                directionPicker(.direction(33), compact: true)
            }
            directionPicker(.direction(35), compact: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func directionPicker(_ block: SAPJoyPanelBlock, compact: Bool = false) -> some View {
        if let bytes = model.sapJoyPanelDrafts[block] {
            let selected = bytes[10] == 0 ? -1 : (bytes[10] == 1 && bytes[11] == 1 ? Int(bytes[12]) : -2)
            let picker = Picker(block.title, selection: Binding(
                get: { selected },
                set: { model.editSAPJoyDirection(block, target: $0) }
            )) {
                if selected == -2 { Text("现有组合或非手柄映射").tag(-2) }
                Text("无").tag(-1)
                ForEach(PadKey.all.filter { $0.id <= 15 || $0.id == 45 }) { key in
                    Text(key.label).tag(Int(key.id))
                }
            }
            if compact {
                picker.labelsHidden().frame(width: 78).accessibilityLabel(block.title)
            } else {
                picker.font(.system(size: 12))
            }
        }
    }

    @ViewBuilder
    private var lightingControls: some View {
        if let bytes = model.sapJoyPanelDrafts[.light] {
            GroupLabel(text: "灯效")
            ChipGrid(items: SuperNovaLightEffect.titles, selected: Int(bytes[2])) {
                model.editSAPJoyPanel(.light, offset: 2, value: $0)
            }
            if let effect = SuperNovaLightEffect(rawValue: bytes[2]), effect != .off {
                Text("左右灯条同步").font(.caption).foregroundStyle(P.text2)
                if effect.hasColor, let color = model.sapJoyPanelDrafts[stripColor] {
                    hueSlider(color[1])
                    slider("饱和度", stripColor, 2, value: color[2], range: 1...100, unit: "%")
                }
                slider("亮度", .light, 0, value: bytes[0], range: 1...100, unit: "%")
                if effect.hasSpeed {
                    slider("速度", .light, 1, value: bytes[1], range: 1...100)
                }
            }
        } else {
            waiting
        }
        sharedToggle(title: "底座自动开关", detail: "底座通电时，拿起手柄自动开机，放回底座自动关机。")
    }

    private func hueSlider(_ value: UInt8) -> some View {
        let position = Binding(
            get: { (Double(model.sapJoyPanelDrafts[stripColor]?[1] ?? value) * 360 / 255).rounded() },
            set: { model.editSAPJoyPanel(stripColor, offset: 1, value: Int(($0 * 255 / 360).rounded())) }
        )
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                GroupLabel(text: "色相")
                Text("\(Int(position.wrappedValue))°").font(.caption.monospacedDigit()).foregroundStyle(P.text2)
            }
            GeometryReader { geo in
                let track = max(1, geo.size.width - 12)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: (0...6).map {
                            Color(hue: Double($0) / 6, saturation: 0.87, brightness: 1)
                        }, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 4)
                    Circle().fill(Color(hex: 0xDEEBFF)).frame(width: 12, height: 12)
                        .offset(x: track * position.wrappedValue / 360)
                }
                .frame(height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    position.wrappedValue = min(360, max(0, (drag.location.x - 6) / track * 360))
                })
                .accessibilityElement()
                .accessibilityLabel("色相")
                .accessibilityValue("\(Int(position.wrappedValue)) 度")
                .accessibilityAdjustableAction { direction in
                    let delta = direction == .increment ? 2.0 : -2.0
                    position.wrappedValue = min(360, max(0, position.wrappedValue + delta))
                }
            }
            .frame(height: 18)
        }
    }

    @ViewBuilder
    private var vibrationControls: some View {
        if let bytes = model.sapJoyPanelDrafts[.vibration] {
            slider("左握把震动强度", .vibration, 0, value: bytes[0], step: 25, unit: "%")
            slider("右握把震动强度", .vibration, 1, value: bytes[1], step: 25, unit: "%")
            labeledToggle("握把试震", detail: "开启后，按 LT 或 RT 试震对应的握把。", isOn: $tryVibration)
            if tryVibration {
                HStack {
                    Button("试震左侧") { Task { await model.previewSAPJoyVibration(left: true, right: false) } }
                    Button("试震右侧") { Task { await model.previewSAPJoyVibration(left: false, right: true) } }
                }
            }
        } else {
            waiting
        }
    }

    @ViewBuilder
    private func sharedToggle(title: String, detail: String) -> some View {
        if let offset = sharedOption, let bytes = model.sapJoyPanelDrafts[.dpad], bytes.indices.contains(offset) {
            labeledToggle(title, detail: detail, isOn: Binding(
                get: { model.sapJoyPanelDrafts[.dpad]?[offset] == 0 },
                set: { model.editSAPJoyPanel(.dpad, offset: offset, value: $0 ? 0 : 1) }
            ))
        }
    }

    private func labeledToggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(P.text2)
            }
        }
        .toggleStyle(.switch)
        .font(.system(size: 12))
        .tint(P.accent)
    }

}

struct WorkspaceSlider: View {
    let title: String
    let binding: Binding<Double>
    let limits: ClosedRange<Double>
    let step: Double
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(binding.wrappedValue.rounded()))\(unit)").monospacedDigit()
            }
            .font(.system(size: 10))
            .foregroundStyle(P.text2)
            DSlider(value: binding, range: limits, step: step, workspaceStyle: true)
                .focusable(limits.lowerBound < limits.upperBound)
                .onMoveCommand { direction in
                    switch direction {
                    case .left, .down: binding.wrappedValue = max(limits.lowerBound, binding.wrappedValue - step)
                    case .right, .up: binding.wrappedValue = min(limits.upperBound, binding.wrappedValue + step)
                    @unknown default: break
                    }
                }
                .accessibilityRepresentation {
                    Slider(value: binding, in: limits, step: step) { Text(title) }
                }
        }
    }
}

enum WorkspacePanel {
    static func field<Control: View>(_ title: String, @ViewBuilder content: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 10)).foregroundStyle(P.text2).lineLimit(1)
            content()
        }
    }

    static func motorMarkers(sample: GamepadSample?, width: CGFloat, height: CGFloat) -> some View {
        HStack {
            motorMarker(sample?.lt ?? 0).rotationEffect(.degrees(22))
            Spacer()
            motorMarker(sample?.rt ?? 0).rotationEffect(.degrees(-22))
        }
        .frame(width: width * 0.87)
        .offset(y: height * 0.22)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func motorMarker(_ travel: Double) -> some View {
        let color = Color(hex: 0x99C6FF)
        return RoundedRectangle(cornerRadius: 8)
            .fill(color.opacity(travel >= 0.5 ? 0.6 : 0.18))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color))
            .frame(width: 48, height: 40)
    }

    static func response(_ title: String, points: [CGPoint]) -> some View {
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold))
            CurveBox(points: points, size: 112)
        }
        .padding(12)
        .background(Color(hex: 0x111C2B), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0x283A51)))
    }

    static func travel(left: Bool, travel: Double?) -> some View {
        return VStack(alignment: .leading, spacing: 7) {
            Text(left ? "实时行程 · LT" : "实时行程 · RT")
                .font(.caption).foregroundStyle(P.text2)
            Text(travel?.formatted(.percent.precision(.fractionLength(0))) ?? "—")
                .font(.title2.weight(.semibold).monospacedDigit())
            TriggerTravelBar(value: travel)
        }
        .frame(width: 114, alignment: .leading)
        .padding(12)
        .background(Color(hex: 0x111C2B), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0x283A51)))
    }

    static func motorLevel(_ title: String, value: UInt8?, set: @escaping (Int) -> Void) -> some View {
        let level = value.map { Int((Double($0) / 25).rounded()) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 2)
                Text(level.map { "\($0) / 4" } ?? "—").monospacedDigit()
            }
            .font(.system(size: 10)).foregroundStyle(P.text2)
            HStack(spacing: 3) {
                ForEach(0...4, id: \.self) { step in
                    Button {
                        set(step * 25)
                    } label: {
                        Capsule().fill(level.map { step <= $0 } == true ? Color(hex: 0x96B6E2) : Color(hex: 0x34475D))
                            .frame(height: 4)
                            .frame(height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(value == nil)
                    .accessibilityLabel("\(title) \(step) / 4")
                    .accessibilityAddTraits(level == step ? .isSelected : [])
                }
            }
        }
    }
}
