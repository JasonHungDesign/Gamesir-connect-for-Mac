import Foundation
import CoreBluetooth

let LOG = "/tmp/ble_result.log"
func log(_ s: String) {
    let line = s + "\n"
    if let h = FileHandle(forWritingAtPath: LOG) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile()
    } else {
        try? line.write(toFile: LOG, atomically: false, encoding: .utf8)
    }
    print(s)
}
try? "".write(toFile: LOG, atomically: true, encoding: .utf8)

final class Scan: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var cm: CBCentralManager!
    var found: [UUID: CBPeripheral] = [:]
    let stopAfter: TimeInterval

    init(_ secs: TimeInterval) {
        stopAfter = secs
        super.init()
        log("初始化 CBCentralManager…")
        cm = CBCentralManager(delegate: self, queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in
            guard let s = self else { return }
            log("=== 扫描结束 ===")
            s.cm.stopScan()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(0) }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log("state 回调: \(central.state.rawValue)")
        switch central.state {
        case .poweredOn:
            log("蓝牙已开启，开始扫描…")
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        case .unauthorized:
            log("❌ 未授权蓝牙权限 —— 需要用户授权")
        case .poweredOff:
            log("❌ 蓝牙关闭")
        case .unsupported:
            log("❌ 蓝牙不支持")
        default:
            log("蓝牙状态: \(central.state.rawValue)（等待中）")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "(unnamed)"
        let low = name.lowercased()
        let isTarget = low.contains("gamesir") || low.contains("t4n") || low.contains("dualshock")
            || low.contains("controller") || low.contains("gamepad") || low.contains("pro controller")
            || low.contains("xbox") || low.contains("t3") || low.contains("nova")
        let suuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let mfgHex = mfg?.prefix(12).map { String(format: "%02x", $0) }.joined() ?? "-"
        log("发现: \(name) RSSI=\(RSSI) advSvc=\(suuids) mfg=\(mfgHex) \(isTarget ? "<==目标" : "")")
        if isTarget, found[peripheral.identifier] == nil {
            found[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral, options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("已连接: \(peripheral.name ?? "?")，发现服务…")
        peripheral.discoverServices(nil)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let e = error { log("  发现服务失败: \(e)"); return }
        guard let services = peripheral.services else { return }
        log("  服务数: \(services.count)")
        for s in services {
            log("    SERVICE \(s.uuid.uuidString)")
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let e = error { log("  发现特征失败: \(e)"); return }
        guard let chars = service.characteristics else { return }
        for c in chars {
            var p: [String] = []
            if c.properties.contains(.read) { p.append("R") }
            if c.properties.contains(.write) { p.append("W") }
            if c.properties.contains(.writeWithoutResponse) { p.append("WnR") }
            if c.properties.contains(.notify) { p.append("N") }
            if c.properties.contains(.indicate) { p.append("I") }
            log("      CHAR \(c.uuid.uuidString) [\(p.joined(separator: ","))]")
            if c.properties.contains(.read) { peripheral.readValue(for: c) }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if error != nil { return }
        if let v = characteristic.value {
            log("        VALUE \(characteristic.uuid.uuidString) = \(v.prefix(32).map { String(format: "%02x", $0) }.joined())")
        }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("连接失败: \(peripheral.name ?? "?") \(error?.localizedDescription ?? "")")
    }
}

let secs = Double(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "10") ?? 10
// 必须强引用：CBCentralManager.delegate 是 weak，顶层 `_ =` 会让实例被 ARC 立即释放，
// 导致 state 回调永久丢失（表现为"初始化后零输出"）。
let scanner = Scan(secs)
withExtendedLifetime(scanner) { RunLoop.main.run() }
