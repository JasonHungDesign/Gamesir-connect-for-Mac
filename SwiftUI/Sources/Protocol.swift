import Foundation

// MARK: - 帧编解码（协议提取自 GameSir Connect v1.14.5，详见 PROTOCOL.md）

enum GSCmd: UInt8 {
    case baseInfo        = 32
    case heartbeat       = 33
    case enterUpgrade    = 34
    case chargeSleep     = 36
    case reportRate      = 38
    case light           = 39
    case vibration       = 40
    case keyMapping      = 43
    case motion          = 44
    case stick           = 45
    case stickCenter     = 46
    case trigger         = 48
    case profileSwitch   = 50
    case profileName     = 51
    case keyMappingBatch = 53
}

enum GSAction: UInt8 {
    case query = 0
    case write = 1
    case reset = 2
    case test  = 3
}

struct GSFrame {
    var cmd: UInt8
    var action: UInt8
    var payload: [UInt8]

    var hex: String { payload.map { String(format: "%02X", $0) }.joined(separator: " ") }
}

enum GSFrameCodec {
    static let frameLength = 64

    /// [cmd][action][len][payload…][checksum]，补零到 64 字节。checksum = 前面所有字节累加 & 0xFF。
    static func encode(cmd: UInt8, action: UInt8, payload: [UInt8] = []) -> [UInt8] {
        let n = payload.count + 4
        assert(n <= frameLength, "payload too long: \(payload.count)")
        var buf = [UInt8](repeating: 0, count: frameLength)
        buf[0] = cmd
        buf[1] = action
        buf[2] = UInt8(truncatingIfNeeded: n)
        for (i, b) in payload.enumerated() where 3 + i < frameLength {
            buf[3 + i] = b
        }
        guard n >= 4, n <= frameLength else { return buf }
        var sum = 0
        for i in 0..<(n - 1) { sum = (sum + Int(buf[i])) & 0xFF }
        buf[n - 1] = UInt8(sum)
        return buf
    }

    /// 回包首字节可能是 report id，也可能没有。两种都试。
    static func decode(_ raw: [UInt8]) -> GSFrame? {
        let candidates = [Array(raw.dropFirst()), raw]
        for cand in candidates {
            guard cand.count >= 4 else { continue }
            let n = Int(cand[2])
            guard n >= 4, n <= frameLength, n <= cand.count else { continue }
            var sum = 0
            for i in 0..<(n - 1) { sum = (sum + Int(cand[i])) & 0xFF }
            guard UInt8(truncatingIfNeeded: sum) == cand[n - 1] else { continue }
            return GSFrame(cmd: cand[0], action: cand[1], payload: Array(cand[3..<(n - 1)]))
        }
        return nil
    }
}

// MARK: - 按键表

struct PadKey: Identifiable, Hashable {
    let id: UInt8        // key_id
    let name: String     // 协议里的名字
    let label: String    // 界面显示
    let group: String

    static let all: [PadKey] = [
        .init(id: 0,  name: "CIR",    label: "B",    group: "正面"),
        .init(id: 1,  name: "CRO",    label: "A",    group: "正面"),
        .init(id: 2,  name: "TRI",    label: "Y",    group: "正面"),
        .init(id: 3,  name: "SQU",    label: "X",    group: "正面"),
        .init(id: 4,  name: "L1",     label: "LB",   group: "肩键"),
        .init(id: 5,  name: "L2",     label: "LT",   group: "肩键"),
        .init(id: 6,  name: "L3",     label: "L3",   group: "摇杆"),
        .init(id: 7,  name: "R1",     label: "RB",   group: "肩键"),
        .init(id: 8,  name: "R2",     label: "RT",   group: "肩键"),
        .init(id: 9,  name: "R3",     label: "R3",   group: "摇杆"),
        .init(id: 10, name: "Sel",    label: "View", group: "系统"),
        .init(id: 11, name: "Sta",    label: "Menu", group: "系统"),
        .init(id: 12, name: "Left",   label: "←",    group: "十字键"),
        .init(id: 13, name: "Right",  label: "→",    group: "十字键"),
        .init(id: 14, name: "Up",     label: "↑",    group: "十字键"),
        .init(id: 15, name: "Under",  label: "↓",    group: "十字键"),
        .init(id: 36, name: "FL1",    label: "M1",   group: "背面"),
        .init(id: 37, name: "FR1",    label: "M2",   group: "背面"),
        .init(id: 38, name: "FL2",    label: "M3",   group: "背面"),
        .init(id: 39, name: "FR2",    label: "M4",   group: "背面"),
        .init(id: 40, name: "FL3",    label: "M5",   group: "背面"),
        .init(id: 41, name: "FR3",    label: "M6",   group: "背面"),
        .init(id: 45, name: "Camera", label: "截图", group: "系统"),
    ]

    static let byID: [UInt8: PadKey] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func label(_ id: UInt8) -> String {
        byID[id]?.label ?? String(format: "0x%02X", id)
    }

    static func detail(_ id: UInt8) -> String {
        guard let k = byID[id] else { return String(format: "0x%02X", id) }
        return "\(k.name) = \(k.id)"
    }
}

// MARK: - 映射

struct MapEntry: Equatable {
    var mode: UInt8
    var keyID: UInt8

    static let none = MapEntry(mode: 0, keyID: 0)
    var isEmpty: Bool { mode == 0 }
}

struct KeyMapping: Equatable {
    var keyID: UInt8
    var maps: [MapEntry]        // 恒为 3 项
    var turbo: UInt8
    var toggle: UInt8

    static func blank(_ keyID: UInt8) -> KeyMapping {
        KeyMapping(keyID: keyID, maps: [.none, .none, .none], turbo: 0, toggle: 0)
    }

    var liveCount: Int { maps.filter { !$0.isEmpty }.count }
    var mappingID: UInt8 { UInt8(liveCount) }
    var isModified: Bool { liveCount > 0 }

    /// 非零项前移、补齐到 3 项。mapping_id 由有效个数推导，不单独存。
    func normalized() -> KeyMapping {
        var out = self
        let live = maps.filter { !$0.isEmpty }.prefix(3)
        out.maps = Array(live) + Array(repeating: MapEntry.none, count: 3 - live.count)
        return out
    }

    func payload() -> [UInt8] {
        let m = normalized()
        var b = [UInt8](repeating: 0, count: 10)
        b[0] = keyID
        b[1] = m.mappingID
        for i in 0..<3 {
            b[2 + i * 2] = m.maps[i].mode
            b[3 + i * 2] = m.maps[i].keyID
        }
        b[8] = turbo
        b[9] = toggle
        return b
    }

    static func decode(_ p: [UInt8]) -> KeyMapping? {
        guard p.count >= 10 else { return nil }
        return KeyMapping(
            keyID: p[0],
            maps: (0..<3).map { MapEntry(mode: p[2 + $0 * 2], keyID: p[3 + $0 * 2]) },
            turbo: p[8],
            toggle: p[9]
        ).normalized()
    }

    var summary: String {
        let parts = maps.compactMap { e -> String? in
            switch e.mode {
            case 0: return nil
            case 1: return PadKey.label(e.keyID)
            case 4: return "Shift"
            default: return "mode\(e.mode):\(e.keyID)"
            }
        }
        var s = parts.isEmpty ? "原样" : parts.joined(separator: " + ")
        if turbo > 0 { s += "  连发×\(turbo)" }
        if toggle > 0 { s += "  切换" }
        return s
    }
}

// MARK: - 设备信息

struct DeviceInfo {
    var mac: String = ""
    var hw: Int = 0
    var bt: Int = 0
    var fw: Int = 0
    var year: Int = 0
    var month: Int = 0
    var day: Int = 0
    var model: String = ""
    var transport: String = ""

    static func parse(_ p: [UInt8], model: String, transport: String) -> DeviceInfo? {
        guard p.count >= 16 else { return nil }
        func u16(_ o: Int) -> Int { Int(p[o]) | (Int(p[o + 1]) << 8) }
        return DeviceInfo(
            mac: p[0..<6].map { String(format: "%02X", $0) }.joined(separator: ":"),
            hw: u16(6), bt: u16(8), fw: u16(10),
            year: u16(12), month: Int(p[14]), day: Int(p[15]),
            model: model, transport: transport
        )
    }
}

/// Parsed response to SAPJoy GetDeviceInfo (cmd 0x0A, sub 0x01).
/// This protocol message is read-only and is not the key-mapping protocol.
struct SAPJoyDeviceInfo {
    var deviceID: UInt8
    var firmware: Int
    var mac: String
    var battery: UInt8
    var themeID: UInt8

    static func decode(_ raw: [UInt8], reportID: UInt8, expectedReportID: UInt8) -> SAPJoyDeviceInfo? {
        // hidapi-style buffers include the report ID. IOKit callbacks may pass
        // it separately, in which case raw starts with the frame length.
        let body: [UInt8]
        if raw.first == expectedReportID {
            body = Array(raw.dropFirst())
        } else if reportID == expectedReportID {
            body = raw
        } else {
            return nil
        }
        guard body.count >= 14,
              [0x0E, 0x0F].contains(body[0]),
              body[1] == 0x0A, body[2] == 0x01 else { return nil }
        let mac = body[6..<12].map { String(format: "%02X", $0) }.joined(separator: ":")
        let firmware = Int(body[4]) | (Int(body[5]) << 8)
        return SAPJoyDeviceInfo(deviceID: body[3], firmware: firmware,
                                mac: mac, battery: body[12], themeID: body[13])
    }
}

/// IOKit transport framing for the numbered SAPJoy HID reports.
enum SAPJoyReportCodec {
    static func outputReport(reportID: UInt8, command: [UInt8], reportLength: Int) -> [UInt8]? {
        guard reportLength > 0, command.count + 1 <= reportLength else { return nil }
        var report = [UInt8](repeating: 0, count: reportLength)
        report[0] = reportID
        report.replaceSubrange(1..<(command.count + 1), with: command)
        return report
    }

    /// Normalize both callback conventions while requiring the expected object/op.
    /// That also handles short ACKs whose length byte happens to equal the report ID.
    static func inputFrame(callbackReportID: UInt32, bytes: [UInt8],
                           expectedReportID: UInt8, object: UInt8,
                           operation: UInt8) -> [UInt8]? {
        let callbackID = UInt8(truncatingIfNeeded: callbackReportID)
        var candidates: [[UInt8]] = []
        if callbackID == expectedReportID {
            candidates.append(bytes)
            if bytes.first == expectedReportID { candidates.append(Array(bytes.dropFirst())) }
        } else if callbackID == 0, bytes.first == expectedReportID {
            candidates.append(Array(bytes.dropFirst()))
        } else {
            return nil
        }
        return candidates.first {
            $0.count >= 3 && $0[1] == object && $0[2] == operation
        }
    }
}

/// Native GameSir/Nova Pro mapping block returned by object 0x05/op 0x02.
/// The 16-byte wire block is distinct from SAPJOYUNI_KEYMAPPING_HSV in the
/// Windows DLL ABI.
struct SAPJoyKeyMapping {
    let page: UInt8
    let key: UInt8
    let trigger: UInt8
    let sourceKey: UInt8
    let toggle: UInt8
    let turboMode: UInt8
    let turboTimes: UInt8
    let mappingType: UInt8
    let gamepadKeyCount: UInt8
    let targetCodes: [UInt8]
    let wire: [UInt8]

    static func decode(_ bytes: [UInt8], expectedPage: UInt8, expectedKey: UInt8) -> SAPJoyKeyMapping? {
        // The wire block has both a key field at byte 1 and the canonical
        // source-key field at byte 6. Existing Super Nova readers validate
        // byte 6 against the requested key; byte 1 is preserved verbatim.
        guard bytes.count >= 16, bytes[0] == expectedPage, bytes[6] == expectedKey else { return nil }
        return SAPJoyKeyMapping(
            page: bytes[0], key: bytes[1], trigger: bytes[2], sourceKey: bytes[6],
            toggle: bytes[7], turboMode: bytes[8], turboTimes: bytes[9],
            mappingType: bytes[10], gamepadKeyCount: bytes[11],
            targetCodes: Array(bytes[12..<16]), wire: Array(bytes.prefix(16)))
    }

    var summary: String {
        let target = gamepadKeyCount > 0 && !targetCodes.isEmpty
            ? PadKey.label(targetCodes[0]) : "空"
        return "\(PadKey.label(sourceKey)) → \(target) (类型 \(mappingType)，连发 \(turboTimes)，切换 \(toggle))"
    }
}
