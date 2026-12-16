import SwiftUI

enum NovaModel: String {
    case lite = "T4N", second = "T4N2"
    var pid: Int { self == .second ? 0x100F : 0x1040 }
    var name: String { self == .second ? "启明星 2" : "启明星 1" }
    var sources: [UInt8] { targets + (self == .second ? [36, 37] : []) }
    var targets: [UInt8] { [1, 0, 3, 2, 4, 7, 5, 8, 6, 9, 14, 15, 12, 13, 10, 11, 45] }

    func matches(_ d: HIDDescriptor) -> Bool {
        d.vendorID == 0x3537 && d.productID == pid && d.transport == "USB"
            && d.usagePage == 0xFF7A && d.usage == 1 && d.maxIn == 64 && d.maxOut == 64
    }
}

enum NovaWire {
    // T4N2 Windows GetKeyMappingHSV, USB 100F. No report ID on macOS.
    static let codes: [UInt8: UInt8] = [
        1:0xB4, 0:0xB5, 3:0xB7, 2:0xB8, 36:0xCB, 37:0xCD, 4:0xBA, 5:0xBE,
        6:0xC0, 7:0xBB, 8:0xBF, 9:0xC1, 10:0xBC, 11:0xBD, 12:0xB2, 13:0xB3,
        14:0xB0, 15:0xB1, 45:0xD4
    ]
    enum Format { case f1, c3 }
    struct Record: Equatable {
        let format: Format
        let bytes: [UInt8]
        let target: UInt8?
    }

    static func query(_ format: Format, key: UInt8) -> [UInt8] {
        format == .f1 ? [codes[key]!, 0, 0, 0, 0] : [key]
    }

    static func parse(_ f: GSFrame, format: Format, key: UInt8) -> Record? {
        let b = f.payload
        guard f.action == 0 else { return nil }
        switch format {
        case .f1:
            guard f.cmd == 0xF1, b.count == 5, b[0] == codes[key], b[1] <= 1 else { return nil }
            if b[1] == 0 || b[2] == 0xD2 { return Record(format: format, bytes: b, target: nil) }
            guard let target = codes.first(where: { $0.value == b[2] })?.key else { return nil }
            return Record(format: format, bytes: b, target: target)
        case .c3:
            guard f.cmd == GSCmd.keyMapping.rawValue, b.count == 10, b[0] == key,
                  let m = KeyMapping.decode(b), m.payload() == b, m.liveCount <= 1,
                  m.maps[0].mode <= 1 else { return nil }
            return Record(format: format, bytes: b, target: m.liveCount == 0 ? nil : m.maps[0].keyID)
        }
    }

    static func replacement(_ original: Record, target: UInt8?) -> [UInt8]? {
        if let target, !NovaModel.lite.targets.contains(target) { return nil }
        var b = original.bytes
        switch original.format {
        case .f1:
            return [b[0], 1, target.flatMap { codes[$0] } ?? 0xD2, 0, 0]
        case .c3:
            b[1] = target == nil ? 0 : 1
            b[2] = b[1]
            b[3] = target ?? 0
            return b
        }
    }
}

@MainActor
final class NovaEditor: ObservableObject {
    @Published var key: UInt8 = 1
    @Published var target: UInt8?
    @Published var message = "正在读取映射…"
    @Published var busy = false
    @Published private(set) var original: NovaWire.Record?
    private var session: (any NovaTransport)?
    private var generation = 0
    private var pad: NovaModel = .lite

    func stop() {
        generation += 1
        session?.close()
        session = nil
        original = nil
        busy = false
    }

    func select(_ source: UInt8, on model: NovaModel) async {
        guard !busy, model.sources.contains(source) else { return }
        stop()
        key = source
        pad = model
        target = nil
        let device: any NovaTransport
        if NovaSimulation.enabled {
            guard model == .second else { return }
            device = NovaSimulation.shared
        } else {
            let matches = HIDHub.shared.devices().filter(model.matches)
            guard matches.count == 1, let d = matches.first else {
                message = matches.isEmpty ? "未找到 USB 配置接口，请检查连接模式和输入监控权限" : "请只连接一台同型号手柄"
                return
            }
            device = HIDSession(device: d.device, write: .output, read: .callback)
        }
        session = device
        busy = true
        let token = generation
        message = "正在读取 " + GamepadSample.label(for: key) + "…"
        let formats: [NovaWire.Format] = model == .second ? [.f1] : [.c3, .f1]
        for format in formats {
            let result = await read(device, format, source)
            guard generation == token else { return }
            if let result {
                original = result
                target = result.target
                busy = false
                message = "已读取 " + GamepadSample.label(for: source) + " · " + (format == .f1 ? "F1" : "C3")
                return
            }
        }
        busy = false
        message = "未读到可编辑的单键映射 · 请重试或导出适配资料"
    }

    private func read(_ device: any NovaTransport, _ format: NovaWire.Format, _ source: UInt8) async -> NovaWire.Record? {
        let command: UInt8 = format == .f1 ? 0xF1 : GSCmd.keyMapping.rawValue
        guard let reply = await device.request(cmd: command, action: 0,
            payload: NovaWire.query(format, key: source), timeout: 0.55),
            let result = NovaWire.parse(reply, format: format, key: source),
            result.target.map({ pad.targets.contains($0) }) ?? true else { return nil }
        return result
    }

    func apply() async {
        guard !busy, let device = session, let old = original, target != old.target,
              let payload = NovaWire.replacement(old, target: target) else { return }
        let token = generation, source = key, desired = target
        busy = true
        message = "正在核对原映射…"
        defer { if token == generation { busy = false } }
        let current = await read(device, old.format, source)
        guard token == generation else { return }
        guard current == old else {
            original = nil
            message = "原映射已变化或读取失败 · 未写入，请重新读取"
            return
        }
        message = "正在写入并回读…"
        _ = await device.request(cmd: old.format == .f1 ? 0xF1 : GSCmd.keyMapping.rawValue,
                                 action: 1, payload: payload, timeout: 0.45)
        try? await Task.sleep(nanoseconds: 180_000_000)
        guard token == generation else { return }
        let actual = await read(device, old.format, source)
        guard token == generation else { return }
        original = actual
        guard let actual else { message = "写入后未收到回读 · 结果未知，请重新读取"; return }
        target = actual.target
        message = actual.target == desired ? "映射已回读确认" : "回读与目标不符 · 已显示手柄当前映射"
    }
}

struct NovaMappingPage: View {
    let model: NovaModel
    @StateObject private var editor = NovaEditor()
    @State private var angle: PhotoPadArt.Angle = .front


    private func choose(_ key: UInt8) {
        guard !editor.busy else { return }
        if key == 5 || key == 8 {
            angle = .oblique
        } else if model == .second && (key == 36 || key == 37) {
            angle = .rear
        } else {
            angle = .front
        }
        Task { await editor.select(key, on: model) }
    }

    var body: some View {
        SuperNovaWorkspace {
            SuperNovaStage(hasLiveInput: true) { width, height in
                PhotoPadAngle(angle: angle, active: [editor.key], onSelect: choose,
                              selectableKeys: Set(model.sources), highlightColor: Color(hex: 0x91C3FF))
                    .environment(\.controllerArtwork, PhotoPadArt.nova(model))
                    .frame(width: width, height: height)
                    .disabled(editor.busy)
            }
            .overlay(alignment: .top) {
                Text(model.name + " · 实验性改键  /  " + editor.message)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(P.text2)
            }
            .overlay(alignment: .bottom) {
                let art = PhotoPadArt.nova(model)
                if art.availableAngles.contains(.rear) {
                    SuperNovaAnglePicker(selection: Binding(get: { angle == .rear ? .rear : .front }, set: { next in
                        guard next != angle else { return }
                        angle = next
                        if art.scene(next)?.parts.contains(where: { $0.id == editor.key }) != true {
                            choose(next == .rear ? 36 : 1)
                        }
                    }), angles: [.front, .rear]).disabled(editor.busy)
                }
            }
        } controls: {
            HStack(spacing: 20) {
                Text("按键映射").font(.system(size: 14, weight: .semibold))
                WorkspaceKeyPicker(selected: editor.key, front: model.targets,
                                   back: model.sources.filter { !model.targets.contains($0) }) { key, _ in
                    choose(key)
                }
                Divider().frame(height: 34)
                Text("映射到").foregroundStyle(P.text2)
                if editor.original != nil {
                    MapPicker(entry: editor.target.map { MapEntry(mode: 1, keyID: $0) } ?? .none,
                              targetIDs: model.targets, allowShift: false) { entry in
                        editor.target = entry.isEmpty ? nil : entry.keyID
                    }
                } else {
                    Text("尚未读取").foregroundStyle(P.text2).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("重新读取") { Task { await editor.select(editor.key, on: model) } }
                SuperNovaApply(enabled: editor.original != nil && editor.original?.target != editor.target && !editor.busy) {
                    Task { await editor.apply() }
                }
            }.font(.system(size: 12)).disabled(editor.busy)
        }
        .task { await editor.select(1, on: model) }
        .onDisappear { editor.stop() }
    }
}
