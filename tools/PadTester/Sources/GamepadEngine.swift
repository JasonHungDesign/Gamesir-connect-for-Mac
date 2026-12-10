import Foundation
import GameController

struct GCPadInfo: Identifiable {
    let id: String
    let vendor: String
    let profile: String
    let category: String
}

@MainActor
final class GamepadEngine: ObservableObject {
    @Published private(set) var pads: [GCPadInfo] = []
    @Published private(set) var pressed: Set<String> = []
    @Published private(set) var axes: [String: Double] = [:]

    private weak var hid: HIDEngine?
    private var observers: [NSObjectProtocol] = []
    private var previous: Set<String> = []

    func attach(_ hid: HIDEngine) {
        guard self.hid == nil else { return }
        self.hid = hid
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let controller = note.object as? GCController else { return }
                self.bind(controller)
                self.refresh()
            }
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        })
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        for controller in GCController.controllers() { bind(controller) }
        refresh()
    }

    private func bind(_ controller: GCController) {
        controller.playerIndex = .index1
        if let pad = controller.extendedGamepad {
            pad.valueChangedHandler = { [weak self] pad, _ in
                MainActor.assumeIsolated {
                    self?.apply(pad)
                }
            }
        } else if let micro = controller.microGamepad {
            micro.valueChangedHandler = { [weak self] _, _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                }
            }
        }
        refresh()
    }

    private func apply(_ pad: GCExtendedGamepad) {
        var set = Set<String>()
        func add(_ name: String, _ pressed: Bool) { if pressed { set.insert(name) } }
        add("A", pad.buttonA.isPressed)
        add("B", pad.buttonB.isPressed)
        add("X", pad.buttonX.isPressed)
        add("Y", pad.buttonY.isPressed)
        add("LB", pad.leftShoulder.isPressed)
        add("RB", pad.rightShoulder.isPressed)
        add("十字上", pad.dpad.up.isPressed)
        add("十字下", pad.dpad.down.isPressed)
        add("十字左", pad.dpad.left.isPressed)
        add("十字右", pad.dpad.right.isPressed)
        if let button = pad.leftThumbstickButton { add("L3", button.isPressed) }
        if let button = pad.rightThumbstickButton { add("R3", button.isPressed) }
        add("菜单", pad.buttonMenu.isPressed)
        if #available(macOS 11.0, *) { add("选项", pad.buttonOptions?.isPressed ?? false) }
        if #available(macOS 11.0, *) { add("Home", pad.buttonHome?.isPressed ?? false) }

        axes = [
            "LX": Double(pad.leftThumbstick.xAxis.value),
            "LY": Double(pad.leftThumbstick.yAxis.value),
            "RX": Double(pad.rightThumbstick.xAxis.value),
            "RY": Double(pad.rightThumbstick.yAxis.value),
            "LT": Double(pad.leftTrigger.value),
            "RT": Double(pad.rightTrigger.value)
        ]

        let mode = hid?.selectedSnapshot?.modeName ?? "当前模式"
        for name in set.subtracting(previous).sorted() {
            hid?.push(PadEvent(time: Date(), mode: mode, text: "按键 \(name) 按下"))
            if let snap = hid?.selectedSnapshot {
                hid?.note(button: name, mode: mode,
                          identity: String(format: "%04X:%04X", snap.vid, snap.pid))
            }
        }
        previous = set
        pressed = set
    }

    func refresh() {
        let controllers = GCController.controllers()
        pads = controllers.enumerated().map { index, controller in
            let profile: String
            if controller.extendedGamepad != nil { profile = "扩展手柄（摇杆＋扳机）" }
            else if controller.microGamepad != nil { profile = "Micro 手柄" }
            else { profile = "基础手柄" }
            return GCPadInfo(id: "\(index)-\(controller.vendorName ?? "?")",
                             vendor: controller.vendorName ?? "未命名",
                             profile: profile,
                             category: controller.productCategory)
        }
        if controllers.isEmpty {
            pressed = []
            axes = [:]
            previous = []
        }
    }
}
