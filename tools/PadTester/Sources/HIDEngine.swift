import Foundation
import IOKit
import IOKit.hid

/// 单条报表流的最近状态。
struct ReportStream {
    var id: Int
    var length: Int = 0
    var latest: [UInt8] = []
    var neutral: [UInt8] = []
    var frames: Int = 0
    var rate: Int = 0
    var lastCount: Int = 0
    var lastEventAt: Date = .distantPast
    /// 上一次记录过的变化指纹，用来避免同一变化重复刷日志。
    var lastSignature: String = ""
}

/// 每个 HID 接口一份状态。回调与界面都在主队列上读写，不加锁。
final class HIDDeviceState {
    let key: String
    let device: IOHIDDevice
    let vid: Int
    let pid: Int
    let product: String
    let transport: String
    let descriptorLength: Int
    var streams: [Int: ReportStream] = [:]
    var totalFrames: Int = 0

    /// SAPJoy 状态帧解出来的实时按键与摇杆；非 100E / 103E 身份下为 nil。
    var padSample: PadSample?
    var lastPressed: Set<UInt8> = []
    /// 待确认的按键状态与已连续出现的帧数，用来滤掉扳机/按键的单帧抖动。
    var candidate: Set<UInt8> = []
    var candidateFrames = 0
    /// 已解码、等界面 tick 取走的「按下 A」这类文案。
    var pending: [String] = []

    init(key: String, device: IOHIDDevice, vid: Int, pid: Int, product: String, transport: String, descriptorLength: Int) {
        self.key = key
        self.device = device
        self.vid = vid
        self.pid = pid
        self.product = product
        self.transport = transport
        self.descriptorLength = descriptorLength
    }

    /// 输入帧把帧率拉满的那条流；短报表优先，避免 63 字节状态帧抢走主报表。
    var primary: ReportStream? {
        let live = streams.values.filter { $0.rate > 0 }
        if let short = live.filter({ $0.length <= 16 }).max(by: { $0.rate < $1.rate }) { return short }
        return live.max { lhs, rhs in
            if lhs.rate != rhs.rate { return lhs.rate < rhs.rate }
            return lhs.id > rhs.id
        }
    }
}

private func padTesterReportCallback(_ context: UnsafeMutableRawPointer?,
                                     _ result: IOReturn,
                                     _ sender: UnsafeMutableRawPointer?,
                                     _ type: IOHIDReportType,
                                     _ reportID: UInt32,
                                     _ report: UnsafeMutablePointer<UInt8>,
                                     _ length: CFIndex) {
    guard result == kIOReturnSuccess, let context, length > 0 else { return }
    let state = Unmanaged<HIDDeviceState>.fromOpaque(context).takeUnretainedValue()
    let bytes = Array(UnsafeBufferPointer(start: report, count: length))
    let id = Int(reportID)
    var stream = state.streams[id] ?? ReportStream(id: id)
    stream.length = bytes.count
    stream.frames += 1
    if stream.neutral.count != bytes.count { stream.neutral = bytes }
    let nonzero = bytes.reduce(0) { $1 == 0 ? $0 : $0 + 1 }
    let neutralNonzero = stream.neutral.reduce(0) { $1 == 0 ? $0 : $0 + 1 }
    if neutralNonzero == 0 || nonzero < neutralNonzero { stream.neutral = bytes }
    stream.latest = bytes
    state.streams[id] = stream
    state.totalFrames += 1

    // 100E / 103E 的状态帧就是按键来源，直接解码，不依赖 GCController。
    if id == 0x06, let sample = PadSample.sapJoy(bytes) {
        state.padSample = sample
        let now = sample.pressed
        // 同一状态要连续出现 2 帧才认，避免扳机模拟量在阈值附近把日志刷满。
        if now != state.lastPressed {
            if now == state.candidate {
                state.candidateFrames += 1
            } else {
                state.candidate = now
                state.candidateFrames = 1
            }
            if state.candidateFrames >= 2 {
                let added = now.subtracting(state.lastPressed)
                let removed = state.lastPressed.subtracting(now)
                state.lastPressed = now
                state.candidateFrames = 0
                for button in added.sorted() { state.pending.append("按下 \(PadSample.label(button))") }
                for button in removed.sorted() { state.pending.append("松开 \(PadSample.label(button))") }
                if state.pending.count > 40 {
                    state.pending.removeFirst(state.pending.count - 40)
                }
            }
        } else {
            state.candidateFrames = 0
        }
    }
}

@MainActor
final class HIDEngine: ObservableObject {
    @Published private(set) var snapshots: [PadSnapshot] = []
    @Published private(set) var events: [PadEvent] = []
    @Published private(set) var modes: [ModeRecord] = []
    @Published var selectedID: String?
    @Published private(set) var lastSwitch: String?
    /// 当前选中接口的实时按键，供手柄图点亮。
    @Published private(set) var sample: PadSample?
    /// 打不开 HID 接口通常就是「输入监控」没授权，界面上要给明确指引。
    @Published private(set) var needsPermission = false

    private var manager: IOHIDManager?
    private var states: [String: HIDDeviceState] = [:]
    private var uiTimer: Timer?
    private var rescanTimer: Timer?
    private var lastModeKey: String = ""
    private var ticks = 0
    /// 仅用于界面自检：PADTESTER_DEMO=1 时用假按键驱动手柄图，验证点亮效果。
    private let demoMode = ProcessInfo.processInfo.environment["PADTESTER_DEMO"] == "1"
    private var buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 2048)

    init() {
        start()
    }

    deinit {
        uiTimer?.invalidate()
        rescanTimer?.invalidate()
        buffer.deallocate()
    }

    private func start() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, nil)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager

        // 10 Hz 刷界面：按键点亮要有手感，2 Hz 太迟钝。
        let ui = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ui, forMode: .common)
        uiTimer = ui

        let rescan = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDevices() }
        }
        RunLoop.main.add(rescan, forMode: .common)
        rescanTimer = rescan

        refreshDevices()
    }

    private func refreshDevices() {
        guard let manager else { return }
        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        var alive = Set<String>()
        for device in devices {
            let vid = number(device, kIOHIDVendorIDKey)
            let pid = number(device, kIOHIDProductIDKey)
            let usagePage = number(device, kIOHIDPrimaryUsagePageKey)
            let usage = number(device, kIOHIDPrimaryUsageKey)
            guard usagePage == 0x0001, [0x04, 0x05, 0x06].contains(usage) else { continue }
            guard vid >= 0, vid != 0xFFFFFFFF else { continue }
            // 键鼠与接收器的复合子接口也会挂到 usage 6 上，排除常见噪声源
            guard ![0x05AC, 0x046D, 0x248A].contains(vid) else { continue }
            guard number(device, kIOHIDMaxInputReportSizeKey) >= 4 else { continue }
            let transport = text(device, kIOHIDTransportKey)
            let key = String(format: "%04X:%04X:%@:%d", vid, pid, transport, number(device, kIOHIDLocationIDKey))
            alive.insert(key)
            if states[key] == nil { attach(device, key: key, vid: vid, pid: pid, transport: transport) }
        }
        for key in states.keys where !alive.contains(key) {
            if let state = states[key] {
                if IdentityCatalog.match(vid: state.vid, pid: state.pid)?.configurable == true {
                    sendSAPJoySubscribe(state.device, enabled: false)
                }
                IOHIDDeviceUnscheduleFromRunLoop(state.device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
                IOHIDDeviceClose(state.device, IOOptionBits(kIOHIDOptionsTypeNone))
            }
            states.removeValue(forKey: key)
        }
        if let selectedID, states[selectedID] == nil { self.selectedID = states.keys.sorted().first }
        if selectedID == nil { selectedID = states.keys.sorted().first }
    }

    /// 主动请求「输入监控」授权；已授权时直接返回。
    func requestAccess() {
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }
        refreshDevices()
    }

    func recheck() {
        needsPermission = false
        refreshDevices()
    }

    private func attach(_ device: IOHIDDevice, key: String, vid: Int, pid: Int, transport: String) {
        let descriptor = (IOHIDDeviceGetProperty(device, "ReportDescriptor" as CFString) as? Data).map { $0.count } ?? 0
        let copy = IOHIDDeviceCreate(kCFAllocatorDefault, IOHIDDeviceGetService(device)) ?? device
        let state = HIDDeviceState(key: key, device: copy, vid: vid, pid: pid,
                                   product: text(device, kIOHIDProductKey), transport: transport,
                                   descriptorLength: descriptor)
        let opened = IOHIDDeviceOpen(copy, IOOptionBits(kIOHIDOptionsTypeNone))
        guard opened == kIOReturnSuccess else {
            if opened == kIOReturnNotPermitted { needsPermission = true }
            return
        }
        IOHIDDeviceSetDispatchQueue(copy, .main)
        IOHIDDeviceRegisterInputReportCallback(copy, buffer, 2048, padTesterReportCallback,
                                              Unmanaged.passUnretained(state).toOpaque())
        IOHIDDeviceActivate(copy)
        states[key] = state
        // 100E / 103E 的按键状态帧不会自己推，要先订阅；不订阅只能收到空帧 `06 00…`。
        if IdentityCatalog.match(vid: vid, pid: pid)?.configurable == true {
            sendSAPJoySubscribe(copy, enabled: true)
        }
    }

    /// 开 / 关 SAPJoy 输入流：[04 0A 02 02] 开，[04 0A 02 00] 关，报表 ID 0x07 补满 32 字节。
    private func sendSAPJoySubscribe(_ device: IOHIDDevice, enabled: Bool) {
        let length = max(32, number(device, kIOHIDMaxOutputReportSizeKey))
        var frame = [UInt8](repeating: 0, count: length)
        frame[0] = 0x07
        frame[1] = 0x04
        frame[2] = 0x0A
        frame[3] = 0x02
        frame[4] = enabled ? 0x02 : 0x00
        _ = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 7, frame, length)
    }

    private func tick() {
        ticks += 1
        let sampleSeconds = 0.1

        for state in states.values {
            let mode = IdentityCatalog.name(vid: state.vid, pid: state.pid, transport: state.transport)
            // 已解码的按键事件立刻转成日志，不再逐帧记录原始字节。
            if !state.pending.isEmpty {
                let batch = state.pending
                state.pending.removeAll()
                for text in batch {
                    push(PadEvent(time: Date(), mode: mode, text: text))
                    if text.hasPrefix("按下 ") {
                        note(button: String(text.dropFirst(3)), mode: mode,
                             identity: String(format: "%04X:%04X", state.vid, state.pid))
                    }
                }
            }

            for id in Array(state.streams.keys) {
                guard var stream = state.streams[id] else { continue }
                let delta = stream.frames - stream.lastCount
                stream.lastCount = stream.frames
                // 用指数平滑避开 0.1s 采样的抖动
                stream.rate = Int((Double(delta) / sampleSeconds * 0.45 + Double(stream.rate) * 0.55).rounded())
                state.streams[id] = stream

                // 没有 SAPJoy 解码的身份（DS4 / Switch / XInput）才退回原始帧变化，
                // 且只在变化指纹变化时记一条，避免 100 Hz 状态帧刷屏。
                if state.padSample == nil, stream.rate > 0 {
                    appendRawEventIfNeeded(state, streamID: id, stream: stream)
                }
            }
        }

        snapshots = states.values.sorted { lhs, rhs in
            if lhs.vid != rhs.vid { return lhs.vid < rhs.vid }
            return lhs.pid < rhs.pid
        }.map { state in
            // 有按键解码时，报表卡改显示驱动手柄图的那帧状态帧，比恒定全零的 0x02 有用。
            let primary = state.primary
            let display = state.padSample != nil ? (state.streams[0x06] ?? primary) : primary
            let bytes = Array((display?.latest ?? []).prefix(14))
            let changed = Self.changedIndices(display).filter { $0 < bytes.count }
            let streams = state.streams.values.sorted { $0.id < $1.id }
                .map { StreamInfo(id: $0.id, rate: $0.rate, length: $0.length) }
            return PadSnapshot(id: state.key, vid: state.vid, pid: state.pid,
                               product: state.product, transport: state.transport,
                               reportID: display?.id ?? 0, reportLength: display?.length ?? 0,
                               descriptorLength: state.descriptorLength,
                               rate: display?.rate ?? 0, frames: state.totalFrames,
                               latest: bytes, changed: changed,
                               identity: IdentityCatalog.match(vid: state.vid, pid: state.pid),
                               modeName: IdentityCatalog.name(vid: state.vid, pid: state.pid, transport: state.transport),
                               streams: streams)
        }
        sample = demoMode ? Self.demoSample(ticks) : states[selectedID ?? ""]?.padSample
        recordModeIfNeeded()
    }

    private static func demoSample(_ tick: Int) -> PadSample {
        let forced = Int(ProcessInfo.processInfo.environment["PADTESTER_DEMO_PHASE"] ?? "")
        let phase = forced ?? (tick / 30) % 5
        var pressed: Set<UInt8> = []
        var left = CGPoint.zero
        switch phase {
        case 0: pressed = [1, 4, 14]
        case 1: pressed = [2, 7, 12, 6]
        case 2: pressed = [0, 3, 15, 9]
        case 3: pressed = [10, 11]
        default: pressed = [45, 250, 251]
        }
        let travel: [(CGFloat, CGFloat)] = [(0, 0), (0.6, 0.3), (-0.4, -0.5), (0, 0), (0.3, -0.6)]
        left = CGPoint(x: travel[phase].0, y: travel[phase].1)
        return PadSample(pressed: pressed, left: left,
                         right: CGPoint(x: 0, y: 0),
                         lt: phase == 1 ? 0.7 : 0, rt: phase == 2 ? 0.35 : 0,
                         source: "SAPJoy 0x06 解码")
    }

    private static func changedIndices(_ stream: ReportStream?) -> Set<Int> {
        guard let stream, !stream.latest.isEmpty else { return [] }
        var changed = Set<Int>()
        for (index, byte) in stream.latest.enumerated() where index < stream.neutral.count {
            if byte != stream.neutral[index] { changed.insert(index) }
        }
        return changed
    }

    /// 原始报表出现新的变化位时记一条，指纹相同或距上次不足 0.6s 就跳过。
    private func appendRawEventIfNeeded(_ state: HIDDeviceState, streamID: Int, stream: ReportStream) {
        let changed = Self.changedIndices(stream)
        guard !changed.isEmpty else { return }
        let signature = changed.sorted().map { index -> String in
            String(format: "%d:%02X", index, index < stream.latest.count ? stream.latest[index] : 0)
        }.joined(separator: ",")
        guard signature != stream.lastSignature else { return }
        let now = Date()
        guard now.timeIntervalSince(stream.lastEventAt) > 0.6 else { return }

        var updated = stream
        updated.lastSignature = signature
        updated.lastEventAt = now
        state.streams[streamID] = updated

        let detail = changed.sorted().prefix(6).map { index -> String in
            let before = index < stream.neutral.count ? stream.neutral[index] : 0
            let after = index < stream.latest.count ? stream.latest[index] : 0
            return String(format: "b%d %02X→%02X", index, before, after)
        }.joined(separator: " ")
        push(PadEvent(time: now,
                      mode: IdentityCatalog.name(vid: state.vid, pid: state.pid, transport: state.transport),
                      text: String(format: "原始帧 0x%02X 变化 · %@", streamID, detail)))
    }

    private func recordModeIfNeeded() {
        let keys = snapshots.map { "\($0.vid):\($0.pid)" }.sorted().joined(separator: ",")
        guard keys != lastModeKey else { return }
        lastModeKey = keys
        guard let primary = snapshots.first(where: { IdentityCatalog.match(vid: $0.vid, pid: $0.pid)?.testable == true }) ?? snapshots.first else {
            lastSwitch = "未检测到手柄接口"
            return
        }
        lastSwitch = primary.modeName
        let identity = String(format: "%04X:%04X", primary.vid, primary.pid)
        if let index = modes.firstIndex(where: { $0.identity == identity }) {
            modes[index].firstSeen = Date()
            if modes[index].note.isEmpty { modes[index].note = primary.transport }
        } else {
            modes.insert(ModeRecord(mode: primary.modeName, identity: identity,
                                    firstSeen: Date(), frames: primary.frames,
                                    buttons: [], note: primary.transport), at: 0)
        }
        push(PadEvent(time: Date(), mode: primary.modeName,
                      text: "检测到模式：\(primary.modeName)（\(identity)）"))
    }

    var selectedSnapshot: PadSnapshot? {
        snapshots.first { $0.id == selectedID } ?? snapshots.first
    }

    func push(_ event: PadEvent) {
        events.append(event)
        if events.count > 200 { events.removeFirst(events.count - 200) }
    }

    /// 按键按下时回写，给当前模式累积「按到过哪些键」。
    func note(button: String, mode: String, identity: String) {
        guard let index = modes.firstIndex(where: { $0.identity == identity }) else { return }
        modes[index].buttons.insert(button)
    }

    func clearEvents() { events.removeAll() }
    func clearModes() { modes.removeAll() }

    func textReport() -> String {
        var lines = ["手柄测试记录 \(ISO8601DateFormatter().string(from: Date()))", ""]
        for record in modes {
            lines.append("模式：\(record.mode) · \(record.identity) · \(record.note)")
            lines.append("  按到：\(record.buttons.sorted().joined(separator: "、"))\(record.buttons.isEmpty ? "（无）" : "")")
        }
        lines.append("")
        for snap in snapshots {
            lines.append(String(format: "%@  %04X:%04X  %@  %dHz  report0x%02X/%dB",
                                snap.modeName, snap.vid, snap.pid, snap.transport, snap.rate,
                                snap.reportID, snap.reportLength))
        }
        lines.append("")
        lines.append("日志：")
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        for event in events.suffix(60) {
            lines.append("[\(formatter.string(from: event.time))] \(event.mode)：\(event.text)")
        }
        return lines.joined(separator: "\n")
    }

    private func number(_ device: IOHIDDevice, _ key: String) -> Int {
        (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue ?? -1
    }

    private func text(_ device: IOHIDDevice, _ key: String) -> String {
        (IOHIDDeviceGetProperty(device, key as CFString) as? String) ?? ""
    }
}
