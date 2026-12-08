import SwiftUI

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
                .onAppear { model.start() }
        }
        .defaultSize(width: 1330, height: 840)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
