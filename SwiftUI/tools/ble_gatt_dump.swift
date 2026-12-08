import Foundation
import CoreBluetooth

// 手柄进入配对模式后：扫描 → 连接 → dump 所有 GATT service/characteristic → 读值 → 订阅通知。
// 结果写入 /tmp/ble_gatt.log
// 注意：Swift delegate 方法的参数标签必须与协议精确一致，否则回调不触发。

let LOG = "/tmp/ble_gatt.log"
func log(_ s: String) {
    let line = s + "\n"
    if let h = FileHandle(forWritingAtPath: LOG) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile()
    } else {
        try? line.write(toFile: LOG, atomically: false, encoding: .utf8)
    }
}
try? "".write(toFile: LOG, atomically: true, encoding: .utf8)

final class GATTDump: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var cm: CBCentralManager!
    var connected: CBPeripheral?
    var seen: Set<UUID> = []
    let stopAfter: TimeInterval

    init(_ secs: TimeInterval) {
        stopAfter = secs
        super.init()
        log("初始化，扫描 \(Int(secs))s…")
        cm = CBCentralManager(delegate: self, queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in
            guard let s = self else { return }
            log("=== 结束 ===")
            s.cm.stopScan()
            if let p = s.connected { s.cm.cancelPeripheralConnection(p) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log("state=\(central.state.rawValue)")
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            log("开始扫描")
        } else {
            log("蓝牙不可用 state=\(central.state.rawValue)")
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "(unnamed)"
        let low = name.lowercased()
        let mfg = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data)?.map { String(format: "%02x", $0) }.joined() ?? ""
        let suuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let isTarget = low.contains("gamesir") || low.contains("t4n") || low.contains("nova")
            || low.contains("controller") || low.contains("gamepad") || low.contains("g7")
            || mfg.hasPrefix("3721") || mfg.contains("3721")
        log("发现 \(name) RSSI=\(RSSI) mfg=\(mfg.prefix(24)) svc=\(suuids) \(isTarget ? "<==目标" : "")")
        if isTarget, !seen.contains(peripheral.identifier) {
            seen.insert(peripheral.identifier)
            connected = peripheral
            peripheral.delegate = self
            central.connect(peripheral, options: nil)
            log("  发起连接…")
            central.stopScan()
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("已连接 \(peripheral.name ?? "?")，发现服务…")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        log("连接失败 \(peripheral.name ?? "?"): \(error?.localizedDescription ?? "")")
        seen.remove(peripheral.identifier)
        connected = nil
        central.scanForPeripherals(withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let e = error { log("发现服务失败 \(e)"); return }
        guard let ss = peripheral.services else { return }
        log("服务数 \(ss.count)")
        for s in ss {
            log("SERVICE \(s.uuid.uuidString)")
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let e = error { log("发现特征失败 \(e)"); return }
        guard let cs = service.characteristics else { return }
        for ch in cs {
            var props: [String] = []
            if ch.properties.contains(.read) { props.append("R") }
            if ch.properties.contains(.write) { props.append("W") }
            if ch.properties.contains(.writeWithoutResponse) { props.append("WnR") }
            if ch.properties.contains(.notify) { props.append("N") }
            if ch.properties.contains(.indicate) { props.append("I") }
            log("  CHAR \(ch.uuid.uuidString) [\(props.joined(separator: ","))]")
            if ch.properties.contains(.read) { peripheral.readValue(for: ch) }
            if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: ch)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error { log("  读值失败 \(characteristic.uuid.uuidString): \(e)"); return }
        if let v = characteristic.value {
            log("  VALUE \(characteristic.uuid.uuidString) len=\(v.count) = \(v.prefix(64).map { String(format:"%02x",$0) }.joined())")
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error { log("  写失败 \(e)") }
    }
}

let secs = Double(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "240") ?? 240
let dump = GATTDump(secs)
withExtendedLifetime(dump) { RunLoop.main.run() }
