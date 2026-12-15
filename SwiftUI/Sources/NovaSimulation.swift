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
