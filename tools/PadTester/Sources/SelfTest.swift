import Foundation
import GameController

/// `PadTester --selftest`：不开窗口，直接打印当前枚举与判定结果，用于脚本化核对。
enum SelfTest {
    static func runAndExit() {
        Task { @MainActor in
            let hid = HIDEngine()
            let pads = GamepadEngine()
            pads.attach(hid)
            try? await Task.sleep(nanoseconds: 2_200_000_000)

            print("=== HID 接口 ===")
            if hid.snapshots.isEmpty {
                print("（无）蓝牙私有 3537:100F 不生成 HID 节点，属预期")
            }
            for snap in hid.snapshots {
                let config = snap.identity?.configurable == true ? "可改键" : "无配置通道"
                print(String(format: "  %@  %04X:%04X  %@  report0x%02X %dB  %dHz  desc %dB  %@",
                             snap.modeName, snap.vid, snap.pid, snap.transport,
                             snap.reportID, snap.reportLength, snap.rate, snap.descriptorLength, config))
                print("     \(snap.latest.map { String(format: "%02X", $0) }.joined(separator: " "))")
            }

            print("=== 按键源 ===")
            if let sample = hid.sample ?? pads.sample {
                let names = sample.pressed.sorted().map { PadSample.label($0) }
                print("  \(sample.source) · 按下 \(names.isEmpty ? "无" : names.joined(separator: " ")) · "
                      + String(format: "LX %+.2f LY %+.2f RX %+.2f RY %+.2f LT %.2f RT %.2f",
                               sample.left.x, sample.left.y, sample.right.x, sample.right.y, sample.lt, sample.rt))
            } else {
                print("（无按键源：这条接口没有可解码的按键帧）")
            }

            print("=== 游戏输入层（GCController） ===")
            if pads.pads.isEmpty {
                print("（macOS 未把手柄识别为游戏控制器）")
            }
            for pad in pads.pads {
                print("  \(pad.vendor) · \(pad.profile) · \(pad.category)")
            }

            print("=== 身份对照 ===")
            for identity in IdentityCatalog.all {
                print(String(format: "  %04X:%04X  %@  %@",
                             identity.vid, identity.pid, identity.mode,
                             identity.testable ? "可测" : "不可测"))
            }
            exit(0)
        }
        RunLoop.main.run()
    }
}
