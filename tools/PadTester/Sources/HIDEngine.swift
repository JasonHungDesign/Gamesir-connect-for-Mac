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

    init(key: String, device: IOHIDDevice, vid: Int, pid: Int, product: String, transport: String, descriptorLength: Int) {
        self.key = key
        self.device = device
        self.vid = vid
        self.pid = pid
        self.product = product
        self.transport = transport
        self.descriptorLength = descriptorLength
    }

    /// 帧率最高的一条流作为主报表；帧率相同时取较短的那个（100E 的 0x02 游戏口 vs 0x06 状态推送）。
    var primary: ReportStream? {
        let live = streams.values.filter { $0.rate > 0 }
        // 短报表优先：100E 的游戏口是 7 字节 0x02，长的是 63 字节状态推送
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
    if nonzero < neutralNonzero || stream.latest.isEmpty { stream.neutral = bytes }
    stream.latest = bytes
    state.streams[id] = stream
    state.totalFrames += 1
}

@MainActor
final class HIDEngine: ObservableObject {
    @Published private(set) var snapshots: [PadSnapshot] = []
    @Published private(set) var events: [PadEvent] = []
    @Published private(set) var modes: [ModeRecord] = []
    @Published var selectedID: String?
    @Published private(set) var lastSwitch: String?
    /// 打不开 HID 接口通常就是「输入监控」没授权，界面上要给明确指引。
    @Published private(set) var needsPermission = false

    private var manager: IOHIDManager?
    private var states: [String: HIDDeviceState] = [:]
    private var timer: Timer?
    private var rateTimer: Timer?
    private var lastModeKey: String = ""
    private var buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 2048)

    init() {
        start()
    }

    deinit {
        timer?.invalidate()
        rateTimer?.invalidate()
        buffer.deallocate()
    }

    private func start() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, nil)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager

        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDevices() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let rateTimer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(rateTimer, forMode: .common)
        self.rateTimer = rateTimer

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
    }

    private func tick() {
        for state in states.values {
            for id in state.streams.keys {
                guard var stream = state.streams[id] else { continue }
                let delta = stream.frames - stream.lastCount
                stream.rate = max(0, delta * 2)
                stream.lastCount = stream.frames
                state.streams[id] = stream
                appendRawEventIfNeeded(state, streamID: id)
            }
        }
        snapshots = states.values.sorted { lhs, rhs in
            if lhs.vid != rhs.vid { return lhs.vid < rhs.vid }
            return lhs.pid < rhs.pid
        }.map { state in
            let primary = state.primary
            let changed = Self.changedIndices(primary)
            let streams = state.streams.values.sorted { $0.id < $1.id }
                .map { StreamInfo(id: $0.id, rate: $0.rate, length: $0.length) }
            return PadSnapshot(id: state.key, vid: state.vid, pid: state.pid,
                               product: state.product, transport: state.transport,
                               reportID: primary?.id ?? 0, reportLength: primary?.length ?? 0,
                               descriptorLength: state.descriptorLength,
                               rate: primary?.rate ?? 0, frames: state.totalFrames,
                               latest: primary?.latest ?? [], changed: changed,
                               identity: IdentityCatalog.match(vid: state.vid, pid: state.pid),
                               modeName: IdentityCatalog.name(vid: state.vid, pid: state.pid, transport: state.transport),
                               streams: streams)
        }
        recordModeIfNeeded()
    }

    private static func changedIndices(_ stream: ReportStream?) -> Set<Int> {
        guard let stream, !stream.latest.isEmpty else { return [] }
        var changed = Set<Int>()
        for (index, byte) in stream.latest.enumerated() where index < stream.neutral.count {
            if byte != stream.neutral[index] { changed.insert(index) }
        }
        return changed
    }

    /// 原始报表出现新变化位时记一条，让没有 GameController 名字的接口也能看出「按键到了」。
    private func appendRawEventIfNeeded(_ state: HIDDeviceState, streamID: Int) {
        guard let stream = state.streams[streamID] else { return }
        let changed = Self.changedIndices(stream)
        guard !changed.isEmpty else { return }
        let now = Date()
        guard now.timeIntervalSince(stream.lastEventAt) > 0.12 else { return }
        var updated = stream
        updated.lastEventAt = now
        state.streams[streamID] = updated
        let detail = changed.sorted().prefix(6).map { index -> String in
            let before = index < stream.neutral.count ? stream.neutral[index] : 0
            let after = index < stream.latest.count ? stream.latest[index] : 0
            return String(format: "b%d %02X→%02X", index, before, after)
        }.joined(separator: " ")
        push(PadEvent(time: now,
                      mode: IdentityCatalog.name(vid: state.vid, pid: state.pid, transport: state.transport),
                      text: String(format: "报表 0x%02X 变化 · %@", streamID, detail)))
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

    /// GameController 收到按键时回写，给当前模式累积「按到过哪些键」。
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
