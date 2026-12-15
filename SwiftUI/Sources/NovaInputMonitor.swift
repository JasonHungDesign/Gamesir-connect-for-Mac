import Foundation
import IOKit.hid

/// Passive capture only. The FF7A descriptor does not define button or axis offsets.
@MainActor
final class NovaInputMonitor {
    private var manager: IOHIDManager?
    private var count = 0
    private var latest: [UInt8] = []
    private var changes = Set<Int>()
    private var previous: [UInt8] = []

    func start() -> String? {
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
        return summary
    }

    func receive(_ bytes: [UInt8]) {
        if previous.count == bytes.count {
            for i in bytes.indices where previous[i] != bytes[i] { changes.insert(i) }
        }
        previous = bytes
        latest = bytes
        count += 1
    }

    var summary: String? {
        guard manager != nil else { return nil }
        guard count > 0 else { return "启明星 2 · FF7A 等待报告 · 请按键或推动摇杆" }
        let offsets = changes.sorted().prefix(8).map(String.init).joined(separator: " ")
        return "启明星 2 · FF7A 已收 \(count) 帧 · 变化字节 " + (offsets.isEmpty ? "暂无" : offsets)
    }

    var hex: String { latest.map { String(format: "%02X", $0) }.joined(separator: " ") }

    func stop() {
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
