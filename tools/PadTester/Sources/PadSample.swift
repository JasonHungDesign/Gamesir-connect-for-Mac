import Foundation
import CoreGraphics

/// 与主 App `GamepadSample` 一致的按键编号，直接对应 PadArt 热区 ID。
struct PadSample: Equatable {
    var pressed: Set<UInt8> = []
    var left: CGPoint = .zero
    var right: CGPoint = .zero
    var lt: Double = 0
    var rt: Double = 0
    /// 这一帧来自哪条通道，界面上标出来，免得把「没解码」误当成「没按键」
    var source: String = ""

    static let home: UInt8 = 250
    static let mode: UInt8 = 251

    static func label(_ id: UInt8) -> String {
        switch id {
        case 0: return "B"
        case 1: return "A"
        case 2: return "Y"
        case 3: return "X"
        case 4: return "LB"
        case 5: return "LT"
        case 6: return "L3"
        case 7: return "RB"
        case 8: return "RT"
        case 9: return "R3"
        case 10: return "−"
        case 11: return "＋"
        case 12: return "十字左"
        case 13: return "十字右"
        case 14: return "十字上"
        case 15: return "十字下"
        case 36: return "L4"
        case 37: return "R4"
        case 45: return "截图"
        case 250: return "Home"
        case 251: return "M"
        default: return "#\(id)"
        }
    }

    /// SAPJoy 状态帧：`06 1A 0A 03` + 10 字节数据。
    /// 数据位：0-3 摇杆、4-5 扳机、6-7 按键位域、8 Home/截图/M、9 背键。
    /// 100E 与 103E 都是这条通道，所以在有线 Xbox 模式下没有 GCController 也能点亮按键。
    static func sapJoy(_ bytes: [UInt8]) -> PadSample? {
        var frame = bytes
        if frame.first == 0x06 { frame = Array(frame.dropFirst()) }
        guard frame.count >= 13,
              frame[0] == 0x1A, frame[1] == 0x0A, frame[2] == 0x03 else { return nil }
        let data = Array(frame[3..<13])

        func axis(_ raw: UInt8) -> CGFloat {
            let centered = Double(raw) - 128
            return CGFloat(centered / (centered < 0 ? 128 : 127))
        }

        let bits: [(byte: Int, bit: Int, id: UInt8)] = [
            (6, 0, 0), (6, 1, 1), (6, 2, 2), (6, 3, 3),
            (6, 4, 4), (6, 5, 5), (6, 6, 6), (6, 7, 7),
            (7, 0, 8), (7, 1, 9), (7, 2, 10), (7, 3, 11),
            (7, 4, 12), (7, 5, 13), (7, 6, 14), (7, 7, 15),
            (8, 0, home), (8, 1, 45), (8, 2, mode),
            (9, 0, 36), (9, 1, 37)
        ]
        var pressed = Set<UInt8>()
        for entry in bits where data[entry.byte] & (1 << entry.bit) != 0 {
            pressed.insert(entry.id)
        }
        return PadSample(pressed: pressed,
                         left: CGPoint(x: axis(data[0]), y: -axis(data[1])),
                         right: CGPoint(x: axis(data[2]), y: -axis(data[3])),
                         lt: Double(data[4]) / 255,
                         rt: Double(data[5]) / 255,
                         source: "SAPJoy 0x06 解码")
    }
}
