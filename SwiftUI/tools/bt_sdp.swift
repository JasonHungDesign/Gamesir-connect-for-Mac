import Foundation
import IOBluetooth

// 查询指定蓝牙地址的 SDP 服务记录（经典蓝牙 BR/EDR）。
// 用法: bt_sdp A0-5A-5F-BD-02-E2

let LOG = "/tmp/bt_sdp.log"
func log(_ s: String) {
    let line = s + "\n"
    if let h = FileHandle(forWritingAtPath: LOG) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
    else { try? line.write(toFile: LOG, atomically: false, encoding: .utf8) }
    print(s)
}
try? "".write(toFile: LOG, atomically: true, encoding: .utf8)

guard CommandLine.arguments.count > 1 else { log("用法: bt_sdp <地址>"); exit(1) }
let raw = CommandLine.arguments[1].replacingOccurrences(of: ":", with: "-").uppercased()
log("查询设备: \(raw)")

guard let dev = IOBluetoothDevice(addressString: raw) else { log("地址无效"); exit(1) }
log("名称: \(dev.nameOrAddress)")
log("已连接: \(dev.isConnected)")
log("已配对: \(dev.isPaired)")
log("ClassOfDevice: 0x\(String(format: "%06x", dev.classOfDevice))")

func dumpServices(_ tag: String) {
    guard let services = dev.services else { log("\(tag): services=nil"); return }
    log("\(tag): 服务数 \(services.count)")
    for (i, s) in services.enumerated() {
        guard let rec = s as? IOBluetoothSDPServiceRecord else {
            log("  [\(i)] (非 SDP record)"); continue
        }
        log("  服务[\(i)] \(rec.getServiceName() ?? "?")")
        if let attrs = rec.attributes {
            let ids = attrs.keys.compactMap { $0 as? NSNumber }
                .map { String(format: "0x%04x", $0.uint16Value) }.sorted().joined(separator: ",")
            log("    属性ID: \(ids)")
            if let d1 = attrs[0x0001] {
                log("    ServiceClass(0x0001): \(d1)")
            }
        }
    }
}
dumpServices("初始")

// 触发 SDP 查询
log("触发 performSDPQuery…")
let ret = dev.performSDPQuery(nil)
log("performSDPQuery 返回 0x\(String(format: "%x", ret))")

class SDPWatcher: NSObject {
    var done = false
}
let watcher = SDPWatcher()
let nc = NotificationCenter.default
var obs: NSObjectProtocol?
obs = nc.addObserver(forName: NSNotification.Name("IOBluetoothDeviceSDPQueryCompleteNotification"),
                     object: nil, queue: .main) { _ in
    log("收到 SDP 完成通知")
    dumpServices("查询后")
    watcher.done = true
}

DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
    if !watcher.done {
        log("10s 未完成，直接再读一次 services")
        dumpServices("超时补读")
    }
    if let o = obs { nc.removeObserver(o) }
    exit(0)
}
RunLoop.main.run()
