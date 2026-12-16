import Foundation
import IOKit.hid

struct WiredDevice: Codable {
    let model, name, mode: String
    let vendorID, productID: Int
    let usagePage: Int?
    var id: String { String(format:"%04X:%04X",vendorID,productID) }
    var label: String {
        ["T4N":"启明星 1","T4N2":"启明星 2","T4NPro":"超新星"][model] ?? name
    }
    static let all: [WiredDevice] = {
        struct Catalog: Decodable { let identities: [WiredDevice] }
        guard let url = Bundle.main.url(forResource:"controller-identities",withExtension:"json"),
              let data = try? Data(contentsOf:url),
              let rows = try? JSONDecoder().decode(Catalog.self,from:data) else { return [] }
        return rows.identities.filter { $0.mode == "Wired" }
    }()
    static func match(_ id:String, transport:String) -> WiredDevice? {
        guard transport.uppercased() == "USB" else { return nil }
        let rows = all.filter { $0.id == id }
        return Set(rows.map(\.model)).count == 1 ? rows.first : nil
    }
}

struct USBReports: Codable {
    var inputIDs = [Int](), outputIDs = [Int](), featureIDs = [Int]()
    var hasSensitiveInput = false
    var descriptorHex = ""
    init() {}
    init(_ d: IOHIDDevice) {
        if let raw = IOHIDDeviceGetProperty(d,kIOHIDReportDescriptorKey as CFString) as? Data {
            descriptorHex = raw.map { String(format:"%02X",$0) }.joined()
        }
        let elements = IOHIDDeviceCopyMatchingElements(d,nil,0) as? [IOHIDElement] ?? []
        for element in elements {
            if CapturePolicy.sensitive(page:Int(IOHIDElementGetUsagePage(element)),usage:Int(IOHIDElementGetUsage(element))) {
                hasSensitiveInput = true
            }
            let id = Int(IOHIDElementGetReportID(element))
            switch IOHIDElementGetType(element).rawValue {
            case 1...5: if !inputIDs.contains(id) { inputIDs.append(id) }
            case 129: if !outputIDs.contains(id) { outputIDs.append(id) }
            case 257: if !featureIDs.contains(id) { featureIDs.append(id) }
            default: break
            }
        }
    }
    var sapJoy: Bool {
        guard let collection = descriptorHex.range(of:"06A0FF0901A101") else { return false }
        let vendor = descriptorHex[collection.upperBound...]
        return vendor.contains("09038506") && vendor.contains("09058507")
    }
}

extension Interface {
    var configuration: String? {
        switch wired?.model {
        case "T4NPro" where input == 64 && output == 32 && reports.sapJoy:
            return "超新星 · USB 配置"
        case "T4N","T4N2":
            guard usage == "FF7A:0001", input == 64, output == 64 else { return nil }
            return wired?.model == "T4N" ? "实验性单键映射" : "实验性改键与参数设置"
        default: return nil
        }
    }
}

@MainActor
extension Input {
    var identified: WiredDevice? {
        let matches = readers.compactMap { $0.info.wired }
        guard !ambiguous, Set(matches.map(\.id)).count == 1 else { return nil }
        return matches.first
    }
    var config: String? {
        guard !learningUSB, identified != nil else { return nil }
        let links = readers.compactMap { $0.info.configuration }
        return links.count == 1 ? links.first : nil
    }
}

extension Interface {
    func subscription(_ enabled:Bool) -> (Int,[UInt8])? {
        guard configuration != nil else { return nil }
        let mode: UInt8 = enabled ? 2 : 0
        switch wired?.model {
        case "T4NPro": return (7,[7,4,10,2,mode]+Array(repeating:0,count:27))
        case "T4N2": return (0,[0xF3,1,5,mode,0xF9 &+ mode]+Array(repeating:0,count:59))
        default: return nil
        }
    }
}

extension Reader {
    @discardableResult func subscribe(_ enabled:Bool) -> Bool {
        guard info.opened, let (id,bytes) = info.subscription(enabled) else { return false }
        let result = bytes.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device,kIOHIDReportTypeOutput,id,$0.baseAddress!,$0.count)
        }
        info.requestResult = String(format:"0x%08X",UInt32(bitPattern:result))
        guard result == kIOReturnSuccess else { return false }
        info.requested = enabled
        return true
    }
}

@MainActor
extension Input {
    var stream: Reader? {
        guard config != nil else { return nil }
        return readers.first { $0.info.opened && $0.info.subscription(true) != nil }
    }
}
