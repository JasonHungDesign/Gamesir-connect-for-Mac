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
    /// DS4 / Switch 这些身份走系统游戏输入，按键直接带名字。
    @Published private(set) var sample: PadSample?

    private weak var hid: HIDEngine?
    private var observers: [NSObjectProtocol] = []
    private var previous: Set<UInt8> = []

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
        var set = Set<UInt8>()
        func add(_ id: UInt8, _ pressed: Bool) { if pressed { set.insert(id) } }
        add(1, pad.buttonA.isPressed)
        add(0, pad.buttonB.isPressed)
        add(3, pad.buttonX.isPressed)
        add(2, pad.buttonY.isPressed)
        add(4, pad.leftShoulder.isPressed)
        add(7, pad.rightShoulder.isPressed)
        add(14, pad.dpad.up.isPressed)
        add(15, pad.dpad.down.isPressed)
        add(12, pad.dpad.left.isPressed)
        add(13, pad.dpad.right.isPressed)
        if let button = pad.leftThumbstickButton { add(6, button.isPressed) }
        if let button = pad.rightThumbstickButton { add(9, button.isPressed) }
        add(11, pad.buttonMenu.isPressed)
        if #available(macOS 11.0, *) { add(10, pad.buttonOptions?.isPressed ?? false) }
        if #available(macOS 11.0, *) { add(PadSample.home, pad.buttonHome?.isPressed ?? false) }
        if let share = pad.buttons[GCInputButtonShare] { add(45, share.isPressed) }

        sample = PadSample(pressed: set,
                           left: CGPoint(x: CGFloat(pad.leftThumbstick.xAxis.value),
                                         y: CGFloat(pad.leftThumbstick.yAxis.value)),
                           right: CGPoint(x: CGFloat(pad.rightThumbstick.xAxis.value),
                                          y: CGFloat(pad.rightThumbstick.yAxis.value)),
                           lt: Double(pad.leftTrigger.value),
                           rt: Double(pad.rightTrigger.value),
                           source: "GCController")

        let mode = hid?.selectedSnapshot?.modeName ?? "当前模式"
        let identity = hid?.selectedSnapshot.map { String(format: "%04X:%04X", $0.vid, $0.pid) } ?? ""
        for id in set.subtracting(previous).sorted() {
            hid?.push(PadEvent(time: Date(), mode: mode, text: "按下 \(PadSample.label(id))"))
            hid?.note(button: PadSample.label(id), mode: mode, identity: identity)
        }
        previous = set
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
            sample = nil
            previous = []
        }
    }
}
