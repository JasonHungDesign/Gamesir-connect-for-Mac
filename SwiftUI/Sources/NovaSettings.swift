import Foundation

// GameSir Connect 1.14.5, T4N2 3537:100F only. The second byte of
// 07/25 is a selector, and their read/write flag is inside the payload.
enum NovaRegister: Hashable {
    case curve(Int), threshold(Int), stickMode(Int), motors, modes

    var query: GSFrame {
        switch self {
        case .curve(let index):
            return GSFrame(cmd: 0xF0, action: 0, payload: [UInt8(index)] + Array(repeating: 0, count: 12))
        case .stickMode(let side):
            return GSFrame(cmd: 0x23, action: UInt8(16 + side), payload: [0, 0])
        case .threshold(let index):
            return GSFrame(cmd: 7, action: UInt8(index), payload: [0, 0])
        case .motors:
            return GSFrame(cmd: 0x25, action: 1, payload: Array(repeating: 0, count: 9))
        case .modes:
            return GSFrame(cmd: 0x21, action: 0, payload: [0, 0])
        }
    }

    static func encode(_ frame: GSFrame) -> [UInt8] {
        guard frame.cmd == 0x21 else {
            return GSFrameCodec.encode(cmd: frame.cmd, action: frame.action, payload: frame.payload)
        }
        var bytes = [frame.cmd, frame.action] + frame.payload
        bytes.append(bytes.reduce(0, &+))
        return bytes + Array(repeating: 0, count: 64 - bytes.count)
    }

    static func decodeModes(_ bytes: [UInt8]) -> GSFrame? {
        let b = Array(bytes.dropFirst(bytes.first == 0 ? 1 : 0).prefix(5))
        guard b.count == 5, b[0] == 0x21, b[1] <= 1,
              b.prefix(4).reduce(UInt8(0), &+) == b[4] else { return nil }
        return GSFrame(cmd: b[0], action: b[1], payload: [b[2], b[3]])
    }

    func parse(_ frame: GSFrame?) -> [UInt8]? {
        guard let frame, frame.cmd == query.cmd, frame.action == query.action,
              frame.payload.count == query.payload.count else { return nil }
        let b = frame.payload
        switch self {
        case .motors:
            guard b[0] == 0, [b[1], b[5]].allSatisfy({ $0 <= 100 && $0 % 25 == 0 }) else { return nil }
        case .modes:
            guard b.allSatisfy({ $0 == 1 || $0 == 2 }) else { return nil }
        case .stickMode:
            guard b[0] == 0, b[1] <= 1 else { return nil }
        case .threshold:
            guard b[0] == 0, b[1] <= 100 else { return nil }
        case .curve(let index):
            guard b[0] == index, b[1...10].allSatisfy({ $0 <= 100 }),
                  b[1] < b[9], b[2] <= b[10] else { return nil }
        }
        return b
    }

    func write(_ bytes: [UInt8]) -> GSFrame? {
        var f = query
        f.payload = bytes
        guard parse(f) != nil else { return nil }
        switch self {
        case .modes, .curve: f.action = 1
        case .threshold, .stickMode, .motors: f.payload[0] = 1
        }
        return f
    }
}

struct NovaAxis: Equatable {
    var dead = 5.0
    var anti = 0.0
    var end = 100.0
    var antiEnd = 100.0
    var curvature = 50.0
    var preset = 0
    var quick = 0
    var stickMode = 0
}

@MainActor
protocol NovaSettingsLink: AnyObject {
    func novaRequest(_ frame: GSFrame) async -> GSFrame?
    func close()
}
extension HIDSession: NovaSettingsLink {}

@MainActor
final class NovaSettings: ObservableObject {
    @Published var axes = [NovaAxis(), NovaAxis()]
    @Published var motors: [UInt8] = [50, 50]
    @Published private(set) var busy = false
    @Published private(set) var message = "正在读取…"
    @Published private(set) var original: [NovaRegister: [UInt8]] = [:]
    private var session: (any NovaSettingsLink)?
    private var generation = 0
    private var page = Page.sticks
    private var registers: [NovaRegister] {
        switch page {
        case .sticks: return [.curve(1), .curve(2), .stickMode(0), .stickMode(1)]
        case .triggers: return [.threshold(5), .threshold(7), .threshold(6), .threshold(8), .curve(3), .curve(4), .modes]
        case .vibrations: return [.motors]
        default: return []
        }
    }

    func stop() {
        generation += 1
        session?.close()
        session = nil
        busy = false
        original = [:]
    }

    func load(_ page: Page) async {
        stop()
        let devices = HIDHub.shared.devices().filter(NovaModel.second.matches)
        guard devices.count == 1, let d = devices.first else {
            message = devices.isEmpty ? "未找到启明星 2 USB 配置接口" : "请只连接一台启明星 2"
            return
        }
        let link = HIDSession(device: d.device, write: .output, read: .callback)
        await load(page, using: link)
    }

    func load(_ page: Page, using link: any NovaSettingsLink) async {
        self.page = page
        session = link
        busy = true
        let token = generation
        message = "正在读取手柄设置…"
        let values = await read(link, registers)
        guard token == generation else { return }
        adopt(page, values)
        message = values.isEmpty ? "读取失败 · 请检查 USB 连接和权限" :
            (values.count == registers.count ? "已读取手柄设置" : "仅读取到部分设置 · 未读到的项目不可编辑")
        busy = false
    }

    private func read(_ link: any NovaSettingsLink, _ keys: [NovaRegister]) async -> [NovaRegister: [UInt8]] {
        var result: [NovaRegister: [UInt8]] = [:]
        for key in keys {
            guard link === session, !Task.isCancelled else { break }
            result[key] = key.parse(await link.novaRequest(key.query))
        }
        return result
    }

    func adopt(_ page: Page, _ values: [NovaRegister: [UInt8]]) {
        self.page = page
        original = values
        axes = [NovaAxis(), NovaAxis()]
        if let b = values[.motors] { motors = [b[1], b[5]] }
        for i in 0...1 {
            if let b = curve(i) {
                axes[i].dead = Double(b[1])
                axes[i].anti = Double(b[2])
                axes[i].end = Double(b[9])
                axes[i].antiEnd = Double(b[10])
                axes[i].preset = Int(b[11])
                axes[i].curvature = Double(b[12])
            }
            if let b = values[.threshold(5+i)] { axes[i].dead = Double(b[1]) }
            if let b = values[.threshold(7+i)] { axes[i].end = 100 - Double(b[1]) }
            if let b = values[.stickMode(i)] { axes[i].stickMode = Int(b[1]) }
            if let b = values[.modes] { axes[i].quick = b[i] == 1 ? 1 : 0 }
        }
    }

    func curve(_ i: Int) -> [UInt8]? { original[.curve((page == .sticks ? 1 : 3) + i)] }

    func hasRange(_ i: Int) -> Bool {
        if page == .sticks { return curve(i) != nil }
        guard let start = original[.threshold(5+i)], let end = original[.threshold(7+i)],
              Int(start[1]) + Int(end[1]) < 100 else { return false }
        guard let b = curve(i) else { return true }
        return b[1] == start[1] && b[9] == 100 - end[1]
    }

    var changes: [(NovaRegister, [UInt8])] {
        var result: [(NovaRegister, [UInt8])] = []
        for key in registers {
            guard var b = original[key] else { continue }
            switch key {
            case .motors: b[1] = motors[0]; b[5] = motors[1]
            case .modes:
                for i in 0...1 { b[i] = axes[i].quick == 0 ? 2 : 1 }
            case .stickMode(let i): b[1] = UInt8(axes[i].stickMode)
            case .threshold(let n):
                let i = (n - 5) % 2
                guard hasRange(i) else { continue }
                b[1] = UInt8(n < 7 ? axes[i].dead : 100 - axes[i].end)
            case .curve(let n):
                let i = (n - 1) % 2
                let a = axes[i]
                if hasRange(i) { b[1] = UInt8(a.dead); b[9] = UInt8(a.end) }
                b[2] = UInt8(a.anti)
                b[11] = UInt8(a.preset)
                b[12] = UInt8(a.curvature)
            }
            if b != original[key] { result.append((key, b)) }
        }
        return result
    }

    func apply() async {
        let writes = changes
        guard let link = session, !busy, !writes.isEmpty,
              writes.allSatisfy({ $0.0.write($0.1) != nil }) else { return }
        let token = generation
        busy = true
        defer { if token == generation { busy = false } }
        message = "正在核对原值…"
        let current = await read(link, registers)
        guard token == generation, !Task.isCancelled else { return }
        guard current == original else {
            message = "原值已变化或读取不完整 · 未写入，请重新读取"
            return
        }
        var expected = original
        message = "正在写入并回读…"
        for (key, bytes) in writes {
            guard token == generation, let packet = key.write(bytes) else { return }
            expected[key] = bytes
            _ = await link.novaRequest(packet)
            guard token == generation else { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard token == generation else { return }
            if key.parse(await link.novaRequest(key.query)) != bytes { break }
        }
        guard token == generation else { return }
        let actual = await read(link, registers)
        guard token == generation else { return }
        let complete = actual == expected && writes.allSatisfy { actual[$0.0] == $0.1 }
        adopt(page, actual)
        message = complete ? "已写入并回读确认" : "未能确认全部改动 · 可能部分写入，请重新读取"
    }
}
