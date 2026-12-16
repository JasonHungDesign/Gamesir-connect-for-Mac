import Foundation
import GameController
import IOKit
import IOKit.hid

struct Interface: Codable {
    let name, vidPID, transport, usage: String
    let input, output, feature: Int
    let wired: WiredDevice?
    let reports: USBReports
    let metadataOnly: Bool
    var opened = false
    var requested = false
    var requestResult: String?
}

enum CapturePolicy {
    static func vendorUSB(_ transport:String, page:Int, newlyAttached:Bool) -> Bool {
        newlyAttached && transport.uppercased() == "USB" && (0xff00...0xffff).contains(page)
    }
    static func sensitive(page:Int, usage:Int) -> Bool {
        page == 7 || (page == 1 && [1,2,6,7].contains(usage))
    }
}

final class Reader {
    let device: IOHIDDevice
    var info: Interface
    let buffer: UnsafeMutablePointer<UInt8>
    var latest: [String:[UInt8]] = [:]
    var count = 0
    init?(_ d: IOHIDDevice, newlyAttached:Bool) {
        func number(_ key:String) -> Int { (IOHIDDeviceGetProperty(d,key as CFString) as? NSNumber)?.intValue ?? 0 }
        let vid = number(kIOHIDVendorIDKey), pid = number(kIOHIDProductIDKey)
        let page = number(kIOHIDPrimaryUsagePageKey), usage = number(kIOHIDPrimaryUsageKey)
        let transport = IOHIDDeviceGetProperty(d,kIOHIDTransportKey as CFString) as? String ?? "?"
        let match = WiredDevice.match(String(format:"%04X:%04X",vid,pid),transport:transport)
        let standard = page == 1 && [4,5,8].contains(usage)
        let vendor = CapturePolicy.vendorUSB(transport,page:page,newlyAttached:newlyAttached)
        guard standard || vendor || match != nil || (vid == 0x3537 && page >= 0xff00) else { return nil }
        let reports = USBReports(d)
        let sap = match?.model == "T4NPro" && reports.sapJoy
        let capture = sap || (!reports.hasSensitiveInput && (standard || vendor || (vid == 0x3537 && page >= 0xff00)))
        guard capture || match != nil else { return nil }
        buffer = .allocate(capacity:4096)
        device = d
        info = Interface(name: IOHIDDeviceGetProperty(d,kIOHIDProductKey as CFString) as? String ?? "Controller",
            vidPID:String(format:"%04X:%04X",vid,pid),
            transport:IOHIDDeviceGetProperty(d,kIOHIDTransportKey as CFString) as? String ?? "?",
            usage:String(format:"%04X:%04X",page,usage),input:number(kIOHIDMaxInputReportSizeKey),
            output:number(kIOHIDMaxOutputReportSizeKey),feature:number(kIOHIDMaxFeatureReportSizeKey),
            wired:match,reports:reports,metadataOnly:!capture)
    }
    func open() {
        guard !info.metadataOnly, info.input <= 4096, IOHIDDeviceOpen(device,0) == kIOReturnSuccess else { return }
        info.opened = true
        IOHIDDeviceScheduleWithRunLoop(device,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterInputReportCallback(device,buffer,4096,{ ctx,result,_,_,id,p,n in
            guard let ctx, result == kIOReturnSuccess, (1...4096).contains(n) else { return }
            let reader = Unmanaged<Reader>.fromOpaque(ctx).takeUnretainedValue()
            // Composite devices can also carry keyboard reports. Keep only the
            // controller state report on the Super Nova configuration collection.
            if reader.info.wired?.model == "T4NPro" && reader.info.reports.sapJoy {
                let offset = p[0] == 6 ? 1 : 0
                guard id == 6, n >= offset+26, p[offset] == 26,
                      p[offset+1] == 10, p[offset+2] == 3 else { return }
            }
            let key = "report-\(id)-len-\(n)"
            guard reader.latest[key] != nil || reader.latest.count < 16 else { return }
            reader.latest[key] = Array(UnsafeBufferPointer(start:p,count:n))
            reader.count += 1
        },Unmanaged.passUnretained(self).toOpaque())
    }
    func close() {
        guard info.opened else { return }
        if info.requested { subscribe(false) }
        IOHIDDeviceRegisterInputReportCallback(device,buffer,4096,nil,nil)
        IOHIDDeviceUnscheduleFromRunLoop(device,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device,0)
        info.opened = false
    }
    deinit { close(); buffer.deallocate() }
}

@MainActor
final class Input {
    private var manager: IOHIDManager?
    var readers: [Reader] = []
    var controller: GCController?
    var ambiguous = false
    var permission: Bool { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }
    var connected: Bool { !readers.isEmpty || controller != nil }
    var counts: [Int] { readers.map(\.count) }
    var names: [String] = []
    private var baseline: Set<UInt64>?
    var learningUSB = false
    private func registryID(_ device: IOHIDDevice) -> UInt64? {
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id) == KERN_SUCCESS ? id : nil
    }
    func scan(markBaseline: Bool = false, detectNew: Bool = false) {
        readers.forEach { $0.close() }
        if let manager { IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault,0)
        IOHIDManagerSetDeviceMatching(manager,nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        self.manager = manager
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        if markBaseline { baseline = Set(devices.compactMap(registryID)) }
        learningUSB = detectNew && baseline != nil
        if !markBaseline && !learningUSB { baseline = nil }
        readers = devices.compactMap { d -> Reader? in
            if markBaseline { return nil }
            if learningUSB {
                guard let id = registryID(d), baseline?.contains(id) == false,
                      IOHIDDeviceGetProperty(d,kIOHIDTransportKey as CFString) as? String == "USB" else { return nil }
            }
            return Reader(d,newlyAttached:learningUSB)
        }.sorted { $0.info.usage < $1.info.usage }
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        controller = !markBaseline && !learningUSB && pads.count == 1 ? pads.first : nil
        ambiguous = (!learningUSB && pads.count > 1) || Set(readers.map { $0.info.vidPID }).count > 1 || Set(readers.map {
            IOHIDDeviceGetProperty($0.device,kIOHIDLocationIDKey as CFString) as? NSNumber ?? 0
        }).count > 1
        if !ambiguous { readers.forEach { $0.open() } }
        names = controller?.extendedGamepad?.buttons.keys.sorted() ?? []
    }
    func snapshot() -> [String:[UInt8]] {
        var result: [String:[UInt8]] = [:]
        for (i,r) in readers.enumerated() {
            for (key,b) in r.latest { result["HID-\(i)-"+key] = b }
        }
        if let c = controller, GCController.controllers().contains(where: { $0 === c }), let p = c.extendedGamepad {
            let values = names.map { p.buttons[$0]?.value ?? 0 }
            let axes = [p.leftThumbstick.xAxis,p.leftThumbstick.yAxis,p.rightThumbstick.xAxis,p.rightThumbstick.yAxis,
                        p.dpad.xAxis,p.dpad.yAxis].map { ($0.value+1)/2 }
            result["GameController"] = (values+axes).map { UInt8(clamping:Int(($0*255).rounded())) }
        }
        return result
    }
    var layout: [String] { controller == nil ? [] : names + ["LX","LY","RX","RY","DPadX","DPadY"] }
}
