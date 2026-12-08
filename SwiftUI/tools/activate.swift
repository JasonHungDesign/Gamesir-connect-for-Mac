import AppKit
let pid = Int32(CommandLine.arguments[1])!
if let app = NSRunningApplication(processIdentifier: pid) {
    app.activate(options: [.activateAllWindows])
    usleep(600_000)
    print("activated \(app.localizedName ?? "?") active=\(app.isActive)")
}
