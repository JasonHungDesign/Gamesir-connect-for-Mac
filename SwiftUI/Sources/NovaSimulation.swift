import Foundation

@MainActor
protocol NovaTransport: AnyObject {
    func request(cmd: UInt8, action: UInt8, payload: [UInt8], timeout: TimeInterval) async -> GSFrame?
    func close()
}
extension HIDSession: NovaTransport {}

@MainActor
final class NovaSimulation: NovaTransport {
    static let enabled = CommandLine.arguments.contains("--simulate-nova2")
    static let shared = NovaSimulation()
    private var records = [UInt8: [UInt8]]()
    func close() {}

    func request(cmd: UInt8, action: UInt8, payload: [UInt8], timeout: TimeInterval) async -> GSFrame? {
        guard Self.enabled, cmd == 0xF1, action <= 1, payload.count == 5,
              let frame = GSFrameCodec.decode(GSFrameCodec.encode(cmd: cmd, action: action, payload: payload)),
              NovaWire.codes.values.contains(frame.payload[0]) else { return nil }
        let key = frame.payload[0]
        if action == 1 { records[key] = frame.payload }
        return GSFrameCodec.decode(GSFrameCodec.encode(cmd: cmd, action: action,
            payload: records[key] ?? [key, 1, 0xD2, 0, 0]))
    }

    func input(_ t: Double) -> GamepadSample {
        let keys = NovaModel.second.sources
        let source = keys[Int(t) % keys.count]
        let mapped = records[NovaWire.codes[source]!]?[2]
        let key = NovaWire.codes.first { $0.value == mapped }?.key ?? source
        let lt = (1 - cos(t * .pi)) / 2
        return GamepadSample(pressed: t.truncatingRemainder(dividingBy: 1) < 0.7 ? [key] : [],
            left: CGPoint(x: sin(t), y: cos(t)), right: CGPoint(x: cos(t), y: sin(t)), lt: lt, rt: 1 - lt)
    }

    func check() async {
        await checkNovaSettings()
        let model = AppModel()
        model.start()
        precondition(model.novaModel == .second)
        let editor = NovaEditor()
        for key in NovaModel.second.sources {
            await editor.select(key, on: .second)
            precondition(editor.original != nil && editor.target == nil)
        }
        for (key, target) in [(UInt8(36), UInt8(1)), (37, 0), (1, 0)] {
            await editor.select(key, on: .second)
            editor.target = target
            await editor.apply()
            precondition(editor.original?.target == target)
            editor.stop()
            await editor.select(key, on: .second)
            precondition(editor.target == target && input(Double(NovaModel.second.sources.firstIndex(of: key)!)).pressed == [target])
            editor.target = nil
            await editor.apply()
            precondition(editor.original != nil && editor.original?.target == nil)
            print("PASS mapping + reopen + reset", key, target)
        }
        precondition(input(0).lt == 0 && abs(input(0.5).lt - 0.5) < 0.001 && input(1).rt == 0)
        print("PASS Nova 2 simulation, 19 sources, trigger samples")
    }
}

@MainActor
private final class NovaSettingsFixture: NovaSettingsLink {
    var values: [NovaRegister: [UInt8]] = [:]
    var writes = 0
    var ignoreWrites = false
    func close() {}

    func novaRequest(_ frame: GSFrame) async -> GSFrame? {
        let bytes = NovaRegister.encode(frame)
        guard let f = frame.cmd == 0x21 ? NovaRegister.decodeModes(bytes) : GSFrameCodec.decode(bytes) else { return nil }
        let key: NovaRegister
        var b = f.payload
        let writing: Bool
        switch f.cmd {
        case 0x25: key = .motors; writing = b[0] == 1; b[0] = 0
        case 0x23: key = .stickMode(Int(f.action) - 16); writing = b[0] == 1; b[0] = 0
        case 7: key = .threshold(Int(f.action)); writing = b[0] == 1; b[0] = 0
        case 0x21: key = .modes; writing = f.action == 1
        case 0xF0: key = .curve(Int(b[0])); writing = f.action == 1
        default: return nil
        }
        if writing {
            writes += 1
            if !ignoreWrites { values[key] = b }
            return nil // readback must decide success even without an ACK
        }
        guard let data = values[key] else { return nil }
        return GSFrame(cmd: f.cmd, action: f.action, payload: data)
    }
}

@MainActor
private func checkNovaSettings() async {
    let link = NovaSettingsFixture()
    let editor = NovaSettings()
    func load(_ page: Page) async {
        editor.stop()
        await editor.load(page, using: link)
        precondition(editor.changes.isEmpty)
    }
    let mode = NovaRegister.modes
    precondition(NovaRegister.encode(mode.query).prefix(5) == [0x21, 0, 0, 0, 0x21])
    precondition(NovaRegister.decodeModes([0x21, 0, 1, 2, 0]) == nil)
    precondition(NovaRegister.encode(NovaRegister.threshold(5).query).prefix(6) == [7, 5, 6, 0, 0, 18])
    precondition(NovaRegister.curve(1).parse(NovaRegister.curve(2).query) == nil)
    link.values[.motors] = [0, 25, 3, 0, 0, 75, 3, 0, 0]
    await load(.vibrations)
    editor.motors[0] = 100
    await editor.apply()
    precondition(link.values[.motors] == [0, 100, 3, 0, 0, 75, 3, 0, 0])
    editor.motors[0] = 0
    link.values[.motors]?[5] = 50
    await editor.apply()
    precondition(link.writes == 1)
    link.values[.curve(1)] = [1, 5, 0, 25, 25, 50, 50, 75, 75, 100, 100, 0, 50]
    link.values[.stickMode(0)] = [0, 1]
    await load(.sticks)
    precondition(!editor.hasRange(1))
    editor.axes[0].dead = 9
    editor.axes[0].stickMode = 0
    await editor.apply()
    precondition(link.values[.curve(1)] == [1, 9, 0, 25, 25, 50, 50, 75, 75, 100, 100, 0, 50])
    precondition(link.values[.stickMode(0)] == [0, 0])
    link.values[.threshold(6)] = [0, 5]
    link.values[.threshold(8)] = [0, 10]
    link.values[.modes] = [1, 2]
    link.values[.curve(4)] = [4, 5, 0, 25, 25, 50, 50, 75, 75, 90, 100, 0, 50]
    await load(.triggers)
    editor.axes[1].dead = 7
    editor.axes[1].anti = 2
    editor.axes[1].quick = 1
    await editor.apply()
    precondition(link.values[.modes] == [1, 1] && link.values[.threshold(6)] == [0, 7])
    precondition(link.values[.curve(4)]?[2] == 2 && editor.changes.isEmpty)
    link.ignoreWrites = true
    editor.axes[1].quick = 0
    await editor.apply()
    precondition(editor.axes[1].quick == 1 && editor.message.contains("未能确认"))
    editor.stop()
    print("PASS Nova 2 settings: sticks, triggers, motors, stale values, ignored writes")
}
