import Foundation

/// 命令行入口：既有协议自检，也能在没有 GUI 的情况下枚举 / 试探设备。
enum SelfTest {
    static func runAndExit() -> Never {
        let args = CommandLine.arguments
        let doProbe = args.contains("--probe")

        Task { @MainActor in
            codec()
            sapJoyWire()
            controllerAdapters()
            novaKeys()
            if NovaSimulation.enabled {
                await NovaSimulation.shared.check()
                exit(0)
            }

            HIDHub.shared.start()
            try? await Task.sleep(nanoseconds: 700_000_000)

            let all = HIDHub.shared.devices()
            print("\n=== HID 接口 \(all.count) 个 ===")
            for d in all {
                print((d.plausible ? "· " : "× ") + d.summaryLine)
            }
            if all.contains(where: \.isXbox360Persona) {
                print("\n·  接收器处于 XInput 身份 045E:028E：HID 输出只接受 8 字节震动报告，厂商报告被系统驱动拒绝")
                print("   配置读写需接收器处于 3537:103E：再按一次 M＋Home 切回，切回后会自动重连")
            }

            let cands = HIDHub.shared.candidates()
            print("\n候选(非 Apple / 非键鼠) \(cands.count) 个")
            for d in cands {
                print("    " + d.summaryLine)
            }

            if doProbe {
                print("\n=== 试探 BaseInfo ===")
                if cands.isEmpty {
                    print("没有候选设备。插上手柄再试。")
                }
                for d in cands.sorted(by: { $0.plausible && !$1.plausible }) {
                    if let (s, f) = await HIDSession.attach(d, preferred: nil, timeout: 0.35) {
                        print("✓ 命中 \(d.product)  \(d.idString)  通道 \(s.modeLabel)")
                        print("  BaseInfo: \(f.hex)")
                        s.close()
                    } else {
                        print("× \(d.product) \(d.idString) 四种通道均无响应")
                    }
                }
            }
            exit(0)
        }

        RunLoop.main.run()
        exit(0)
    }

    private static func novaKeys() {
        let report = [UInt8](arrayLiteral: 0xF4, 0, 23, 0, 0x41, 0, 0x81, 1,
                             0, 0x80, 0xFF, 0x7F, 0, 0, 0, 0, 128, 0, 0, 0, 0, 0, 0)
        let sample = Nova2InputReport.decode(report)
        precondition(sample?.pressed == [1, 4, 5, 14, 36, 37])
        precondition(sample?.left.x == -1 && sample?.left.y == -1)
        precondition(sample?.lt == 128.0 / 255 && sample?.rt == 0)
        precondition(Nova2InputReport.decode(Array(report.dropLast())) == nil)
        precondition(Array(GSFrameCodec.encode(cmd: 0xF3, action: 1, payload: [2]).prefix(5))
                     == [0xF3, 1, 5, 2, 0xFB])

        let front = PhotoPadArt.nova(.lite)
        let both = PhotoPadArt.nova(.second)
        precondition(front.availableAngles == [.front, .oblique] && both.availableAngles == [.front, .oblique, .rear])
        for art in [front, both] {
            let scene = art.scene(.oblique)!
            precondition(Set(scene.parts.map(\.id)) == Set(NovaModel.lite.targets))
            precondition(scene.parts.count == NovaModel.lite.targets.count)
            for part in scene.parts {
                precondition(part.x >= 0 && part.y >= 0 && part.x + part.width <= scene.width
                             && part.y + part.height <= scene.height)
            }
            for (trigger, bumper) in [(UInt8(5), UInt8(4)), (UInt8(8), UInt8(7))] {
                let upper = scene.parts.first { $0.id == trigger }!
                let lower = scene.parts.first { $0.id == bumper }!
                precondition(upper.y < lower.y && abs(upper.x - lower.x) < upper.width / 2)
            }
        }
        precondition(!NovaModel.lite.sources.contains(36) && !NovaModel.lite.sources.contains(37))
        let spots = Set(both.availableAngles.flatMap { both.scene($0)!.parts.map(\.id) })
        precondition(spots == Set(NovaModel.second.sources))
        let frame = GSFrameCodec.encode(cmd: 0xF1, action: 0, payload: NovaWire.query(.f1, key: 36))
        precondition(Array(frame.prefix(9)) == [0xF1,0,9,0xCB,0,0,0,0,0xC5])
        let reply = GSFrame(cmd: 0xF1, action: 0, payload: [0xCB,1,0xB4,0,0])
        let record = NovaWire.parse(reply, format: .f1, key: 36)!
        precondition(record.target == 1 && NovaWire.parse(reply, format: .f1, key: 37) == nil)
        precondition(NovaWire.replacement(record, target: 0) == [0xCB,1,0xB5,0,0])
        precondition(NovaWire.replacement(record, target: nil) == [0xCB,1,0xD2,0,0])
        precondition(NovaWire.replacement(record, target: 37) == nil)
        let c3 = GSFrame(cmd: 43, action: 0, payload: [1,1,1,0,0,0,0,0,3,1])
        let old = NovaWire.parse(c3, format: .c3, key: 1)!
        precondition(NovaWire.replacement(old, target: 3) == [1,1,1,3,0,0,0,0,3,1])
        print("✓ Nova models, scenes, mapping frames and readback guards")
    }

    private static func controllerAdapters() {
        let requests = SegmentedProfileCodec.readRequests(profile: 1, length: 680)!
        precondition(requests.count == 12 && requests.last == [15, 4, 1, 2, 126, 42])
        precondition(SegmentedProfileCodec.readRequests(profile: 1, length: 2, offset: 65535) == nil)
        let original = (0..<680).map { UInt8(truncatingIfNeeded: $0) }
        let packets = SegmentedProfileCodec.writeRequests(profile: 1, original: original,
                                                          replacements: [58: 99])!
        precondition(packets.allSatisfy { $0.count == 64 })
        let decoded = packets.flatMap { Array($0[6..<(6 + Int($0[5]))]) }
        var expected = original; expected[58] = 99
        precondition(decoded == expected, "preserve unedited profile bytes")
        precondition(SegmentedProfileCodec.writeRequests(profile: 1, original: original,
                                                         replacements: [680: 1]) == nil)
        for identity in ControllerCatalog.identities {
            precondition(ControllerAdapter.profile(for: identity.model) != nil, "missing adapter \(identity.model)")
            if identity.assetsFolder != nil {
                precondition(PhotoPadArt.preview(for: identity)?.image("front") != nil,
                             "missing artwork \(identity.assetsFolder!)")
            }
        }
        let receiverCandidates = ControllerCatalog.identities.filter { $0.productID == 0x103E }
        precondition(ControllerAdapter.uniqueIdentity(receiverCandidates) == nil,
                     "shared receiver PID must not choose an arbitrary controller")
        print("✓ adapter registry / bundled covers / segmented profile boundaries")
    }

    private static func codec() {
        print("=== 帧编解码自检 ===")

        let mapping = KeyMapping(keyID: 36,
                                 maps: [MapEntry(mode: 1, keyID: 1), .none, .none],
                                 turbo: 0, toggle: 0)
        let payload = mapping.payload()
        let frame = GSFrameCodec.encode(cmd: GSCmd.keyMapping.rawValue,
                                       action: GSAction.write.rawValue,
                                       payload: payload)
        print("载荷      \(payload.map { String(format: "%02X", $0) }.joined(separator: " "))")
        print("帧长度    \(frame.count)")
        var sum = 0
        for i in 0..<13 { sum = (sum + Int(frame[i])) & 0xFF }
        print("checksum  \(String(format: "%02X", frame[13]))  期望 \(String(format: "%02X", sum))")

        // 模拟回包：设备用 action=query 回同样载荷，前置 report id 0
        let reply = GSFrameCodec.encode(cmd: GSCmd.keyMapping.rawValue,
                                       action: GSAction.query.rawValue,
                                       payload: payload)
        let withID: [UInt8] = [0] + reply
        if let d = GSFrameCodec.decode(withID), let m = KeyMapping.decode(d.payload) {
            print("解码      cmd=0x\(String(format: "%02X", d.cmd))  \(m.summary)")
        } else {
            print("解码失败")
        }
        let plain = GSFrameCodec.decode(reply)
        print("无 report id 也能解: \(plain != nil)")

        print("组合键    \(KeyMapping(keyID: 37, maps: [MapEntry(mode: 1, keyID: 4), MapEntry(mode: 1, keyID: 7), .none], turbo: 0, toggle: 0).summary)")
        print("连发      \(KeyMapping(keyID: 36, maps: [MapEntry(mode: 1, keyID: 7), .none, .none], turbo: 12, toggle: 0).summary)")
        print("归一化    有效个数 \(KeyMapping(keyID: 39, maps: [.none, MapEntry(mode: 1, keyID: 1), .none], turbo: 0, toggle: 0).normalized().mappingID)")
    }

    private static func sapJoyWire() {
        print("\n=== SAPJoy HID 帧自检 ===")
        let mappingGet = SAPJoyReportCodec.outputReport(
            reportID: 0x07, command: [0x05, 0x05, 0x02, 0x00, 0x24], reportLength: 64)
        print("完整报告  \(mappingGet?.prefix(6).map { String(format: "%02X", $0) }.joined(separator: " ") ?? "失败") · 长度 \(mappingGet?.count ?? 0)")
        let shortAckWithoutID: [UInt8] = [0x04, 0x08, 0x03, 0x00]
        let shortAckWithID: [UInt8] = [0x04, 0x04, 0x08, 0x03, 0x00]
        let normalizedA = SAPJoyReportCodec.inputFrame(
            callbackReportID: 0x04, bytes: shortAckWithoutID,
            expectedReportID: 0x04, object: 0x08, operation: 0x03)
        let normalizedB = SAPJoyReportCodec.inputFrame(
            callbackReportID: 0x04, bytes: shortAckWithID,
            expectedReportID: 0x04, object: 0x08, operation: 0x03)
        print("短 ACK    buffer含/不含report ID均识别：\(normalizedA == shortAckWithoutID && normalizedB == shortAckWithoutID)")
        var liveFrame: [UInt8] = [0x1A, 0x0A, 0x03] + Array(repeating: 0, count: 23)
        for (left, right): (UInt8, UInt8) in [(0, 255), (64, 128), (255, 0)] {
            liveFrame[7] = left
            liveFrame[8] = right
            for report in [liveFrame, [0x06] + liveFrame] {
                let sample = GamepadSample.sapJoy(reportID: 0x06, bytes: report)
                guard sample?.lt == Double(left) / 255, sample?.rt == Double(right) / 255 else {
                    print("扳机自检失败：LT=\(left)，RT=\(right)")
                    exit(1)
                }
            }
        }
        print("扳机自检：左右独立，零点、中间值和满行程读数通过")
        let colorBlock = SAPJoyPanelBlock.lightColor(4)
        let color: [UInt8] = [4, 40, 100, 50] + Array(repeating: 0, count: 9)
        var echo = color
        echo[1] = 39
        precondition(colorBlock.matchesReadback(echo, expected: color))
        echo[1] = 38
        precondition(!colorBlock.matchesReadback(echo, expected: color))
        echo = color
        echo[2] = 99
        precondition(!colorBlock.matchesReadback(echo, expected: color))
        var wrapped = color
        wrapped[1] = 0
        echo = wrapped
        echo[1] = 255
        precondition(colorBlock.matchesReadback(echo, expected: wrapped))
        print("灯条自检：色相量化与环绕通过，拒绝实际颜色不一致")
        print("超长命令  拒绝截断：\(SAPJoyReportCodec.outputReport(reportID: 7, command: Array(repeating: 0, count: 64), reportLength: 64) == nil)")
    }
}
