import SwiftUI

enum SAPJoyHardwareProfile {
    case superNova

    init?(deviceID: UInt8) {
        guard deviceID == 3 else { return nil }
        self = .superNova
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

private enum SuperNovaLightEffect: UInt8, CaseIterable {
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
        VStack(spacing: 10) {
            header
            HStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        if !blocks.isEmpty {
                            controls
                                .disabled(model.sapJoyConfigBusy)
                        } else {
                            Text(model.offlineStatus).font(.callout).foregroundStyle(P.text2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(16)
                }
                .frame(width: 322)
                .frame(maxHeight: .infinity)
                .background(P.card, in: RoundedRectangle(cornerRadius: 12))
                preview
            }
        }
        .padding(14)
        .onAppear { load(); startInput() }
        .onDisappear { if watchesInput { model.stopGamepadInput() } }
        .onChange(of: blocks) { _ in load() }
        .onChange(of: model.phase) { phase in
            if phase == .connected { load(); startInput() }
            else { sample = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(page.title).font(.system(size: 21, weight: .semibold))
                if let message = model.sapJoyPanelMessage, !blocks.isEmpty {
                    Text(message).font(.caption).foregroundStyle(P.text2)
                }
            }
            Spacer()
            if !blocks.isEmpty {
                Button("重新读取") {
                    Task { await model.readSAPJoyPanels(blocks, force: true, sharedOption: sharedOption) }
                }
                .help("用手柄当前的参数替换本页未保存的改动")
                Button("写入并保存") {
                    Task { await model.saveSAPJoyPanels(blocks, sharedOption: sharedOption) }
                }
                .buttonStyle(.borderedProminent)
                .tint(P.accent)
                .disabled(!model.hasSAPJoyPanelEdits(blocks, sharedOption: sharedOption))
            }
        }
        .padding(.horizontal, 3)
        .disabled(model.sapJoyConfigBusy)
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
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                GroupLabel(text: title)
                Text("\(value)\(unit)").monospacedDigit().font(.caption).foregroundStyle(P.text2)
            }
            Slider(value: valueBinding(block, offset, fallback: value), in: limits, step: step)
                .accessibilityLabel(title)
                .tint(P.accent)
        }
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
            Slider(value: position, in: 0...360, step: 1)
                .accessibilityLabel("色相")
                .tint(Color(hue: position.wrappedValue / 360, saturation: 0.8, brightness: 0.95))
            Capsule()
                .fill(LinearGradient(colors: (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) },
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 3)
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

    private var stripStyle: Color? {
        guard page == .lights,
              let light = model.sapJoyPanelDrafts[.light],
              let effect = SuperNovaLightEffect(rawValue: light[2]), effect != .off else { return nil }
        guard effect.hasColor, let hsv = model.sapJoyPanelDrafts[stripColor] else {
            return P.accent.opacity(Double(min(light[0], 100)) / 100)
        }
        return Color(hue: Double(hsv[1]) / 255, saturation: Double(min(hsv[2], 100)) / 100,
                     brightness: Double(min(light[0], 100)) / 100)
    }

    private var preview: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.025))
            SAPJoySettingsPreview(page: page, side: side, sample: sample, stripColor: stripStyle,
                                  vibration: model.sapJoyPanelDrafts[.vibration] ?? [])
            if let curve, let p = curve.pointsOffset, let bytes = model.sapJoyPanelDrafts[curve] {
                let points = stride(from: 0, to: 10, by: 2).map {
                    CGPoint(x: Double(bytes[p + $0]) / 100, y: Double(bytes[p + $0 + 1]) / 100)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("响应曲线").font(.caption).foregroundStyle(P.text2)
                    CurveBox(points: points, size: 112)
                }
                .padding(13)
            }
        }
    }
}

private struct SAPJoySettingsPreview: View {
    let page: Page
    let side: UInt8
    let sample: GamepadSample?
    let stripColor: Color?
    let vibration: [UInt8]

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width * 0.70, geo.size.height * 1.04, 520)
            if page == .triggers && PhotoPadArt.availableAngles.contains(.top) {
                let trigger: UInt8 = side == 0 ? 5 : 8
                let travel = (side == 0 ? sample?.lt : sample?.rt) ?? 0
                VStack(spacing: 8) {
                    PhotoPadAngle(angle: .top, active: [trigger])
                    if sample != nil { GaugeArc(progress: travel, size: 66) }
                }
                .frame(width: width, height: min(geo.size.height * 0.73, 440))
                .position(x: geo.size.width * 0.55, y: geo.size.height * 0.54)
            } else if page == .sticks || page == .triggers {
                let diameter = min(geo.size.width * 0.59, geo.size.height * 0.65, 390)
                detail(diameter: diameter)
                    .frame(width: diameter, height: diameter)
                    .position(x: geo.size.width * 0.60, y: geo.size.height * 0.53)
            } else {
                face(width: width)
                    .position(x: geo.size.width * 0.52, y: geo.size.height * 0.50)
            }
        }
        .accessibilityHidden(true)
    }

    private func detail(diameter: CGFloat) -> some View {
        let stickID: UInt8 = side == 0 ? 6 : 9
        let stick = PhotoPadArt.frontSpots.first(where: { $0.id == stickID })?.bounds ?? .zero
        let point = page == .sticks ? CGPoint(x: stick.midX, y: stick.midY)
            : CGPoint(x: side == 0 ? 225 : 656, y: 26)
        let scale = diameter / 415
        let width = PadArt.imageW * scale
        let height = PadArt.imageH * scale
        let input = (side == 0 ? sample?.left : sample?.right) ?? .zero
        let trigger = (side == 0 ? sample?.lt : sample?.rt) ?? 0
        return ZStack {
            GeometryReader { _ in
                ZStack {
                    Color.black.opacity(0.30)
                    PadFaceImage(realistic: true)
                        .frame(width: width, height: height)
                        .position(x: diameter / 2 + width / 2 - point.x * scale,
                                  y: diameter * (page == .sticks ? 0.5 : 0.45) + height / 2 - point.y * scale)
                    if page == .sticks, sample != nil {
                        Circle().strokeBorder(P.accent.opacity(0.75), lineWidth: 2)
                            .frame(width: stick.width * scale, height: stick.height * scale)
                            .position(x: diameter / 2, y: diameter / 2)
                        Circle().fill(.white)
                            .frame(width: 6, height: 6)
                            .position(x: diameter / 2 + input.x * stick.width * scale / 2,
                                      y: diameter / 2 - input.y * stick.height * scale / 2)
                    }
                }
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            if page == .triggers, sample != nil {
                GaugeArc(progress: trigger, size: diameter * 0.25)
                    .position(x: diameter * 0.24, y: diameter * 0.24)
            } else if page == .sticks, sample != nil {
                VStack(alignment: .leading, spacing: 3) {
                    Text("X  \(Double(input.x).formatted(.percent.precision(.fractionLength(1))))")
                    Text("Y  \(Double(input.y).formatted(.percent.precision(.fractionLength(1))))")
                }
                .font(.caption.monospacedDigit())
                .padding(6)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                .position(x: diameter * 0.50, y: diameter * 0.72)
            }
        }
    }

    private func face(width: CGFloat) -> some View {
        let height = width * PadArt.imageH / PadArt.imageW
        return ZStack {
            PadFaceImage(realistic: true)
            if let stripColor {
                if let left = PhotoPadArt.image("strip-left"), let right = PhotoPadArt.image("strip-right") {
                    ForEach([left, right], id: \.self) { mask in
                        stripColor
                            .mask(Image(nsImage: mask).resizable().interpolation(.high))
                            .shadow(color: stripColor, radius: 7)
                    }
                } else {
                    Path { path in
                        for mirrored in [false, true] {
                            func point(_ x: Double, _ y: Double) -> CGPoint {
                                CGPoint(x: (mirrored ? 1 - x : x) * width, y: y * height)
                            }
                            path.move(to: point(0.135, 0.17))
                            path.addQuadCurve(to: point(0.10, 0.40), control: point(0.075, 0.33))
                            path.addQuadCurve(to: point(0.293, 0.72), control: point(0.10, 0.50))
                        }
                    }
                    .stroke(stripColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .shadow(color: stripColor, radius: 7)
                }
            }
            if page == .vibrations && vibration.count >= 2 {
                ForEach(0..<2) { index in
                    let active = (index == 0 ? sample?.lt : sample?.rt) ?? 0
                    Text("\(vibration[index])%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(5)
                        .background(active >= 0.5 ? P.accent : .black.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 4))
                        .position(x: width * (index == 0 ? 0.14 : 0.86), y: height * 0.77)
                }
            }
        }
        .frame(width: width, height: height)
    }
}
