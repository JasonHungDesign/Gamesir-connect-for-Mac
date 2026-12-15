import SwiftUI
import IOKit.hid

@main
struct GameSirPadApp: App {
    @StateObject private var model = AppModel()

    init() {
        let args = CommandLine.arguments
        if args.contains("--selftest") || args.contains("--diag") || args.contains("--probe") {
            SelfTest.runAndExit()
        }
        // 深色窗口边框（和驱动一致）
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
    }

    var body: some Scene {
        WindowGroup("GameSir Connect") {
            ContentView()
                .environmentObject(model)
                .environmentObject(L10n.shared)
                .frame(minWidth: 1120, minHeight: 720)
                .onAppear {
                    if CommandLine.arguments.contains("--request-input-monitoring") {
                        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
                    }
                    model.start()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notice in
                    guard let window = notice.object as? NSWindow,
                          window.title == "GameSir Connect", window.sheetParent == nil else { return }
                    DispatchQueue.main.async {
                        let hasAnotherWindow = NSApp.windows.contains {
                            $0 !== window && $0.title == window.title && ($0.isVisible || $0.isMiniaturized)
                        }
                        if !hasAnotherWindow { NSApp.terminate(nil) }
                    }
                }
        }
        .defaultSize(width: 1330, height: 840)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
