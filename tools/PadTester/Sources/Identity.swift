import Foundation

/// 实测过的 GameSir 身份。用于把 HID 枚举结果翻译成「哪个模式、能不能读配置」。
struct KnownIdentity: Identifiable {
    let vid: Int
    let pid: Int
    /// 模式名，例如「有线 Xbox」
    let mode: String
    /// 设备在系统里的产品名，仅作参考
    let productName: String
    /// 是否暴露厂商 SAPJoy 配置通道（0xFFA0 + 0x06/0x07）
    let configurable: Bool
    /// 这一身份下能否读到输入（决定测试工具可用性）
    let testable: Bool
    let note: String

    var id: String { String(format: "%04X:%04X", vid, pid) }
    var label: String { String(format: "%@ · %04X:%04X", mode, vid, pid) }
    var hexID: String { String(format: "%04X:%04X", vid, pid) }
}

enum IdentityCatalog {
    /// 逐条对应 -local/mode-readings.md 的实测记录。
    static let all: [KnownIdentity] = [
        KnownIdentity(vid: 0x3537, pid: 0x100E, mode: "有线 Xbox", productName: "Xbox 360 for Windows Controller",
                      configurable: true, testable: true,
                      note: "描述符内含 0xFFA0 厂商集合与 0x06/0x07 报表，可读写配置"),
        KnownIdentity(vid: 0x3537, pid: 0x103E, mode: "接收器配置口", productName: "GameSir-Dongle",
                      configurable: true, testable: true,
                      note: "同一套 SAPJoy 通道；本版帮助与文档不再引导该路径"),
        KnownIdentity(vid: 0x3537, pid: 0x100F, mode: "蓝牙私有 BLE", productName: "GameSir-Nova Pro",
                      configurable: false, testable: false,
                      note: "蓝牙链路能连上，但 macOS 不生成 HID 节点，无法读取也无法测试"),
        KnownIdentity(vid: 0x045E, pid: 0x028E, mode: "XInput 身份", productName: "USB Controller",
                      configurable: false, testable: true,
                      note: "由 macOS Xbox 驱动独占，只有 8 字节震动报告，写不进配置"),
        KnownIdentity(vid: 0x054C, pid: 0x09CC, mode: "DS4（有线）", productName: "Wireless Controller",
                      configurable: false, testable: true,
                      note: "索尼原生协议，配置通道是 feature 报表，不含 GameSir 配置命令"),
        KnownIdentity(vid: 0x054C, pid: 0x05C4, mode: "DS4（蓝牙）", productName: "DUALSHOCK 4 Wireless Controller",
                      configurable: false, testable: true,
                      note: "输出 0x11 带 CRC，回包恒为零，无配置通道"),
        KnownIdentity(vid: 0x057E, pid: 0x2009, mode: "Switch Pro（有线/蓝牙）", productName: "Pro Controller",
                      configurable: false, testable: true,
                      note: "任天堂子命令可通，回包走 0x81（有线）/ 0x21（蓝牙），但无 GameSir 配置命令")
    ]

    static func match(vid: Int, pid: Int) -> KnownIdentity? {
        all.first { $0.vid == vid && $0.pid == pid }
    }

    static func name(vid: Int, pid: Int, transport: String) -> String {
        guard let id = match(vid: vid, pid: pid) else {
            return "未登记型号"
        }
        var mode = id.mode
        if id.pid == 0x2009 { mode = transport == "Bluetooth Low Energy" ? "Switch Pro（蓝牙）" : "Switch Pro（有线）" }
        return mode
    }
}

struct StreamInfo: Identifiable {
    let id: Int
    let rate: Int
    let length: Int
}

/// 每秒刷新给界面的一帧快照。
struct PadSnapshot: Identifiable {
    let id: String
    let vid: Int
    let pid: Int
    let product: String
    let transport: String
    let reportID: Int
    let reportLength: Int
    let descriptorLength: Int
    let rate: Int
    let frames: Int
    let latest: [UInt8]
    let changed: Set<Int>
    let identity: KnownIdentity?
    let modeName: String
    let streams: [StreamInfo]
}

struct PadEvent: Identifiable {
    let id = UUID()
    let time: Date
    let mode: String
    let text: String
}

/// 每个模式一行验证记录：切到该模式后按到过哪些键。
struct ModeRecord: Identifiable {
    let id = UUID()
    let mode: String
    let identity: String
    var firstSeen: Date
    var frames: Int
    var buttons: Set<String>
    var note: String
}
