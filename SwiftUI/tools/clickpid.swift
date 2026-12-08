import Foundation
import CoreGraphics
let a = CommandLine.arguments
guard a.count >= 4, let pid = Int32(a[1]), let x = Double(a[2]), let y = Double(a[3]) else { exit(2) }
let p = CGPoint(x: x, y: y)
let src = CGEventSource(stateID: .hidSystemState)
func post(_ t: CGEventType) {
    let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
    e.postToPid(pid)
}
post(.mouseMoved)
usleep(120_000)
post(.leftMouseDown)
usleep(90_000)
post(.leftMouseUp)
print("posted to pid \(pid) at \(x),\(y)")
