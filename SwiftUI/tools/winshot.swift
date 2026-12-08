import Foundation
import CoreGraphics

// 按 pid 找该进程的主窗口，避免同名/相似名 app 串台
let pid = CommandLine.arguments.count > 1 ? Int32(CommandLine.arguments[1]) ?? 0 : 0
let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var best: (Int, Double, Double, Double, Double)?
for w in list {
    guard let wp = w[kCGWindowOwnerPID as String] as? Int32, wp == pid else { continue }
    guard (w[kCGWindowLayer as String] as? Int) == 0 else { continue }
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let width = b["Width"] as? Double ?? 0
    let height = b["Height"] as? Double ?? 0
    guard width > 400, height > 400 else { continue }
    let num = w[kCGWindowNumber as String] as? Int ?? 0
    if best == nil || width * height > best!.1 * best!.2 {
        best = (num, width, height, b["X"] as? Double ?? 0, b["Y"] as? Double ?? 0)
    }
}
if let b = best { print("\(b.0) \(Int(b.3)) \(Int(b.4)) \(Int(b.1))x\(Int(b.2))") }
