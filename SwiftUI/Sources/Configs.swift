import Foundation
import CoreGraphics

// MARK: - 配置类载荷
//
// 每个字段偏移都对齐 GameSir Connect 1.14.5 的 encode/decode 实现
// （dist/electron/main.js 里 encodeLight / encodeVibrationConfig / encodeStick /
//   encodeMotion / encodeTrigger / encodeReportRate / encodeChargeSleep）。
// 约定：读到什么就原样带走什么，改一项只覆盖该字段 —— read-modify-write，
// 避免用默认值覆写掉没在界面里露出来的字段。

private func u8(_ p: [UInt8], _ i: Int) -> UInt8 { i < p.count ? p[i] : 0 }
private func u16(_ p: [UInt8], _ i: Int) -> Int {
    i + 1 < p.count ? Int(p[i]) | (Int(p[i + 1]) << 8) : 0
}
private func put8(_ b: inout [UInt8], _ i: Int, _ v: Int) {
    guard i < b.count else { return }
    b[i] = UInt8(max(0, min(255, v)))
}
private func put16(_ b: inout [UInt8], _ i: Int, _ v: Int) {
    guard i + 1 < b.count else { return }
    let x = max(0, min(65535, v))
    b[i] = UInt8(x & 0xFF)
    b[i + 1] = UInt8((x >> 8) & 0xFF)
}

// MARK: 灯光（cmd 39，9 字节）

struct LightConfig: Equatable {
    var type: UInt8 = 2
    var index: UInt8 = 255      // 0 左 / 1 右 / 255 双侧
    var mode: UInt8 = 0         // 0 关 1 单色 2 呼吸 3 彩虹 4 多彩 5 跟电量
    var hue: Int = 0            // 0…359
    var saturation: Int = 100   // 0…100
    var value: Int = 100        // 0…100
    var brightness: Int = 100   // 0…100（协议里压缩成 0…4）
    var speed: Int = 128        // 0…255

    static var modeNames: [String] {
        ["Off", "Solid Color", "Breathing", "Rainbow", "LightPreset_Flow", "DockLedMode_Battery"]
            .map { L10n.shared.t($0) }
    }

    func payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 9)
        b[0] = type
        b[1] = index
        b[2] = mode
        put16(&b, 3, hue)
        put8(&b, 5, saturation)
        put8(&b, 6, value)
        put8(&b, 7, Int((Double(brightness) / 25).rounded()))
        put8(&b, 8, speed)
        return b
    }

    static func decode(_ p: [UInt8]) -> LightConfig? {
        guard p.count >= 9 else { return nil }
        return LightConfig(type: p[0], index: p[1], mode: p[2],
                           hue: u16(p, 3), saturation: Int(p[5]), value: Int(p[6]),
                           brightness: min(100, Int(p[7]) * 25), speed: Int(p[8]))
    }
}

// MARK: 震动（cmd 40，Write 6 字节 / Test action 3 6 字节）

struct VibrationConfig: Equatable {
    var leftGrip: Int = 2        // 0…4
    var rightGrip: Int = 2
    var leftTrigger: Int = 2
    var rightTrigger: Int = 2
    var leftTriggerMode: Int = 0 // 0…2
    var rightTriggerMode: Int = 0

    var maxLevel: Int { 4 }

    func payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 6)
        put8(&b, 0, leftGrip)
        put8(&b, 1, rightGrip)
        put8(&b, 2, leftTrigger)
        put8(&b, 3, rightTrigger)
        put8(&b, 4, leftTriggerMode)
        put8(&b, 5, rightTriggerMode)
        return b
    }

    static func decode(_ p: [UInt8]) -> VibrationConfig? {
        guard p.count >= 6 else { return nil }
        return VibrationConfig(leftGrip: Int(p[0]), rightGrip: Int(p[1]),
                               leftTrigger: Int(p[2]), rightTrigger: Int(p[3]),
                               leftTriggerMode: Int(p[4]), rightTriggerMode: Int(p[5]))
    }

    /// action 3：试震，响完即止
    static func testPayload(leftGrip: Int, rightGrip: Int, ms: Int) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 6)
        put8(&b, 0, leftGrip * 64)
        put8(&b, 1, rightGrip * 64)
        put8(&b, 2, 0)
        put8(&b, 3, 0)
        put16(&b, 4, ms)
        return b
    }
}

// MARK: 摇杆（cmd 45，55 字节）

struct StickConfig: Equatable {
    /// 0 = 左摇杆，1 = 右摇杆
    var type: Int = 0
    var resolution: Int = 0
    var mapType: Int = 1
    var overlayRegion: Int = 1
    var sensitivity: Int = 128
    var yDivX: Int = 128
    var deadzone: Int = 0
    var sideDeadzone: Int = 0
    var antiDeadzone: Int = 0
    var antiSideDeadzone: Int = 0
    var curveType: Int = 0
    var curveRate: Int = 0
    /// 5 个点，各 (x, y) 均为 0…65535
    var curvePoints: [CGPointValue] = StickConfig.defaultCurve
    var xRev: Int = 1
    var yRev: Int = 1
    var outerring: Int = 0
    /// 方向键映射（4 项 × 2 字节），只读保存，不改
    var dpadOuter: [UInt8] = [UInt8](repeating: 0, count: 8)
    var dpadInner: [UInt8] = [UInt8](repeating: 0, count: 8)

    static var curveTypes: [String] {
        ["Linear", "S-Curve", "Concave", "Convex"]
            .map { L10n.shared.t($0) }
    }

    static let defaultCurve: [CGPointValue] = [
        CGPointValue(x: 0, y: 0), CGPointValue(x: 16384, y: 16384),
        CGPointValue(x: 32768, y: 32768), CGPointValue(x: 49152, y: 49152),
        CGPointValue(x: 65535, y: 65535),
    ]

    func payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 55)
        put8(&b, 0, type)
        put8(&b, 1, resolution)
        put8(&b, 2, mapType)
        put8(&b, 3, overlayRegion)
        for (i, v) in dpadOuter.enumerated() where 4 + i < 12 { b[4 + i] = v }
        for (i, v) in dpadInner.enumerated() where 12 + i < 20 { b[12 + i] = v }
        put8(&b, 20, sensitivity)
        put8(&b, 21, yDivX)
        put16(&b, 22, deadzone)
        put16(&b, 24, sideDeadzone)
        put16(&b, 26, antiDeadzone)
        put16(&b, 28, antiSideDeadzone)
        put8(&b, 30, curveType)
        put8(&b, 31, curveRate)
        for i in 0..<5 {
            let pt = i < curvePoints.count ? curvePoints[i] : CGPointValue(x: 0, y: 0)
            put16(&b, 32 + i * 4, pt.x)
            put16(&b, 34 + i * 4, pt.y)
        }
        put8(&b, 52, xRev)
        put8(&b, 53, yRev)
        put8(&b, 54, outerring)
        return b
    }

    static func decode(_ p: [UInt8]) -> StickConfig? {
        guard p.count >= 55 else { return nil }
        var s = StickConfig()
        s.type = Int(p[0])
        s.resolution = Int(p[1])
        s.mapType = Int(p[2])
        s.overlayRegion = Int(p[3])
        s.dpadOuter = Array(p[4..<12])
        s.dpadInner = Array(p[12..<20])
        s.sensitivity = Int(p[20])
        s.yDivX = Int(p[21])
        s.deadzone = u16(p, 22)
        s.sideDeadzone = u16(p, 24)
        s.antiDeadzone = u16(p, 26)
        s.antiSideDeadzone = u16(p, 28)
        s.curveType = Int(p[30])
        s.curveRate = Int(p[31])
        s.curvePoints = (0..<5).map {
            CGPointValue(x: u16(p, 32 + $0 * 4), y: u16(p, 34 + $0 * 4))
        }
        s.xRev = Int(p[52])
        s.yRev = Int(p[53])
        s.outerring = Int(p[54])
        return s
    }

    /// 归一化曲线点（画图用）
    var normalized: [CGPoint] {
        curvePoints.map { CGPoint(x: CGFloat($0.x) / 65535, y: CGFloat($0.y) / 65535) }
    }
}

struct CGPointValue: Equatable {
    var x: Int
    var y: Int
}

// MARK: 体感（cmd 44，52 字节）

struct MotionConfig: Equatable {
    var imuType: Int = 0        // 0 Aim / 1 Tilt
    var openWay: Int = 0        // 激活方式
    var bindKey: [UInt8] = [255, 255, 255]
    var axis: Int = 0
    var rocker: Int = 0
    var joySens: Int = 128
    var mouseSens: Int = 128
    var overlayRegion: Int = 1
    var yDivX: Int = 128
    var deadzone: Int = 0
    var sideDeadzone: Int = 0
    var antiDeadzone: Int = 0
    var antiSideDeadzone: Int = 0
    var curveType: Int = 0
    var curveRate: Int = 0
    var curvePoints: [CGPointValue] = StickConfig.defaultCurve
    var rollRev: Int = 1
    var yawRev: Int = 1
    var verticalRev: Int = 1
    var dpadInner: [UInt8] = [UInt8](repeating: 0, count: 8)

    static var modes: [String] { ["Aim", "Tilt"].map { L10n.shared.t($0) } }
    static var openWays: [String] { ["Toggle", "Hold", "ActivateAllways"].map { L10n.shared.t($0) } }

    func payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 52)
        put8(&b, 0, imuType)
        put8(&b, 1, openWay)
        for i in 0..<3 { b[2 + i] = i < bindKey.count ? bindKey[i] : 255 }
        put8(&b, 5, axis)
        put8(&b, 6, rocker)
        for (i, v) in dpadInner.enumerated() where 7 + i < 15 { b[7 + i] = v }
        put8(&b, 15, joySens)
        put8(&b, 16, mouseSens)
        put8(&b, 17, overlayRegion)
        put8(&b, 18, yDivX)
        put16(&b, 19, deadzone)
        put16(&b, 21, sideDeadzone)
        put16(&b, 23, antiDeadzone)
        put16(&b, 25, antiSideDeadzone)
        put8(&b, 27, curveType)
        put8(&b, 28, curveRate)
        for i in 0..<5 {
            let pt = i < curvePoints.count ? curvePoints[i] : CGPointValue(x: 0, y: 0)
            put16(&b, 29 + i * 4, pt.x)
            put16(&b, 31 + i * 4, pt.y)
        }
        put8(&b, 49, rollRev)
        put8(&b, 50, yawRev)
        put8(&b, 51, verticalRev)
        return b
    }

    static func decode(_ p: [UInt8]) -> MotionConfig? {
        guard p.count >= 52 else { return nil }
        var m = MotionConfig()
        m.imuType = Int(p[0])
        m.openWay = Int(p[1])
        m.bindKey = [p[2], p[3], p[4]]
        m.axis = Int(p[5])
        m.rocker = Int(p[6])
        m.dpadInner = Array(p[7..<15])
        m.joySens = Int(p[15])
        m.mouseSens = Int(p[16])
        m.overlayRegion = Int(p[17])
        m.yDivX = Int(p[18])
        m.deadzone = u16(p, 19)
        m.sideDeadzone = u16(p, 21)
        m.antiDeadzone = u16(p, 23)
        m.antiSideDeadzone = u16(p, 25)
        m.curveType = Int(p[27])
        m.curveRate = Int(p[28])
        m.curvePoints = (0..<5).map {
            CGPointValue(x: u16(p, 29 + $0 * 4), y: u16(p, 31 + $0 * 4))
        }
        m.rollRev = Int(p[49])
        m.yawRev = Int(p[50])
        m.verticalRev = Int(p[51])
        return m
    }

    var normalized: [CGPoint] {
        curvePoints.map { CGPoint(x: CGFloat($0.x) / 65535, y: CGFloat($0.y) / 65535) }
    }
}

// MARK: 扳机（cmd 48，16 字节）

struct TriggerConfig: Equatable {
    /// 0 = LT，1 = RT
    var triggerID: Int = 0
    /// 5 个点，各 (x, y) 均为 0…255
    var curvePoints: [CGPointValue] = TriggerConfig.defaultCurve
    var curveType: Int = 0
    var curveRate: Int = 0
    var quickMode: Int = 0      // 0 关 / 1 Adaptive / 2 Fixed
    var pressPoint: Int = 0
    var releasePoint: Int = 0

    static let defaultCurve: [CGPointValue] = [
        CGPointValue(x: 0, y: 0), CGPointValue(x: 64, y: 64),
        CGPointValue(x: 128, y: 128), CGPointValue(x: 191, y: 191),
        CGPointValue(x: 255, y: 255),
    ]
    static var quickNames: [String] {
        ["Off", "Adaptive", "Fixed"].map { L10n.shared.t($0) }
    }

    func payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 16)
        put8(&b, 0, triggerID)
        for i in 0..<5 {
            let pt = i < curvePoints.count ? curvePoints[i] : CGPointValue(x: 0, y: 0)
            put8(&b, 1 + i * 2, pt.x)
            put8(&b, 2 + i * 2, pt.y)
        }
        put8(&b, 11, curveType)
        put8(&b, 12, curveRate)
        put8(&b, 13, quickMode)
        put8(&b, 14, pressPoint)
        put8(&b, 15, releasePoint)
        return b
    }

    static func decode(_ p: [UInt8]) -> TriggerConfig? {
        guard p.count >= 16 else { return nil }
        var t = TriggerConfig()
        t.triggerID = Int(p[0])
        t.curvePoints = (0..<5).map { CGPointValue(x: Int(p[1 + $0 * 2]), y: Int(p[2 + $0 * 2])) }
        t.curveType = Int(p[11])
        t.curveRate = Int(p[12])
        t.quickMode = Int(p[13])
        t.pressPoint = Int(p[14])
        t.releasePoint = Int(p[15])
        return t
    }

    /// 查询只要 1 字节 trigger_id
    static func query(_ id: Int) -> [UInt8] { [UInt8(id)] }

    var normalized: [CGPoint] {
        curvePoints.map { CGPoint(x: CGFloat($0.x) / 255, y: CGFloat($0.y) / 255) }
    }
}
