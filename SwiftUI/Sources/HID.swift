import Foundation
import IOKit.hid

// MARK: - 设备枚举

struct HIDDescriptor {
    let device: IOHIDDevice
    let vendorID: Int
    let productID: Int
    let product: String
    let manufacturer: String
    let transport: String
    let locationID: Int
    let maxIn: Int
    let maxOut: Int
    let maxFeature: Int
    let usagePage: Int
    let usage: Int

    var idString: String { String(format: "%04X:%04X", vendorID, productID) }

    /// Report IDs actually present in this interface's HID descriptor.
    /// MaxInput/MaxOutput alone can be misleading: SetReport may return success
    /// for an ID that the controller does not declare and silently ignore it.
    var reportLayout: String {
        guard let elements = IOHIDDeviceCopyMatchingElements(
            device, nil, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] else {
            return "报告描述符不可读"
        }
        var input = Set<Int>(), output = Set<Int>(), feature = Set<Int>()
        for element in elements {
            let reportID = Int(IOHIDElementGetReportID(element))
            let type = Int(IOHIDElementGetType(element).rawValue)
            if (1...5).contains(type) { input.insert(reportID) }
            else if type == 129 { output.insert(reportID) }
            else if type == 257 { feature.insert(reportID) }
        }
        func ids(_ values: Set<Int>) -> String {
            values.isEmpty ? "无" : values.sorted().map { $0 == 0 ? "无编号" : String(format: "%02X", $0) }.joined(separator: ",")
        }
        return "Input=[\(ids(input))] Output=[\(ids(output))] Feature=[\(ids(feature))]"
    }

    /// The vendor collection can share a USB interface with keyboard/mouse
    /// collections. macOS then reports a generic primary usage for the interface.
    var hasSAPJoyConfigReports: Bool {
        guard isSAPJoyFamily, maxIn == 64, maxOut == 32,
              let descriptor = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data,
              let collection = descriptor.range(of: Data([0x06, 0xA0, 0xFF, 0x09, 0x01, 0xA1, 0x01]))
        else { return false }
        let vendorReports = descriptor[collection.upperBound...].prefix { $0 != 0xC0 }
        return vendorReports.range(of: Data([0x09, 0x03, 0x85, 0x06])) != nil
            && vendorReports.range(of: Data([0x09, 0x05, 0x85, 0x07])) != nil
    }

    /// The receiver PID is shared with Tarantula Pro. Check the device-info
    /// reply to identify the paired controller before enabling its mappings.
    var isSAPJoyFamily: Bool {
        vendorID == 0x3537 && (productID == 0x100E || productID == 0x103E)
            && transport.lowercased() == "usb"
    }
    /// T4N Pro's Bluetooth game-input persona is presented as a Sony DS4.
    var isDS4Persona: Bool { vendorID == 0x054C && [0x05C4, 0x09CC].contains(productID) }

    var isSwitchProPersona: Bool { vendorID == 0x057E && productID == 0x2009 }

    /// 接收器停在 XInput 模式时的身份：GameSir 接收器把自己伪装成 Xbox 360 手柄。
    /// 这类设备在 USB 层只有一个 `FF/5D` 接口（两个端点），由 macOS 的
    /// Xbox360Gamepad 驱动接管；不存在厂商配置通道，读写配置必须切回配置 PID。
    var isXbox360Persona: Bool { vendorID == 0x045E && productID == 0x028E }

    var summaryLine: String {
        "\(product.isEmpty ? "?" : product)  \(idString)  UP=0x\(String(format: "%04X", usagePage))  \(transport)  报告 输出\(maxOut)/特征\(maxFeature)/输入\(maxIn)"
    }

    /// 配置通道起码要有 64 字节的报文空间。
    var plausible: Bool {
        max(maxOut, maxFeature) >= GSFrameCodec.frameLength
    }
}

private func propInt(_ d: IOHIDDevice, _ key: String) -> Int {
    (IOHIDDeviceGetProperty(d, key as CFString) as? NSNumber)?.intValue ?? 0
}

private func propString(_ d: IOHIDDevice, _ key: String) -> String {
    (IOHIDDeviceGetProperty(d, key as CFString) as? String) ?? ""
}

final class HIDHub {
    static let shared = HIDHub()

    private let manager: IOHIDManager
    private var started = false
    var onArrival: (() -> Void)?
    var onRemoval: (() -> Void)?

    private init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    func start() {
        guard !started else { return }
        started = true
        IOHIDManagerSetDeviceMatching(manager, nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, hubArrivalCallback, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerRegisterDeviceRemovalCallback(manager, hubRemovalCallback, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    func devices() -> [HIDDescriptor] {
        start()
        guard let set = IOHIDManagerCopyDevices(manager),
              let list = (set as NSSet).allObjects as? [IOHIDDevice] else { return [] }
        return list.map { d in
            HIDDescriptor(
                device: d,
                vendorID: propInt(d, kIOHIDVendorIDKey),
                productID: propInt(d, kIOHIDProductIDKey),
                product: propString(d, kIOHIDProductKey),
                manufacturer: propString(d, kIOHIDManufacturerKey),
                transport: propString(d, kIOHIDTransportKey),
                locationID: propInt(d, kIOHIDLocationIDKey),
                maxIn: propInt(d, kIOHIDMaxInputReportSizeKey),
                maxOut: propInt(d, kIOHIDMaxOutputReportSizeKey),
                maxFeature: propInt(d, kIOHIDMaxFeatureReportSizeKey),
                usagePage: propInt(d, kIOHIDPrimaryUsagePageKey),
                usage: propInt(d, kIOHIDPrimaryUsageKey)
            )
        }
    }

    /// 外接总线：USB / 蓝牙（经典 + BLE）。内置设备走 FIFO / SPU / SPMI / Audio 等。
    static func isExternal(_ transport: String) -> Bool {
        let t = transport.lowercased()
        return t == "usb" || t.contains("bluetooth")
    }

    /// nil = 有可能是手柄；否则说明为什么被跳过。
    func rejectReason(_ d: HIDDescriptor) -> String? {
        if d.vendorID == 0x05AC { return "Apple 自家设备" }
        if !HIDHub.isExternal(d.transport) { return "内置总线 \(d.transport.isEmpty ? "未知" : d.transport)" }
        if d.usagePage == 1 && [1, 2, 6].contains(d.usage) { return "键盘/指针接口" }
        let lower = d.product.lowercased()
        if lower.contains("keyboard") || lower.contains("trackpad") || lower.contains("touch bar")
            || lower.contains("airpods") || lower.contains("headset") { return "外设名排除" }
        if !d.plausible { return "报文不足 64 字节" }
        return nil
    }

    func candidates() -> [HIDDescriptor] {
        // SAPJoy has its own report protocol. Never send the generic C3
        // BaseInfo probe to T4N Pro, even if its HID sizes look compatible.
        let list = devices().filter {
            !$0.isSAPJoyFamily && !$0.isDS4Persona && !$0.isSwitchProPersona && !$0.isXbox360Persona && rejectReason($0) == nil
        }
        if !list.isEmpty { return list }
        // 兜底：没有 64 字节接口时，仍把外接设备都拿去试探，避免漏判
        return devices().filter { d in
            !d.isSAPJoyFamily && !d.isDS4Persona && !d.isSwitchProPersona && !d.isXbox360Persona
                && d.vendorID != 0x05AC && HIDHub.isExternal(d.transport)
        }
    }
}

// MARK: - T4N Pro / NovaPro: SAPJoy HID configuration channel

/// Implements SAPJoy info/mapping queries and guarded key-mapping writes.
/// This is deliberately separate from the generic C3 session.
@MainActor
final class SAPJoyInfoProbe {
    fileprivate static let inputBufferSize = 1024
    private let device: IOHIDDevice
    private let outputReportID: UInt8
    private let inputReportID: UInt8
    private let outputLength: Int
    private let rx: UnsafeMutablePointer<UInt8>
    private var continuation: CheckedContinuation<[UInt8]?, Never>?
    private var expectedObject: UInt8 = 0x0A
    private var expectedOperation: UInt8 = 0x01
    private var timeoutTask: Task<Void, Never>?
    private var closed = false
    private var cancellation: CheckedContinuation<Void, Never>?
    private(set) var openStatus: IOReturn = kIOReturnError

    var needsInputMonitoring: Bool {
        // A stale TCC grant can report granted while this executable cannot open HID.
        openStatus == kIOReturnNotPermitted
    }
    private var writeAttempts: [String] = []
    private var observedReports: [String] = []
    private var testInputHandler: ((GamepadSample) -> Void)?

    // The mapped report (2) carries live analog travel on Super Nova.
    // Off (0) stops the stream without changing saved settings.
    func startGamepadInput(_ handler: @escaping (GamepadSample) -> Void) -> Bool {
        guard !closed, openStatus == kIOReturnSuccess,
              propInt(device, kIOHIDVendorIDKey) == 0x3537,
              propInt(device, kIOHIDProductIDKey) == 0x100E,
              propString(device, kIOHIDTransportKey).lowercased() == "usb" else { return false }
        testInputHandler = handler
        if sendRequest([0x04, 0x0A, 0x02, 0x02]) == kIOReturnSuccess {
            return true
        }
        testInputHandler = nil
        return false
    }

    func stopGamepadInput() {
        guard testInputHandler != nil else { return }
        testInputHandler = nil
        _ = sendRequest([0x04, 0x0A, 0x02, 0x00])
    }

    var diagnosticSummary: String {
        let reports = observedReports.isEmpty ? "无输入 report" : observedReports.joined(separator: "; ")
        let openText = String(format: "%08X", UInt32(bitPattern: openStatus))
        return "open=0x\(openText) reports=\(String(format: "%02X→%02X", outputReportID, inputReportID)) write=[\(writeAttempts.joined(separator: ", "))] rx=[\(reports)]"
    }

    init?(device: IOHIDDevice, outputReportID: UInt8, inputReportID: UInt8, outputLength: Int) {
        // The enumerator's device is already scheduled on its manager's run loop.
        guard let connection = IOHIDDeviceCreate(kCFAllocatorDefault, IOHIDDeviceGetService(device))
        else { return nil }
        self.device = connection
        self.outputReportID = outputReportID
        self.inputReportID = inputReportID
        self.outputLength = outputLength
        rx = .allocate(capacity: Self.inputBufferSize)
        openStatus = IOHIDDeviceOpen(connection, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openStatus == kIOReturnSuccess else { return }
        let callbackContext = Unmanaged.passRetained(self)
        IOHIDDeviceSetDispatchQueue(connection, .main)
        IOHIDDeviceRegisterInputReportCallback(
            connection, rx, Self.inputBufferSize, sapJoyInfoReportCallback, callbackContext.toOpaque())
        IOHIDDeviceSetCancelHandler(connection) {
            MainActor.assumeIsolated {
                callbackContext.takeRetainedValue().finishCancellation()
            }
        }
        IOHIDDeviceActivate(connection)
    }

    deinit { rx.deallocate() }

    func readInfo(timeout: TimeInterval = 0.8) async -> SAPJoyDeviceInfo? {
        // Public SAPJoy clients issue GetDeviceInfo twice during session setup.
        // Retry only this read-only request; do not send undocumented init writes.
        for _ in 0..<2 {
            guard let response = await request([0x03, 0x0A, 0x01], object: 0x0A,
                                               operation: 0x01, timeout: timeout) else { continue }
            if let info = SAPJoyDeviceInfo.decode(response, reportID: inputReportID,
                                                 expectedReportID: inputReportID) {
                return info
            }
        }
        return nil
    }

    /// Read one 16-byte remapping block. Request: [05 05 02 page key].
    func readMapping(key: UInt8, page: UInt8 = 0, timeout: TimeInterval = 0.5) async -> SAPJoyKeyMapping? {
        guard let response = await request([0x05, 0x05, 0x02, page, key],
                                           object: 0x05, operation: 0x02,
                                           timeout: timeout), response.count >= 19 else { return nil }
        let block = Array(response.dropFirst(3).prefix(16))
        return SAPJoyKeyMapping.decode(block, expectedPage: page, expectedKey: key)
    }

    /// Write one 16-byte remapping block. Callers must read it back and verify
    /// before asking the device to persist the configuration page.
    func writeMappingBlock(_ block: [UInt8], timeout: TimeInterval = 1.0) async -> Bool {
        guard block.count == 16,
              let response = await request([UInt8(block.count + 3), 0x05, 0x01] + block,
                                           object: 0x05, operation: 0x01,
                                           timeout: timeout), response.count >= 4 else { return false }
        return response[3] == 0
    }

    func readPanel(_ block: SAPJoyPanelBlock) async -> [UInt8]? {
        let wire = block.wire
        guard let frame = await request([UInt8(wire.args.count + 3), wire.object, wire.get] + wire.args,
                                        object: wire.object, operation: wire.get, timeout: 0.65),
              frame.count >= Int(frame[0]) else { return nil }
        let payload = Array(frame[3..<Int(frame[0])])
        return block.accepts(payload) ? payload : nil
    }

    func writePanel(_ block: SAPJoyPanelBlock, bytes: [UInt8]) async -> Bool {
        guard block.accepts(bytes) else { return false }
        let wire = block.wire
        let frame = await request([UInt8(bytes.count + 3), wire.object, wire.set] + bytes,
                                  object: wire.object, operation: wire.set, timeout: 0.9)
        return frame.map { $0.count >= 4 && $0[3] == 0 } ?? false
    }

    func previewVibration(left: UInt8, right: UInt8) async -> Bool {
        let frame = await request([0x07, 0x0A, 0x04, left, right, 0, 0],
                                  object: 0x0A, operation: 0x04, timeout: 0.75)
        return frame.map { $0.count >= 4 && $0[3] == 0 } ?? false
    }

    func saveConfigPage(timeout: TimeInterval = 1.0) async -> Bool {
        guard let response = await request([0x03, 0x08, 0x03], object: 0x08,
                                           operation: 0x03, timeout: timeout),
              response.count >= 4 else { return false }
        return response[3] == 0
    }

    private func request(_ requestBody: [UInt8], object: UInt8, operation: UInt8,
                         timeout: TimeInterval) async -> [UInt8]? {
        guard !closed, openStatus == kIOReturnSuccess, !Task.isCancelled else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<[UInt8]?, Never>) in
            guard continuation == nil else {
                cont.resume(returning: nil)
                return
            }
            expectedObject = object
            expectedOperation = operation
            continuation = cont
            timeoutTask = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                } catch {
                    return
                }
                self?.finish(nil)
            }

            if sendRequest(requestBody) != kIOReturnSuccess {
                finish(nil)
            }
        }
    }

    private func sendRequest(_ requestBody: [UInt8]) -> IOReturn {
        // IOHIDDeviceSetReport takes the report ID as an argument and, for
        // numbered reports, the data buffer must also start with that ID.
        // MaxOutputReportSize is the complete report size; the SAPJoy command
        // body occupies the remaining bytes and is zero-padded to that size.
        guard outputLength >= 4,
              let report = SAPJoyReportCodec.outputReport(reportID: outputReportID,
                                                         command: requestBody,
                                                         reportLength: outputLength) else {
            writeAttempts.append("id=\(String(format: "%02X", outputReportID)) oversized cmd (\(requestBody.count)B > \(max(0, outputLength - 1))B)")
            return kIOReturnBadArgument
        }
        let result = report.withUnsafeBufferPointer { buf -> IOReturn in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(outputReportID),
                                 buf.baseAddress!, buf.count)
        }
        let status = String(format: "%08X", UInt32(bitPattern: result))
        writeAttempts.append("id=\(String(format: "%02X", outputReportID)) len=\(report.count) wire=\(report.prefix(8).map { String(format: "%02X", $0) }.joined(separator: " ")) 0x\(status)")
        return result
    }

    fileprivate func handleInput(reportID: UInt32, bytes: [UInt8]) {
        guard !closed else { return }
        if let testInputHandler,
           let sample = GamepadSample.sapJoy(reportID: reportID, bytes: bytes) {
            testInputHandler(sample)
            return
        }

        // This USB interface can also emit keyboard reports. Process only the
        // SAPJoy report and record its header without any payload.
        guard reportID == UInt32(inputReportID),
              let frame = SAPJoyReportCodec.inputFrame(callbackReportID: reportID,
                                                        bytes: bytes,
                                                        expectedReportID: inputReportID,
                                                        object: expectedObject,
                                                        operation: expectedOperation) else { return }
        let sample = "id=\(String(format: "%02X", reportID)) len=\(bytes.count) " +
            frame.prefix(3).map { String(format: "%02X", $0) }.joined(separator: " ")
        if !observedReports.contains(sample), observedReports.count < 6 {
            observedReports.append(sample)
        }
        let declaredLength = Int(frame[0])
        // Existing SAPJoy captures disagree on whether the length includes
        // the report ID. IOKit passes that ID separately, so retain the full
        // callback payload and let the command decoder validate its fields.
        guard declaredLength >= 4, declaredLength <= frame.count + 1 else { return }
        finish(frame)
    }

    private func finish(_ value: [UInt8]?) {
        let cont = continuation
        let timer = timeoutTask
        continuation = nil
        timeoutTask = nil
        timer?.cancel()
        cont?.resume(returning: value)
    }

    func close() async {
        guard !closed else { return }
        stopGamepadInput()
        closed = true
        finish(nil)
        guard openStatus == kIOReturnSuccess else { return }
        await withCheckedContinuation { continuation in
            cancellation = continuation
            IOHIDDeviceCancel(device)
        }
    }

    private func finishCancellation() {
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        let continuation = cancellation
        cancellation = nil
        continuation?.resume()
    }
}

private let sapJoyInfoReportCallback: IOHIDReportCallback = { ctx, result, _, _, reportID, report, length in
    guard let ctx, result == kIOReturnSuccess, reportID == 0x06,
          length > 0 else { return }
    MainActor.assumeIsolated {
        guard length <= SAPJoyInfoProbe.inputBufferSize else { return }
        let probe = Unmanaged<SAPJoyInfoProbe>.fromOpaque(ctx).takeUnretainedValue()
        probe.handleInput(reportID: reportID, bytes: Array(UnsafeBufferPointer(start: report, count: length)))
    }
}

private let hubArrivalCallback: IOHIDDeviceCallback = { ctx, _, _, _ in
    guard let ctx else { return }
    let hub = Unmanaged<HIDHub>.fromOpaque(ctx).takeUnretainedValue()
    DispatchQueue.main.async { hub.onArrival?() }
}

private let hubRemovalCallback: IOHIDDeviceCallback = { ctx, _, _, _ in
    guard let ctx else { return }
    let hub = Unmanaged<HIDHub>.fromOpaque(ctx).takeUnretainedValue()
    DispatchQueue.main.async { hub.onRemoval?() }
}

// MARK: - 单设备会话

final class HIDSession {
    enum WriteMode: Int { case output = 0, feature = 1 }
    enum ReadMode: Int { case callback = 0, poll = 1 }

    let device: IOHIDDevice
    var descriptor: HIDDescriptor?
    private(set) var writeMode: WriteMode
    private(set) var readMode: ReadMode

    private let rx: UnsafeMutablePointer<UInt8>
    private let rxSize = 1024
    private let lock = NSLock()
    private var waiters: [(token: UInt64, cmd: UInt8, cont: CheckedContinuation<GSFrame?, Never>)] = []
    private var nextToken: UInt64 = 1
    private var closed = false

    var modeLabel: String {
        (writeMode == .output ? "output" : "feature") + "+" + (readMode == .callback ? "callback" : "poll")
    }

    init(device: IOHIDDevice, write: WriteMode, read: ReadMode) {
        self.device = device
        self.writeMode = write
        self.readMode = read
        rx = .allocate(capacity: rxSize)
        rx.initialize(repeating: 0, count: rxSize)

        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if read == .callback {
            IOHIDDeviceRegisterInputReportCallback(
                device, rx, rxSize, sessionReportCallback,
                Unmanaged.passUnretained(self).toOpaque())
        }
    }

    deinit { rx.deallocate() }

    func close() {
        guard !closed else { return }
        closed = true
        IOHIDDeviceRegisterInputReportCallback(device, rx, rxSize, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        lock.lock()
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for w in pending { w.cont.resume(returning: nil) }
    }

    // MARK: 收发

    // T4N2 0x21 has two mode bytes instead of a length field.
    private var novaModes = false

    @MainActor func novaRequest(_ frame: GSFrame) async -> GSFrame? {
        novaModes = frame.cmd == 0x21
        defer { novaModes = false }
        return await exchange(cmd: frame.cmd, frame: NovaRegister.encode(frame), timeout: 0.55)
    }

    func request(cmd: UInt8, action: UInt8, payload: [UInt8] = [], timeout: TimeInterval = 0.6) async -> GSFrame? {
        if closed { return nil }
        let frame = GSFrameCodec.encode(cmd: cmd, action: action, payload: payload)
        return await exchange(cmd: cmd, frame: frame, timeout: timeout)
    }

    private func exchange(cmd: UInt8, frame: [UInt8], timeout: TimeInterval) async -> GSFrame? {
        guard !closed else { return nil }
        if readMode == .poll {
            guard send(frame) else { return nil }
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if let raw = readFeatureReport(), let f = GSFrameCodec.decode(raw), f.cmd == cmd {
                    return f
                }
                try? await Task.sleep(nanoseconds: 12_000_000)
            }
            return nil
        }

        return await withCheckedContinuation { (cont: CheckedContinuation<GSFrame?, Never>) in
            lock.lock()
            let token = nextToken
            nextToken += 1
            waiters.append((token, cmd, cont))
            lock.unlock()

            _ = send(frame)

            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.expire(token)
            }
        }
    }

    private func expire(_ token: UInt64) {
        lock.lock()
        guard let idx = waiters.firstIndex(where: { $0.token == token }) else {
            lock.unlock()
            return
        }
        let w = waiters.remove(at: idx)
        lock.unlock()
        w.cont.resume(returning: nil)
    }

    fileprivate func handleInput(_ bytes: [UInt8]) {
        guard let f = novaModes ? NovaRegister.decodeModes(bytes) : GSFrameCodec.decode(bytes) else { return }
        lock.lock()
        guard let idx = waiters.firstIndex(where: { $0.cmd == f.cmd }) else {
            lock.unlock()
            return
        }
        let w = waiters.remove(at: idx)
        lock.unlock()
        w.cont.resume(returning: f)
    }

    private func send(_ frame: [UInt8]) -> Bool {
        let bytes = frame
        let type: IOHIDReportType = (writeMode == .output) ? kIOHIDReportTypeOutput : kIOHIDReportTypeFeature
        let r = bytes.withUnsafeBufferPointer { buf -> IOReturn in
            IOHIDDeviceSetReport(device, type, 0, buf.baseAddress!, buf.count)
        }
        return r == kIOReturnSuccess
    }

    private func readFeatureReport() -> [UInt8]? {
        var buf = [UInt8](repeating: 0, count: 1024)
        var len = CFIndex(1024)
        let r = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &buf, &len)
        guard r == kIOReturnSuccess, len > 0 else { return nil }
        return Array(buf[0..<min(Int(len), buf.count)])
    }
}

private let sessionReportCallback: IOHIDReportCallback = { ctx, _, _, _, _, report, length in
    guard let ctx else { return }
    let session = Unmanaged<HIDSession>.fromOpaque(ctx).takeUnretainedValue()
    let bytes = Array(UnsafeBufferPointer(start: report, count: Int(length)))
    session.handleInput(bytes)
}

// MARK: - 试探：四种组合逐个尝试

extension HIDSession {
    struct Combo: Equatable {
        var write: WriteMode
        var read: ReadMode
    }

    static let probeOrder: [(WriteMode, ReadMode)] = [
        (.output, .callback), (.output, .poll), (.feature, .callback), (.feature, .poll),
    ]

    /// 依次尝试 写(output/feature) × 读(回调/轮询)，用 BaseInfo 是否回合法帧判断。
    static func attach(_ desc: HIDDescriptor,
                       preferred: Combo?,
                       timeout: TimeInterval = 0.35) async -> (HIDSession, GSFrame)? {
        var order = probeOrder
        if let p = preferred {
            order.removeAll { $0.0 == p.write && $0.1 == p.read }
            order.insert((p.write, p.read), at: 0)
        }
        for (w, r) in order {
            let s = HIDSession(device: desc.device, write: w, read: r)
            s.descriptor = desc
            let f = await s.request(cmd: GSCmd.baseInfo.rawValue, action: GSAction.query.rawValue, timeout: timeout)
            if let f, f.payload.count >= 16 {
                return (s, f)
            }
            s.close()
        }
        return nil
    }
}
