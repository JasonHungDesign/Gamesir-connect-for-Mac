import SwiftUI

@main
struct PadTesterApp: App {
    @StateObject private var hid = HIDEngine()
    @StateObject private var pads = GamepadEngine()

    init() {
        if CommandLine.arguments.contains("--selftest") { SelfTest.runAndExit() }
    }

    var body: some Scene {
        WindowGroup("手柄测试") {
            ContentView()
                .environmentObject(hid)
                .environmentObject(pads)
                .frame(minWidth: 1020, minHeight: 700)
        }
        .windowStyle(.hiddenTitleBar)
    }
}
