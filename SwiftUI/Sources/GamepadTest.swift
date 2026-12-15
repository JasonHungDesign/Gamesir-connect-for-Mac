import AppKit
import Combine
import GameController
import SwiftUI

struct GamepadSample: Equatable {
    var pressed: Set<UInt8>
    var left: CGPoint
    var right: CGPoint
    var lt: Double
    var rt: Double

    static let home: UInt8 = 250
    static let mode: UInt8 = 251
    static let standardButtons: [UInt8] = [1, 0, 3, 2, 4, 7, 5, 8, 6, 9, 14, 12, 13, 15]
    static let sapJoyButtons = standardButtons + [10, 11, 45, home, mode, 36, 37]

    static func label(for id: UInt8) -> String {
        switch id {
        case home: return "Home"
        case mode: return "M"
        default: return PadArt.backKeyLabel(id, t4nPro: true)
        }
    }

    static func sapJoy(reportID: UInt32, bytes: [UInt8]) -> GamepadSample? {
        guard let frame = SAPJoyReportCodec.inputFrame(callbackReportID: reportID, bytes: bytes,
                                                      expectedReportID: 0x06, object: 0x0A,
                                                      operation: 0x03),
              frame.count >= 26, frame[0] == 0x1A else { return nil }
        let data = Array(frame.dropFirst(3).prefix(10))
        func axis(_ index: Int) -> CGFloat {
            let centered = Double(data[index]) - 128
            return CGFloat(centered / (centered < 0 ? 128 : 127))
        }
        // The live state bitfield here is specific to the older SAPJoy family.
        let buttons: [(Int, Int, UInt8)] = [
            (6, 0, 0), (6, 1, 1), (6, 2, 2), (6, 3, 3),
            (6, 4, 4), (6, 5, 5), (6, 6, 6), (6, 7, 7),
            (7, 0, 8), (7, 1, 9), (7, 2, 10), (7, 3, 11),
            (7, 4, 12), (7, 5, 13), (7, 6, 14), (7, 7, 15),
            (8, 0, home), (8, 1, 45), (8, 2, mode), (9, 0, 36), (9, 1, 37),
        ]
        return GamepadSample(pressed: Set(buttons.compactMap { byte, bit, id in
            data[byte] & (1 << bit) != 0 ? id : nil
        }), left: CGPoint(x: axis(0), y: -axis(1)),
           right: CGPoint(x: axis(2), y: -axis(3)),
           lt: Double(data[4]) / 255, rt: Double(data[5]) / 255)
    }

    static func systemButtons(_ pad: GCExtendedGamepad) -> [UInt8: GCControllerButtonInput] {
        var buttons: [UInt8: GCControllerButtonInput] = [
            0: pad.buttonB, 1: pad.buttonA, 2: pad.buttonY, 3: pad.buttonX,
            4: pad.leftShoulder, 5: pad.leftTrigger, 7: pad.rightShoulder, 8: pad.rightTrigger,
            12: pad.dpad.left, 13: pad.dpad.right, 14: pad.dpad.up, 15: pad.dpad.down,
        ]
        buttons[6] = pad.leftThumbstickButton
        buttons[9] = pad.rightThumbstickButton
        buttons[10] = pad.buttonOptions
        buttons[11] = pad.buttonMenu
        buttons[45] = pad.buttons[GCInputButtonShare]
        buttons[home] = pad.buttonHome
        return buttons
    }

    static func system(_ pad: GCExtendedGamepad, buttons: [UInt8: GCControllerButtonInput]) -> GamepadSample {
        GamepadSample(pressed: Set(buttons.compactMap { $0.value.isPressed ? $0.key : nil }),
                      left: CGPoint(x: CGFloat(pad.leftThumbstick.xAxis.value),
                                    y: CGFloat(pad.leftThumbstick.yAxis.value)),
                      right: CGPoint(x: CGFloat(pad.rightThumbstick.xAxis.value),
                                     y: CGFloat(pad.rightThumbstick.yAxis.value)),
                      lt: Double(pad.leftTrigger.value), rt: Double(pad.rightTrigger.value))
    }
}

@MainActor
private final class GamepadTestMonitor: ObservableObject {
    enum Status: Equatable { case searching, permission, unavailable, waiting, live }

    struct Press: Identifiable {
        let id: Int
        let controls: [UInt8]
    }

    @Published private(set) var status: Status = .searching
    @Published private(set) var deviceName: String?
    @Published private(set) var isSAPJoy = false
    @Published private(set) var controls = GamepadSample.standardButtons
    @Published private(set) var sample: GamepadSample?
    @Published private(set) var presses: [Press] = []

    private var latest: GamepadSample?
    private var pending: [Press] = []
    private var pressNumber = 0
    private var controller: GCController?
    private let nova = NovaInputMonitor()
    private var paddles: [UInt8: GCControllerButtonInput] = [:]
    @Published private(set) var missingPaddles = Set<UInt8>()
    @Published private(set) var rawStatus: String?
    @Published private(set) var rawHex = ""
    private var nextRefresh = Date.distantPast

    private var simulationStart: TimeInterval?
    func connect(using model: AppModel) {
        detach(from: model)
        if NovaSimulation.enabled {
            simulationStart = ProcessInfo.processInfo.systemUptime
            controls = NovaModel.second.sources
            deviceName = "启明星 2（模拟）"
            present()
            return
        }
        if model.detectedSAPJoy {
            isSAPJoy = true
            deviceName = model.info?.model ?? "GameSir T4N Pro"
            controls = GamepadSample.sapJoyButtons
            if model.needsInputMonitoring {
                status = .permission
            } else if !model.connected {
                status = model.phase == .scanning ? .waiting : .unavailable
            } else {
                let started = model.startGamepadInput { [weak self] input in
                    // The SAPJoy callback is scheduled on the macOS main run loop.
                    MainActor.assumeIsolated { self?.receive(input) }
                }
                status = started ? .waiting : .unavailable
            }
            return
        }
        rawStatus = nova.start()
        let isNova2 = model.candidateIdentity?.model == "T4N2" || rawStatus != nil
        if isNova2 {
            missingPaddles = [36, 37]
            controls += [36, 37]
        }
        let candidates = GCController.controllers().filter { $0.extendedGamepad != nil }
        guard let next = candidates.first(where: { $0.vendorName?.localizedCaseInsensitiveContains("GameSir") == true })
                ?? GCController.current.flatMap({ active in candidates.contains(where: { $0 === active }) ? active : nil })
                ?? candidates.first, let pad = next.extendedGamepad else { return }
        controller = next
        next.handlerQueue = .main
        deviceName = next.vendorName ?? next.productCategory
        var inputs = GamepadSample.systemButtons(pad)
        if isNova2 {
            // Only accept explicit paddle names. Mapped face buttons cannot identify the physical source.
            let physical = next.physicalInputProfile.buttons
            for (id, names) in [(UInt8(36), ["L4", "FL1", GCInputLeftPaddle]),
                                (UInt8(37), ["R4", "FR1", GCInputRightPaddle])] {
                guard let button = names.compactMap({ physical[$0] ?? pad.buttons[$0] }).first,
                      !inputs.values.contains(where: { $0 === button }) else { continue }
                inputs[id] = button
                paddles[id] = button
                missingPaddles.remove(id)
            }
        }
        let buttons = inputs
        controls = GamepadSample.sapJoyButtons.filter { buttons[$0] != nil || missingPaddles.contains($0) }
        for paddle in paddles.values {
            paddle.pressedChangedHandler = { [weak self, weak pad] _, _, _ in
                MainActor.assumeIsolated {
                    guard let pad else { return }
                    self?.receive(GamepadSample.system(pad, buttons: buttons))
                }
            }
        }
        pad.valueChangedHandler = { [weak self] profile, _ in
            MainActor.assumeIsolated {
                self?.receive(GamepadSample.system(profile, buttons: buttons))
            }
        }
        latest = GamepadSample.system(pad, buttons: buttons)
        present()
    }

    func detach(from model: AppModel) {
        simulationStart = nil
        if isSAPJoy { model.stopGamepadInput() }
        for paddle in paddles.values { paddle.pressedChangedHandler = nil }
        paddles.removeAll()
        missingPaddles.removeAll()
        nova.stop()
        rawStatus = nil
        rawHex = ""
        controller?.extendedGamepad?.valueChangedHandler = nil
        controller = nil
        latest = nil
        sample = nil
        deviceName = nil
        isSAPJoy = false
        status = .searching
        controls = GamepadSample.standardButtons
        clear()
    }

    private func receive(_ input: GamepadSample) {
        let down = input.pressed.subtracting(latest?.pressed ?? [])
        latest = input
        if !down.isEmpty {
            pressNumber += 1
            let event = Press(id: pressNumber, controls: controls.filter { down.contains($0) })
            pending.insert(event, at: 0)
            if pending.count > 10 { pending.removeLast() }
        }
    }

    // Keep button edges at device rate and present the resulting state at display rate.
    func present() {
        if let simulationStart {
            receive(NovaSimulation.shared.input(ProcessInfo.processInfo.systemUptime - simulationStart))
        }
        if Date() >= nextRefresh, let status = nova.summary {
            nextRefresh = Date().addingTimeInterval(0.2)
            if status != rawStatus { rawStatus = status }
            let hex = nova.hex
            if hex != rawHex { rawHex = hex }
        }
        if let latest {
            if status != .live { status = .live }
            if sample != latest { sample = latest }
        }
        if !pending.isEmpty {
            presses = Array((pending + presses).prefix(10))
            pending.removeAll(keepingCapacity: true)
        }
    }

    func clear() {
        pending.removeAll(keepingCapacity: true)
        presses.removeAll(keepingCapacity: true)
        pressNumber = 0
    }
}

struct GamepadTestPage: View {
    var workspaceStyle = false
    private let testBlue = Color(hex: 0x96B6E2)
    @EnvironmentObject private var model: AppModel
    @StateObject private var input = GamepadTestMonitor()
    private let ticks = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if workspaceStyle { superNovaTest }
            else { legacyTest }
        }
        .onAppear { input.connect(using: model) }
        .onDisappear { input.detach(from: model) }
        .onReceive(ticks) { _ in input.present() }
        .onChange(of: model.phase) { _ in input.connect(using: model) }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            if !model.detectedSAPJoy { input.connect(using: model) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            if !model.detectedSAPJoy { input.connect(using: model) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            input.detach(from: model)
        }
    }

    private var legacyTest: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        TestPadFace(sample: input.sample, realistic: model.usesT4NProLayout || input.isSAPJoy)
                            .frame(maxWidth: .infinity)
                            .frame(height: 357)
                        buttonPanel
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 12) {
                        analogPanel
                        historyPanel
                    }
                    .frame(width: 306)
                }
            }
            .padding(22)
            .frame(maxWidth: 1310)
            .frame(maxWidth: .infinity)
        }
    }

    private var superNovaTest: some View {
        SuperNovaWorkspace {
            SuperNovaStage(hasLiveInput: input.sample != nil || input.rawStatus != nil || model.novaModel != nil, centerOffset: -68) { width, height in
                if model.unsupportedDeviceDetected || input.rawStatus != nil {
                    VStack(spacing: 10) {
                        if let nova = model.novaModel {
                            PhotoPadAngle(angle: .oblique, active: input.sample?.pressed ?? [], sample: input.sample)
                                .environment(\.controllerArtwork, PhotoPadArt.nova(nova))
                                .frame(height: height * (input.rawHex.isEmpty ? 0.87 : 0.65))
                        } else if let cover = model.candidateArtwork?.image("front") {
                            Image(nsImage: cover).resizable().scaledToFit().frame(maxHeight: height * 0.65)
                        }
                        if let name = input.deviceName {
                            Text("系统输入 · " + name).font(.caption)
                        } else {
                            Text("系统尚未提供标准手柄输入").font(.caption)
                        }
                        if !input.rawHex.isEmpty {
                            Text(input.rawHex).font(.system(size: 10, design: .monospaced))
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(width: width * 0.84)
                } else {
                SuperNovaPhoto(angle: .oblique,
                               active: input.sample?.pressed ?? [],
                               sample: input.sample)
                    .frame(width: width * 0.87, height: height * 0.87)
                }
            }
            .overlay(alignment: .leading) {
                VStack(spacing: 8) {
                    stick("Test left stick", point: input.sample?.left)
                    stick("Test right stick", point: input.sample?.right)
                }
                .padding(13)
                .frame(width: 138)
                .modifier(TestReadout())
                .padding(.leading, 28)
                .offset(y: -24)
            }
            .overlay(alignment: .trailing) {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("Test triggers")
                    trigger("LT", value: input.sample?.lt)
                    trigger("RT", value: input.sample?.rt)
                    Divider()
                    historyPanel
                }
                .padding(12)
                .frame(width: 182)
                .modifier(TestReadout())
                .padding(.trailing, 28)
                .offset(y: -24)
            }
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    if let raw = input.rawStatus {
                        Text(raw).font(.caption).foregroundStyle(P.text2)
                        Button("重新检测") { retry() }.buttonStyle(.borderless)
                    } else if input.status != .live {
                        Text(statusDetail ?? input.deviceName ?? "等待手柄连接")
                            .font(.caption).foregroundStyle(P.text2)
                        Button("重新检测") { retry() }.buttonStyle(.borderless)
                    }
                }
                .offset(y: -8)
            }
        } controls: {
            buttonPanel
        }
        .tint(testBlue)
    }

    private func retry() {
        if model.detectedSAPJoy && !model.connected {
            model.scheduleScan(after: 0)
        } else {
            input.connect(using: model)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.shared.t("Gamepad test"))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(P.text)
                Text(L10n.shared.t("Test instruction"))
                    .font(.system(size: 12))
                    .foregroundStyle(P.text2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 5) {
                Label(input.deviceName ?? L10n.shared.t("Test idle"),
                      systemImage: input.status == .live ? "checkmark.circle.fill" : "gamecontroller")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(input.status == .live ? Color(hex: 0x68D8AE) : P.text2)
                if let statusDetail {
                    Text(statusDetail).font(.system(size: 11)).foregroundStyle(P.text2)
                }
            }
            if input.status == .unavailable || input.status == .searching || input.status == .waiting {
                Button(L10n.shared.t("Test retry")) {
                    retry()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.bottom, 1)
    }

    private var statusDetail: String? {
        switch input.status {
        case .searching: return nil
        case .permission: return L10n.shared.t("SAPJoy input monitoring required")
        case .unavailable: return L10n.shared.t("Test stream unavailable")
        case .waiting: return L10n.shared.t("Test waiting")
        case .live: return L10n.shared.t(input.isSAPJoy ? "Test mapped source" : "Test system source")
        }
    }

    private var buttonPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("Test buttons")
                if !input.missingPaddles.isEmpty {
                    let names = input.missingPaddles.sorted().map { GamepadSample.label(for: $0) }.joined(separator: " / ")
                    Text(names + " 未独立上报 · 若已映射，请观察对应按键")
                        .font(.caption).foregroundStyle(P.text2)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 11),
                      alignment: .leading, spacing: 6) {
                ForEach(input.controls, id: \.self) { id in
                    let pressed = input.sample?.pressed.contains(id) == true
                    Text(GamepadSample.label(for: id) + (input.missingPaddles.contains(id) ? " —" : ""))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(pressed && workspaceStyle ? Color(hex: 0x101A29) : (pressed ? .white : P.text2))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 27)
                        .background(pressed ? (workspaceStyle ? testBlue : P.accent) : Color.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(workspaceStyle ? 0 : 13)
        .background { if !workspaceStyle { RoundedRectangle(cornerRadius: 10).fill(P.card) } }
    }

    private var analogPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                stick("Test left stick", point: input.sample?.left)
                stick("Test right stick", point: input.sample?.right)
            }
            trigger("LT", value: input.sample?.lt)
            trigger("RT", value: input.sample?.rt)
        }
        .padding(14)
        .background(P.card, in: RoundedRectangle(cornerRadius: 10))
    }

    private func stick(_ key: String, point: CGPoint?) -> some View {
        VStack(spacing: 7) {
            sectionTitle(key)
            ZStack {
                Circle().fill(Color.black.opacity(0.18))
                Circle().strokeBorder(Color.white.opacity(0.21), lineWidth: 1)
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 82, height: 1)
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 82)
                if let point {
                    Circle().fill(Color(hex: 0x68D8AE))
                        .frame(width: 8, height: 8)
                        .offset(x: point.x * 39, y: -point.y * 39)
                }
            }
            .frame(width: 88, height: 88)
            .accessibilityHidden(true)
            Text(point.map { String(format: "X %+.2f  Y %+.2f", $0.x, $0.y) } ?? "X —  Y —")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(P.text2)
        }
        .frame(maxWidth: .infinity)
    }

    private func trigger(_ title: String, value: Double?) -> some View {
        HStack(spacing: 9) {
            Text(title).frame(width: 21, alignment: .leading)
            if workspaceStyle {
                TriggerTravelBar(value: value)
            } else {
                ProgressView(value: value ?? 0)
                    .tint(P.accent)
                    .accessibilityLabel(title)
            }
            Text(value.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                .frame(width: 37, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(P.text2)
    }

    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("Test recent")
                Spacer()
                Button(L10n.shared.t("Test clear")) { input.clear() }
                    .buttonStyle(.borderless)
                    .disabled(input.presses.isEmpty)
                    .font(.system(size: 11))
            }
            if input.presses.isEmpty {
                Text(L10n.shared.t("Test no presses"))
                    .font(.system(size: 11))
                    .foregroundStyle(P.text3)
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                ForEach(input.presses.prefix(6)) { press in
                    HStack {
                        Text(press.controls.map(GamepadSample.label).joined(separator: " + "))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(P.text)
                        Spacer()
                        Text("\(press.id)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(P.text3)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(P.card, in: RoundedRectangle(cornerRadius: 10))
    }

    private func sectionTitle(_ key: String) -> some View {
        Text(key == "Test triggers" ? "扳机行程" : L10n.shared.t(key))
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(P.text)
    }
}

private struct TestReadout: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color(hex: 0x111C2C), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0x2C3C50)))
    }
}

private struct TestPadFace: View {
    @Environment(\.controllerArtwork) private var artwork
    let sample: GamepadSample?
    let realistic: Bool
    @State private var angle: PhotoPadArt.Angle = .front

    var body: some View {
        VStack(spacing: 0) {
            if realistic && artwork.availableAngles.count > 1 {
                Picker("查看角度", selection: $angle) {
                    ForEach(artwork.availableAngles) { angle in Text(angle.title).tag(angle) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: artwork.availableAngles.contains(.oblique) ? 280 : 210)
                .padding(.top, 8)
            }
            if realistic && angle != .front && artwork.availableAngles.contains(angle) {
                PhotoPadAngle(angle: angle, active: sample?.pressed ?? [], sample: sample)
                    .padding(10)
            } else {
                front
            }
        }
        .background(
            RadialGradient(colors: [Color(hex: 0x263651), Color(hex: 0x151820)],
                           center: .center, startRadius: 10, endRadius: 390),
            in: RoundedRectangle(cornerRadius: 12))
    }

    private var front: some View {
        GeometryReader { geo in
            let scale = max(0, min((geo.size.width - 24) / PadArt.imageW, (geo.size.height - 18) / PadArt.imageH))
            let w = PadArt.imageW * scale
            let h = PadArt.imageH * scale
            ZStack {
                PadFaceImage(realistic: realistic)

                if let sample {
                    if realistic, let photo = artwork.scene(.front) {
                        ForEach(photo.parts.filter { sample.pressed.contains($0.id) }) { part in
                            let rect = photo.bounds(for: part, in: CGSize(width: w, height: h))
                            artwork.highlight(part.id, on: .front, color: P.accent)
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                        }
                    } else {
                        ForEach(PadArt.spots.filter { sample.pressed.contains($0.id) }) { spot in
                            spot.shape.fill(P.accent.opacity(0.56))
                                .overlay(spot.shape.stroke(.white.opacity(0.66), lineWidth: 1))
                                .frame(width: spot.bounds.width * scale, height: spot.bounds.height * scale)
                                .position(x: spot.bounds.midX * scale, y: spot.bounds.midY * scale)
                        }
                    }
                    stickDot(sample.left, id: 6, scale: scale)
                    stickDot(sample.right, id: 9, scale: scale)
                }
            }
            .frame(width: w, height: h)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    private func stickDot(_ point: CGPoint, id: UInt8, scale: CGFloat) -> some View {
        let spots = realistic ? artwork.frontSpots : PadArt.spots
        let center = spots.first { $0.id == id }?.bounds ?? .zero
        return Circle().fill(Color(hex: 0x68D8AE)).frame(width: 8, height: 8)
            .position(x: (center.midX + point.x * 39) * scale,
                      y: (center.midY - point.y * 39) * scale)
    }
}
