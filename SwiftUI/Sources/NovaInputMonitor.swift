import Foundation
import IOKit.hid

/// Nova 2 Lite's wired FF7A stream, as used by GameSir Connect 1.14.5.
@MainActor
final class NovaInputMonitor {
    private var manager: IOHIDManager?
    private var reportDevice: IOHIDDevice?
    private var onSample: ((GamepadSample) -> Void)?
    private var streamError: String?
    private var count = 0
    private var latest: [UInt8] = []
    private var changes = Set<Int>()
    private var previous: [UInt8] = []

    func start(onSample: @escaping (GamepadSample) -> Void) -> String? {
        stop()
        let matches = HIDHub.shared.devices().filter {
            $0.vendorID == 0x3537 && $0.productID == 0x100F && $0.transport == "USB"
                && $0.usagePage == 0xFF7A && $0.usage == 1 && $0.maxIn == 64 && $0.maxOut == 64
        }
        guard matches.count == 1, let device = matches.first else {
            return matches.isEmpty ? nil : "请只连接一台启明星 2"
        }
        let filter: [String: Any] = [kIOHIDVendorIDKey: device.vendorID, kIOHIDProductIDKey: device.productID,
            kIOHIDPrimaryUsagePageKey: device.usagePage, kIOHIDPrimaryUsageKey: device.usage,
            kIOHIDTransportKey: device.transport, kIOHIDLocationIDKey: device.locationID]
        let source = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(source, filter as CFDictionary)
        IOHIDManagerRegisterInputReportCallback(source, { context, result, _, _, id, report, length in
            guard let context, result == kIOReturnSuccess, id == 0, (1...64).contains(length) else { return }
            MainActor.assumeIsolated {
                let monitor = Unmanaged<NovaInputMonitor>.fromOpaque(context).takeUnretainedValue()
                monitor.receive(Array(UnsafeBufferPointer(start: report, count: length)))
            }
        }, Unmanaged.passUnretained(self).toOpaque())
        manager = source
        IOHIDManagerScheduleWithRunLoop(source, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let result = IOHIDManagerOpen(source, 0)
        guard result == kIOReturnSuccess else {
            stop()
            return String(format: "启明星 2 · 接口打开失败 0x%08X", result)
        }
        self.onSample = onSample
        if let devices = IOHIDManagerCopyDevices(source),
           let matched = (devices as NSSet).allObjects as? [IOHIDDevice], matched.count == 1,
           let endpoint = matched.first {
            let result = Self.setReporting(on: endpoint, mode: 2)
            if result == kIOReturnSuccess {
                reportDevice = endpoint
            } else {
                streamError = String(format: "启明星 2 · 开启实时上报失败 0x%08X", result)
            }
        } else {
            streamError = "启明星 2 · 未找到唯一的 FF7A 上报接口"
        }
        return summary
    }

    func receive(_ bytes: [UInt8]) {
        if previous.count == bytes.count {
            for i in bytes.indices where previous[i] != bytes[i] { changes.insert(i) }
        }
        previous = bytes
        latest = bytes
        count += 1
        if let sample = Nova2InputReport.decode(bytes) { onSample?(sample) }
    }

    var summary: String? {
        guard manager != nil else { return nil }
        if let streamError { return streamError }
        guard count > 0 else { return "启明星 2 · FF7A 等待报告 · 请按键或推动摇杆" }
        let offsets = changes.sorted().prefix(8).map(String.init).joined(separator: " ")
        return "启明星 2 · FF7A 已收 \(count) 帧 · 变化字节 " + (offsets.isEmpty ? "暂无" : offsets)
    }

    var hex: String { latest.map { String(format: "%02X", $0) }.joined(separator: " ") }

    private static func setReporting(on device: IOHIDDevice, mode: UInt8) -> IOReturn {
        GSFrameCodec.encode(cmd: 0xF3, action: 1, payload: [mode]).withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, $0.baseAddress!, $0.count)
        }
    }

    func stop() {
        onSample = nil
        if let reportDevice { _ = Self.setReporting(on: reportDevice, mode: 0) }
        reportDevice = nil
        streamError = nil
        if let manager {
            IOHIDManagerRegisterInputReportCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, 0)
        }
        manager = nil
        count = 0
        previous = []
        latest = []
        changes.removeAll()
    }
}


enum Nova2InputReport {
    static func decode(_ bytes: [UInt8]) -> GamepadSample? {
        // The Windows decoder uses the mapped portion at fixed offsets
        // even when newer firmware appends an original-input snapshot.
        guard bytes.count >= 19, bytes[0] == 0xF4, bytes[1] == 0,
              bytes[2] >= 19, Int(bytes[2]) <= bytes.count else { return nil }

        func axis(at index: Int) -> CGFloat {
            let word = UInt16(bytes[index]) | (UInt16(bytes[index + 1]) << 8)
            let signed = Int16(bitPattern: word)
            return CGFloat(signed) / (signed < 0 ? 32768 : 32767)
        }

        let fields: [(Int, UInt8, UInt8)] = [
            (4, 0, 1), (4, 1, 0), (4, 3, 3), (4, 4, 2), (4, 6, 4), (4, 7, 7),
            (5, 2, 10), (5, 3, 11), (5, 4, GamepadSample.home), (5, 5, 6), (5, 6, 9), (5, 7, 45),
            (6, 0, 14), (6, 1, 15), (6, 2, 12), (6, 3, 13), (6, 7, 36),
            (7, 0, 37), (7, 6, GamepadSample.mode)
        ]
        var pressed = Set(fields.compactMap { index, bit, button in
            bytes[index] & (1 << bit) != 0 ? button : nil
        })
        if bytes[16] != 0 { pressed.insert(5) }
        if bytes[17] != 0 { pressed.insert(8) }
        return GamepadSample(pressed: pressed,
            left: CGPoint(x: axis(at: 8), y: -axis(at: 10)),
            right: CGPoint(x: axis(at: 12), y: -axis(at: 14)),
            lt: Double(bytes[16]) / 255, rt: Double(bytes[17]) / 255)
    }
}
