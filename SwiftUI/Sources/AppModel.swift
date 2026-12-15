import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case idle, scanning, connected, offline
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var detectedDeviceNames: [String] = []
    @Published private(set) var candidateIdentity: ControllerCatalog.Identity?
    var novaModel: NovaModel? {
        guard !connected, !detectedSAPJoy, let identity = candidateIdentity,
              let model = NovaModel(rawValue: identity.model), identity.productID == model.pid,
              identity.mode == "Wired" else { return nil }
        return model
    }
    var candidateArtwork: PhotoPadArt? {
        if let novaModel { return PhotoPadArt.nova(novaModel) }
        return PhotoPadArt.preview(for: candidateIdentity)
    }
    /// 接收器停在 XInput 模式（伪装成 045E:028E）。只能识别，无法读写配置。
    @Published private(set) var receiverInXInputMode = false
    @Published private(set) var batteryPercent: Int?
    @Published private(set) var receiverConnection = false
    @Published private(set) var info: DeviceInfo?
    @Published private(set) var mappings: [UInt8: KeyMapping] = [:]
    @Published private(set) var sapJoyHardware: SAPJoyHardwareProfile?
    @Published private(set) var sapJoyMappings: [UInt8: SAPJoyKeyMapping] = [:]
    @Published private(set) var sapJoyPanelDrafts: [SAPJoyPanelBlock: [UInt8]] = [:]
    @Published private(set) var sapJoyConfigBusy = false
    @Published private(set) var sapJoyPanelMessage: String?
    @Published private var sapJoyPanelOriginals: [SAPJoyPanelBlock: [UInt8]] = [:]
    private var scanAfterSAPJoyOperation = false
    private static let initialKey: UInt8 =
        Bundle.main.bundleIdentifier?.hasPrefix("com.hung.gamesir.t4npro") == true ? 1 : 36
    @Published var selected: UInt8 = AppModel.initialKey
    @Published private(set) var draft: KeyMapping = .blank(AppModel.initialKey)
    @Published private(set) var profile: Int = 0
    @Published private(set) var progress: (done: Int, total: Int)?
    @Published private(set) var toast: String?
    /// 每次写入/切档成功 +1，3D 模型据此播一次反馈动画
    @Published private(set) var writePulse: Int = 0
    @Published private(set) var modeLabel: String = ""
    @Published private(set) var diagnostics: [String] = []
    @Published var showDiagnostics = false
    @Published private(set) var detectedSAPJoy = false
    @Published private(set) var needsInputMonitoring = false

    // MARK: 面板配置（灯光 / 震动 / 摇杆 / 扳机 / 体感）

    @Published var light = LightConfig()
    @Published var vibration = VibrationConfig()
    @Published var sticks: [StickConfig] = [StickConfig(type: 0), StickConfig(type: 1)]
    @Published var triggers: [TriggerConfig] = [TriggerConfig(triggerID: 0),
                                                TriggerConfig(triggerID: 1)]
    @Published var motion = MotionConfig()
    @Published private(set) var reportRate: Int = 0
    @Published private(set) var sleepMin: Int = 0
    @Published private(set) var chargeBase = false
    /// 配置是否已经从手柄读回来（读不到时面板显示灰态，不假装有值）
    @Published private(set) var configLoaded = false

    private var pendingWrites: [String: Task<Void, Never>] = [:]

    private var session: HIDSession?
    private var sapJoySession: SAPJoyInfoProbe?
    private var toastTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var started = false

    // MARK: 派生状态

    var connected: Bool { phase == .connected }
    var sapJoyController: Bool { sapJoyHardware != nil }
    var unsupportedDeviceDetected: Bool { !connected && !detectedDeviceNames.isEmpty && !detectedSAPJoy }
    var connectedDeviceName: String? {
        connected ? info?.model : (unsupportedDeviceDetected ? detectedDeviceNames.joined(separator: " / ") : nil)
    }
    var usesT4NProLayout: Bool {
        detectedSAPJoy || (Bundle.main.bundleIdentifier?.hasPrefix("com.hung.gamesir.t4npro") ?? false)
    }
    var offlineStatus: String {
        if phase == .scanning { return L10n.shared.t("Scanning HID") }
        if needsInputMonitoring { return L10n.shared.t("SAPJoy input monitoring required") }
        if receiverInXInputMode { return L10n.shared.t("XInput mode notice") }
        if unsupportedDeviceDetected { return "已检测设备 · 待适配" }
        if detectedSAPJoy { return L10n.shared.t("SAPJoy detected") }
        return L10n.shared.t("No pad")
    }
    var statusText: String {
        switch phase {
        case .connected: return info?.transport == "Bluetooth" ? "蓝牙已连接" : "有线已连接"
        case .scanning:  return "扫描中…"
        default:         return offlineStatus
        }
    }

    /// 未连接时中间区显示的多行说明。
    var connectionNotice: String {
        if unsupportedDeviceDetected {
            return """
            已检测到手柄接口
            此型号的配置功能尚未适配
            请使用「导出适配资料」工具提交设备信息
            帮助我们加快适配并补全手柄支持列表
            """
        }
        return """
        当前配置功能仅适配超新星
        请用 USB 数据线连接手柄
        并在手柄上切换到 Xbox 模式
        若仍未连接，请为 GameSir Connect 开启输入监控权限
        """
    }

    var storedMapping: KeyMapping { mappings[selected] ?? .blank(selected) }
    var isDirty: Bool { draft.normalized().payload() != storedMapping.normalized().payload() }
    var canEditSelected: Bool {
        guard sapJoyController else { return configLoaded }
        guard let mapping = sapJoyMappings[selected] else { return false }
        return mapping.gamepadKeyCount <= 3 && [0, 1].contains(mapping.mappingType)
    }

    var selectedKey: PadKey? { PadKey.byID[selected] }

    var tagText: String {
        if isDirty { return "未写入" }
        return isModified(selected) ? L10n.shared.t("Modified") : L10n.shared.t("Default short")
    }

    func isModified(_ id: UInt8) -> Bool {
        if sapJoyController {
            if id == selected && isDirty { return true }
            guard let mapping = sapJoyMappings[id], mapping.mappingType != 0 else { return false }
            return mapping.mappingType != 1 || mapping.gamepadKeyCount != 1
                || mapping.targetCodes.first != id || mapping.turboMode != 0 || mapping.toggle != 0
        }
        return ((id == selected) ? draft : (mappings[id] ?? .blank(id))).isModified
    }

    // MARK: 启动

    func start() {
        guard !started else { return }
        started = true
        if NovaSimulation.enabled {
            candidateIdentity = ControllerCatalog.identities.first {
                $0.model == "T4N2" && $0.vendorID == 0x3537 && $0.productID == 0x100F && $0.mode == "Wired"
            }
            detectedDeviceNames = ["启明星 2（模拟）"]
            phase = .offline
            return
        }
        HIDHub.shared.start()
        HIDHub.shared.onArrival = { [weak self] in
            guard let self else { return }
            if self.phase != .connected { self.scheduleScan(after: 0.6) }
        }
        HIDHub.shared.onRemoval = { [weak self] in
            guard let self else { return }
            self.scheduleScan(after: 0.4)
        }
        scanTask = Task { await self.scan() }
    }

    func scheduleScan(after delay: Double) {
        scanTask?.cancel()
        scanTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            await self.scan()
        }
    }

    // MARK: 连接

    func scan() async {
        guard !NovaSimulation.enabled else { return }
        if phase == .scanning { return }
        if sapJoyConfigBusy {
            scanAfterSAPJoyOperation = true
            return
        }
        phase = .scanning
        diagnostics = []
        needsInputMonitoring = false
        configLoaded = false
        mappings = [:]
        draft = .blank(selected)
        sapJoyMappings = [:]
        await closeSession()

        let hub = HIDHub.shared
        let all = hub.devices()
        receiverInXInputMode = all.contains(where: \.isXbox360Persona)
        detectedDeviceNames = Array(Set(all.compactMap { ControllerCatalog.name(for: $0) })).sorted()
        let identities = all.flatMap { ControllerCatalog.matches($0) }
        candidateIdentity = ControllerAdapter.uniqueIdentity(identities)
        if let identity = candidateIdentity, let nova = NovaModel(rawValue: identity.model),
           let wired = identities.first(where: { $0.model == identity.model && $0.productID == nova.pid }) {
            candidateIdentity = wired
        }
        var cands = hub.candidates()
        diagnostics.append("HID 接口 \(all.count) 个，待试探 \(cands.count) 个")
        let sapJoyFamily = all.filter(\.isSAPJoyFamily)
        let sapJoyInterfaces = sapJoyFamily.filter(\.hasSAPJoyConfigReports)
        detectedSAPJoy = !sapJoyFamily.isEmpty
        if receiverInXInputMode {
            diagnostics.append("·  接收器处于 XInput 身份 045E:028E：HID 输出只接受 8 字节震动报告，厂商报告被系统驱动拒绝")
            diagnostics.append("   配置读写需接收器处于 3537:103E：再按一次 M＋Home 即可切回，切回后会自动重连")
        }
        for d in all {
            let reason = d.isSAPJoyFamily ? nil : hub.rejectReason(d)
            let familyNote = d.isSAPJoyFamily ? "   ← SAPJoy USB"
                : (d.isDS4Persona ? "   ← DS4 游戏身份：跳过通用 C3 探测"
                    : (d.isXbox360Persona ? "   ← 接收器 XInput 身份：无配置通道，跳过 C3 探测" : ""))
            diagnostics.append((reason == nil ? "·  " : "×  ") + d.summaryLine
                + (reason.map { "   ← \($0)" } ?? "") + familyNote)
        }

        for d in sapJoyInterfaces {
            diagnostics.append(String(format: "→ SAPJoy FFA0：Output 07 → Input 06，输出 %dB · 主使用页 %04X",
                                      d.maxOut, d.usagePage))
            guard let probe = SAPJoyInfoProbe(device: d.device, outputReportID: 0x07,
                                             inputReportID: 0x06, outputLength: d.maxOut) else {
                diagnostics.append("× 无法建立 SAPJoy HID 会话")
                continue
            }
            if probe.openStatus != 0 {
                needsInputMonitoring = needsInputMonitoring || probe.needsInputMonitoring
                diagnostics.append("× SAPJoy 接口打开失败 · \(probe.diagnosticSummary)")
                if probe.needsInputMonitoring {
                    diagnostics.append("× 当前 App 无权打开手柄接口，请退出 App，在输入监控中用「−」移除旧授权，再打开当前版本重新授权")
                }
                await probe.close()
                continue
            }
            let result = await probe.readInfo(timeout: d.productID == 0x103E ? 1.8 : 0.8)
            diagnostics.append(d.productID == 0x103E ? "连接路径：2.4G 接收器，等待已配对手柄回复" : "连接路径：USB 有线直连")
            diagnostics.append("  SAPJoy HID: \(probe.diagnosticSummary)")
            if let result, let hardware = SAPJoyHardwareProfile(deviceID: result.deviceID) {
                info = DeviceInfo(mac: result.mac, fw: result.firmware,
                                  model: hardware.displayName, transport: d.transport)
                mappings = [:]
                configLoaded = false
                modeLabel = L10n.shared.t("SAPJoy onboard mapping")
                diagnostics.append(String(format: "✓ SAPJoy 设备信息：ID %02X · FW %04X · MAC %@ · 电量 %@ · 外观版本 %02X",
                                          result.deviceID, result.firmware, result.mac,
                                          result.battery == 255 ? "充电中/未知" : "\(min(Int(result.battery), 100))%",
                                          result.themeID))
                var readCount = 0
                var changed: [String] = []
                var native: [UInt8: SAPJoyKeyMapping] = [:]
                var editor: [UInt8: KeyMapping] = [:]
                for key in PadKey.all {
                    if let mapping = await probe.readMapping(key: key.id) {
                        readCount += 1
                        native[key.id] = mapping
                        if mapping.mappingType == 0 {
                            editor[key.id] = .blank(key.id)
                        } else if mapping.mappingType == 1,
                                  mapping.gamepadKeyCount <= 3 {
                            let entries = mapping.targetCodes.prefix(Int(mapping.gamepadKeyCount))
                                .map { MapEntry(mode: 1, keyID: $0) }
                            let padded = Array(entries) + Array(repeating: MapEntry.none,
                                                                count: max(0, 3 - entries.count))
                            editor[key.id] = KeyMapping(keyID: key.id, maps: padded,
                                                        turbo: 0, toggle: mapping.toggle)
                        }
                        if mapping.mappingType == 1, mapping.gamepadKeyCount > 0,
                           mapping.targetCodes.first != key.id {
                            changed.append(mapping.summary)
                        }
                    }
                }
                diagnostics.append("  SAPJoy 映射读取：\(readCount)/\(PadKey.all.count) 个键有回包")
                diagnostics.append(contentsOf: changed.map { "  "+$0 })
                sapJoyMappings = native
                mappings = editor
                draft = (editor[selected] ?? .blank(selected)).normalized()
                configLoaded = !native.isEmpty
                sapJoyHardware = hardware
                if readCount == 0 {
                    diagnostics.append("  映射读取无回包；未发送任何写入")
                }
                batteryPercent = result.battery <= 100 ? Int(result.battery) : nil
                receiverConnection = d.productID == 0x103E
                sapJoySession = probe
                needsInputMonitoring = false
                phase = .connected
                toast(L10n.shared.t("T4N Pro connected"))
                return
            }
            await probe.close()
            if let result {
                diagnostics.append(String(format: "× SAPJoy 回复型号 ID %02X，当前 App 支持 T4N Pro", result.deviceID))
                detectedSAPJoy = false
            } else {
                diagnostics.append("× SAPJoy 设备信息查询无回包；尚未完成握手")
            }
        }
        if detectedSAPJoy {
            if sapJoyInterfaces.isEmpty {
                diagnostics.append("× 手柄已枚举，描述符没有声明 SAPJoy 07/06 配置接口")
            }
            if sapJoyFamily.contains(where: { $0.productID == 0x103E }) {
                diagnostics.append("接收器已枚举但未完成手柄握手，请确认手柄已开机、配对并处于 XInput 模式后重新扫描")
            }
            phase = .offline
            info = nil
            toast(offlineStatus)
            return
        }

        if !detectedDeviceNames.isEmpty {
            phase = .offline
            info = nil
            diagnostics.append("已检测到 Windows 设备表中的接口，配置功能待适配，可导出资料")
            for model in Set(identities.map(\.model)).sorted() {
                if let adapter = ControllerAdapter.profile(for: model) {
                    diagnostics.append("· \(model)：\(adapter.wire.rawValue)，Windows proxy \(adapter.windowsProxy)，读写待实机验证")
                }
            }
            return
        }

        // 有 64 字节报文空间的先试，省时间。
        cands.sort { a, b in
            if a.plausible != b.plausible { return a.plausible }
            return max(a.maxOut, a.maxFeature) > max(b.maxOut, b.maxFeature)
        }

        let preferred = cachedCombo()
        for d in cands {
            if Task.isCancelled { phase = .offline; return }
            if let (s, f) = await HIDSession.attach(d, preferred: preferred, timeout: 0.35) {
                session = s
                modeLabel = s.modeLabel
                // Firmware often spoofs a generic name ("XBOX 360 For Windows").
                // Prefer the catalog name when the VID/PID is known.
                let displayName = ControllerCatalog.name(for: d) ?? d.product
                info = DeviceInfo.parse(f.payload, model: displayName, transport: d.transport)
                saveCombo(HIDSession.Combo(write: s.writeMode, read: s.readMode))
                phase = .connected
                diagnostics.append("✓ 命中 \(displayName)  \(d.idString)  通道 \(s.modeLabel)")
                await loadAllMappings()
                await loadPanelConfigs()
                if mappings.values.allSatisfy({ !$0.isModified }) {
                    toast(L10n.shared.f("Connected device", displayName))
                } else {
                    toast(L10n.shared.f("Connected device", displayName))
                }
                return
            }
            diagnostics.append("×  \(d.product) \(d.idString) 四种通道均无响应")
        }

        phase = .offline
        session = nil
        configLoaded = false
        if !cands.isEmpty || !all.isEmpty {
            toast(L10n.shared.t("No device"))
        }
    }

    func refreshBattery() async {
        guard connected, !sapJoyConfigBusy, let session = sapJoySession else { return }
        sapJoyConfigBusy = true
        defer { finishSAPJoyOperation() }
        guard let result = await session.readInfo(), sapJoySession === session,
              result.deviceID == sapJoyHardware?.rawValue else { return }
        batteryPercent = result.battery <= 100 ? Int(result.battery) : nil
    }

    func startGamepadInput(_ handler: @escaping (GamepadSample) -> Void) -> Bool {
        sapJoySession?.startGamepadInput(handler) ?? false
    }

    func stopGamepadInput() {
        sapJoySession?.stopGamepadInput()
    }

    func superNovaLightBytes(_ block: SAPJoyPanelBlock, draft: Bool) -> [UInt8]? {
        draft ? sapJoyPanelDrafts[block] : sapJoyPanelOriginals[block]
    }

    func readSAPJoyPanels(_ blocks: [SAPJoyPanelBlock], force: Bool = false, sharedOption: Int? = nil, reportStatus: Bool = true) async {
        guard let session = sapJoySession, let hardware = sapJoyHardware, connected else { return }
        while sapJoyConfigBusy {
            do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return }
            guard sapJoySession === session, connected else { return }
        }
        let toRead = blocks.filter { hardware.supports($0) && (sapJoyPanelOriginals[$0] == nil || force) }
        guard !toRead.isEmpty else { return }
        sapJoyConfigBusy = true
        defer { finishSAPJoyOperation() }
        if reportStatus { sapJoyPanelMessage = "正在读取机内设置…" }
        var received = 0
        for block in toRead {
            if let bytes = await session.readPanel(block) {
                var draft = bytes
                if block == .dpad, let sharedOption, let old = sapJoyPanelOriginals[block],
                   let pending = sapJoyPanelDrafts[block] {
                    for index in draft.indices where index != sharedOption && old.indices.contains(index)
                        && pending.indices.contains(index) && pending[index] != old[index] {
                        draft[index] = pending[index]
                    }
                }
                sapJoyPanelOriginals[block] = bytes
                sapJoyPanelDrafts[block] = draft
                received += 1
            }
        }
        if reportStatus {
            sapJoyPanelMessage = received == toRead.count ? "已读取机内设置" : "已读取 \(received)/\(toRead.count) 组参数"
        }
    }

    func hasSAPJoyPanelEdits(_ blocks: [SAPJoyPanelBlock], sharedOption: Int? = nil) -> Bool {
        blocks.contains { editablePanelBytes($0, sharedOption: sharedOption) != sapJoyPanelOriginals[$0] }
    }

    private func editablePanelBytes(_ block: SAPJoyPanelBlock, sharedOption: Int?) -> [UInt8]? {
        guard let draft = sapJoyPanelDrafts[block], var original = sapJoyPanelOriginals[block] else { return nil }
        guard block == .dpad, let sharedOption else { return draft }
        if original.indices.contains(sharedOption), draft.indices.contains(sharedOption) {
            original[sharedOption] = draft[sharedOption]
        }
        return original
    }

    func editSAPJoyPanel(_ block: SAPJoyPanelBlock, offset: Int, value: Int) {
        guard !sapJoyConfigBusy, var bytes = sapJoyPanelDrafts[block] else { return }
        block.set(offset, to: UInt8(clamping: value), in: &bytes)
        sapJoyPanelDrafts[block] = bytes
        if block == .light && offset == 0 && sapJoyHardware == .superNova,
           var strip = sapJoyPanelDrafts[.lightColor(4)] {
            strip[3] = bytes[0]
            sapJoyPanelDrafts[.lightColor(4)] = strip
        }
        sapJoyPanelMessage = "有未保存的改动"
    }

    func editSAPJoyDirection(_ block: SAPJoyPanelBlock, target: Int) {
        guard !sapJoyConfigBusy, case .direction = block, var bytes = sapJoyPanelDrafts[block],
              target == -1 || (0...15).contains(target) || target == 45 else { return }
        bytes[10] = target == -1 ? 0 : 1
        bytes[11] = target == -1 ? 0 : 1
        bytes[12] = UInt8(clamping: target)
        bytes[13...15] = [0, 0, 0]
        if target >= 0 && bytes[9] == 0 { bytes[9] = 1 }
        sapJoyPanelDrafts[block] = bytes
        sapJoyPanelMessage = "有未保存的改动"
    }

    func saveSAPJoyPanels(_ blocks: [SAPJoyPanelBlock], sharedOption: Int? = nil) async {
        guard let session = sapJoySession, let hardware = sapJoyHardware, connected,
              !sapJoyConfigBusy else { return }
        sapJoyConfigBusy = true
        defer { finishSAPJoyOperation() }
        sapJoyPanelMessage = "正在写入并核对…"
        typealias Change = (block: SAPJoyPanelBlock, before: [UInt8], after: [UInt8])
        let stripColor = SAPJoyPanelBlock.lightColor(4)
        let reapplyStripColor = hardware == .superNova && blocks.contains(.light)
            && sapJoyPanelDrafts[.light]?[2] != sapJoyPanelOriginals[.light]?[2]
        var changes: [Change] = []
        for block in blocks where hardware.supports(block) {
            guard let original = sapJoyPanelOriginals[block],
                  let draft = editablePanelBytes(block, sharedOption: sharedOption),
                  original != draft || (reapplyStripColor && block == stripColor) else { continue }
            guard block.validate(draft, against: original) else {
                sapJoyPanelMessage = "曲线横坐标需要从小到大，起始死区须小于末端死区"
                return
            }
            guard let current = await session.readPanel(block), block.matchesReadback(current, expected: original) else {
                sapJoyPanelMessage = "无法确认原始参数，请重新读取后再保存"
                return
            }
            changes.append((block, current, draft))
        }
        guard !changes.isEmpty else { return }

        func restore(_ attempted: [Change], persist: Bool) async -> Bool {
            var restored = true
            let restoreChanges = attempted.reversed().filter { !reapplyStripColor || $0.block != stripColor }
            for change in restoreChanges {
                let current = await session.readPanel(change.block)
                if current != change.before {
                    _ = await session.writePanel(change.block, bytes: change.before)
                    if let echo = await session.readPanel(change.block) {
                        if !change.block.matchesReadback(echo, expected: change.before) { restored = false }
                    } else { restored = false }
                }
            }
            // Restore the strip after the mode, even if its stored HSV bytes are unchanged.
            let stripToRestore = reapplyStripColor ? changes.first { $0.block == stripColor } : nil
            if let strip = stripToRestore {
                _ = await session.writePanel(strip.block, bytes: strip.before)
                if let echo = await session.readPanel(strip.block) {
                    if !strip.block.matchesReadback(echo, expected: strip.before) { restored = false }
                } else { restored = false }
            }
            if persist, restored {
                restored = await session.saveConfigPage()
            }
            if !restored {
                let affected = attempted.map(\.block) + (stripToRestore.map { [$0.block] } ?? [])
                for block in Set(affected) {
                    sapJoyPanelOriginals.removeValue(forKey: block)
                    sapJoyPanelDrafts.removeValue(forKey: block)
                }
            }
            return restored
        }

        func matches(_ bytes: [UInt8], change: Change) -> Bool {
            change.block.matchesReadback(bytes, expected: change.after)
        }

        var attempted: [Change] = []
        for change in changes {
            attempted.append(change)
            let accepted = await session.writePanel(change.block, bytes: change.after)
            // The strip and mode can update each other. Read them together
            // after all SET commands have been sent and the page is saved.
            if hardware == .superNova && (change.block == .light || change.block == stripColor) {
                continue
            }
            let echo = await session.readPanel(change.block)
            guard accepted && echo == change.after else {
                sapJoyPanelMessage = await restore(attempted, persist: false)
                    ? "写入未通过核对，原值已恢复" : "写入未通过核对，请重新读取设备"
                return
            }
        }
        // GameSir Connect debounces the save after completing its SET commands.
        try? await Task.sleep(nanoseconds: 500_000_000)
        let saved = await session.saveConfigPage()
        let isLightingEdit = hardware == .superNova && changes.contains {
            $0.block == .light || $0.block == stripColor
        }
        if !saved && !isLightingEdit {
            sapJoyPanelMessage = await restore(attempted, persist: true)
                ? "保存未确认，原值已恢复" : "保存未确认，请重新读取设备"
            return
        }

        var readBack: [SAPJoyPanelBlock: [UInt8]] = [:]
        for change in changes {
            var bytes = await session.readPanel(change.block)
            if isLightingEdit && bytes.map({ matches($0, change: change) }) != true {
                // Some firmware replies before the new LED state is visible to GET.
                try? await Task.sleep(nanoseconds: 200_000_000)
                bytes = await session.readPanel(change.block)
            }
            guard let bytes, matches(bytes, change: change) else {
                let restored = await restore(attempted, persist: true)
                let field = change.block == .light ? "灯效模式" : change.block == stripColor ? "灯条颜色" : "设置"
                sapJoyPanelMessage = restored
                    ? "\(field)读回不一致，原值已恢复" : "\(field)读回不一致，请重新读取设备"
                return
            }
            readBack[change.block] = bytes
        }
        for (block, bytes) in readBack {
            sapJoyPanelOriginals[block] = bytes
            if block != .dpad || sharedOption == nil {
                sapJoyPanelDrafts[block] = bytes
            }
        }
        sapJoyPanelMessage = saved ? "已保存并从手柄读回核对" : "灯光已生效，手柄未确认保存，重连后请核对"
    }

    func previewSAPJoyVibration(left: Bool, right: Bool) async {
        guard let session = sapJoySession, connected, !sapJoyConfigBusy,
              let bytes = sapJoyPanelDrafts[.vibration] else { return }
        sapJoyConfigBusy = true
        defer { finishSAPJoyOperation() }
        let acknowledged = await session.previewVibration(left: left ? min(bytes[0], 100) : 0,
                                                           right: right ? min(bytes[1], 100) : 0)
        if acknowledged {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        _ = await session.previewVibration(left: 0, right: 0)
        if !acknowledged { sapJoyPanelMessage = "手柄没有确认试震" }
    }

    private func finishSAPJoyOperation() {
        sapJoyConfigBusy = false
        if scanAfterSAPJoyOperation {
            scanAfterSAPJoyOperation = false
            scheduleScan(after: 0)
        }
    }

    private func closeSession() async {
        session?.close()
        session = nil
        let oldSAPJoySession = sapJoySession
        sapJoySession = nil
        sapJoyPanelOriginals = [:]
        sapJoyPanelDrafts = [:]
        sapJoyPanelMessage = nil
        batteryPercent = nil
        receiverConnection = false
        sapJoyHardware = nil
        sapJoyMappings = [:]
        await oldSAPJoySession?.close()
    }

    // MARK: 读取

    func loadAllMappings() async {
        guard let session else { return }
        let total = PadKey.all.count
        progress = (0, total)
        var fresh: [UInt8: KeyMapping] = [:]
        var failures = 0

        for (i, key) in PadKey.all.enumerated() {
            if Task.isCancelled { break }
            let f = await session.request(cmd: GSCmd.keyMapping.rawValue,
                                          action: GSAction.query.rawValue,
                                          payload: [key.id],
                                          timeout: 0.6)
            if let f, let m = KeyMapping.decode(f.payload), m.keyID == key.id {
                fresh[key.id] = m
                failures = 0
            } else {
                failures += 1
                if failures >= 4 {
                    progress = nil
                    toast(L10n.shared.t("Read interrupted"))
                    break
                }
            }
            progress = (i + 1, total)
        }
        progress = nil
        if !fresh.isEmpty {
            mappings = fresh
            draft = (fresh[selected] ?? .blank(selected)).normalized()
        }
    }

    // MARK: 读取面板配置
    //
    // 读不到就保持 configLoaded = false，界面据此显示灰态 —— 不拿默认值冒充手柄里的值。

    func loadPanelConfigs() async {
        guard let session else { return }
        configLoaded = false
        var hits = 0

        if let f = await session.request(cmd: GSCmd.light.rawValue,
                                         action: GSAction.query.rawValue,
                                         payload: [], timeout: 0.8),
           let v = LightConfig.decode(f.payload) {
            light = v
            hits += 1
        }

        if let f = await session.request(cmd: GSCmd.vibration.rawValue,
                                         action: GSAction.query.rawValue,
                                         payload: [], timeout: 0.8),
           let v = VibrationConfig.decode(f.payload) {
            vibration = v
            hits += 1
        }

        for i in 0..<2 {
            if let f = await session.request(cmd: GSCmd.stick.rawValue,
                                             action: GSAction.query.rawValue,
                                             payload: [UInt8(i)], timeout: 0.8),
               let v = StickConfig.decode(f.payload) {
                var s = v
                s.type = i
                sticks[i] = s
                hits += 1
            }
        }

        for i in 0..<2 {
            if let f = await session.request(cmd: GSCmd.trigger.rawValue,
                                             action: GSAction.query.rawValue,
                                             payload: TriggerConfig.query(i), timeout: 0.8),
               let v = TriggerConfig.decode(f.payload) {
                var t = v
                t.triggerID = i
                triggers[i] = t
                hits += 1
            }
        }

        if let f = await session.request(cmd: GSCmd.motion.rawValue,
                                         action: GSAction.query.rawValue,
                                         payload: [], timeout: 0.8),
           let v = MotionConfig.decode(f.payload) { motion = v; hits += 1 }

        if let f = await session.request(cmd: GSCmd.reportRate.rawValue,
                                         action: GSAction.query.rawValue,
                                         payload: [], timeout: 0.8),
           f.payload.count >= 2 {
            reportRate = Int(f.payload[0]) | (Int(f.payload[1]) << 8)
        }

        if let f = await session.request(cmd: GSCmd.chargeSleep.rawValue,
                                         action: GSAction.query.rawValue,
                                         payload: [], timeout: 0.8),
           f.payload.count >= 2 {
            sleepMin = Int(f.payload[0])
            chargeBase = f.payload[1] != 0
        }

        configLoaded = connected && hits >= 3
    }

    // MARK: 写入面板配置
    //
    // 每类配置写前都先 cmd 50 / action 2 选中当前档 —— 和驱动的 savePropertyInternal 一致，
    // 否则会落到手柄上「当前正在用」的那一档。

    private func push(_ key: String, delay: Double = 0.35, _ op: @escaping () async -> Void) {
        pendingWrites[key]?.cancel()
        pendingWrites[key] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, self != nil else { return }
            await op()
        }
    }

    private func send(_ cmd: GSCmd, _ payload: [UInt8], _ label: String,
                      quiet: Bool = false) async {
        guard let session, connected else {
            if !quiet { toast(L10n.shared.f("UI only", label)) }
            return
        }
        guard configLoaded else {
            if !quiet { toast(L10n.shared.t("Read config before writing")) }
            return
        }
        // 先选档
        _ = await session.request(cmd: GSCmd.profileSwitch.rawValue,
                                  action: GSAction.reset.rawValue,
                                  payload: [UInt8(profile)], timeout: 0.6)
        let f = await session.request(cmd: cmd.rawValue, action: GSAction.write.rawValue,
                                      payload: payload, timeout: 1.0)
        guard f != nil else {
            toast(L10n.shared.f("Write timeout", label))
            return
        }
        if !quiet { toast(L10n.shared.f("Written", label)) }
    }

    func writeLight() {
        let p = light.payload()
        push("light") { await self.send(.light, p, L10n.shared.t("Light toast")) }
    }

    func writeVibration() {
        let p = vibration.payload()
        push("vibration") { await self.send(.vibration, p, L10n.shared.t("Vibration toast")) }
    }

    func testVibration(ms: Int = 400) {
        Task {
            guard let session, connected else { toast(L10n.shared.t("No pad")); return }
            guard configLoaded else { toast(L10n.shared.t("Read config before writing")); return }
            let p = VibrationConfig.testPayload(leftGrip: vibration.leftGrip + 1,
                                                rightGrip: vibration.rightGrip + 1, ms: ms)
            _ = await session.request(cmd: GSCmd.vibration.rawValue,
                                      action: GSAction.test.rawValue,
                                      payload: p, timeout: 0.8)
        }
    }

    func writeStick(_ i: Int) {
        guard sticks.indices.contains(i) else { return }
        let p = sticks[i].payload()
        push("stick\(i)") { await self.send(.stick, p, "摇杆 \(i == 0 ? "左" : "右")") }
    }

    func writeTrigger(_ i: Int) {
        guard triggers.indices.contains(i) else { return }
        let p = triggers[i].payload()
        push("trigger\(i)") { await self.send(.trigger, p, "扳机 \(i == 0 ? "LT" : "RT")") }
    }

    func writeMotion() {
        let p = motion.payload()
        push("motion") { await self.send(.motion, p, L10n.shared.t("Motion toast")) }
    }

    func writeReportRate(_ hz: Int) {
        var p = [UInt8](repeating: 0, count: 2)
        p[0] = UInt8(hz & 0xFF); p[1] = UInt8((hz >> 8) & 0xFF)
        push("rate") { await self.send(.reportRate, p, L10n.shared.t("Rate toast")) }
    }

    func writeSleep(minutes: Int, chargeBase: Bool) {
        let p: [UInt8] = [UInt8(max(0, min(255, minutes))), chargeBase ? 1 : 0]
        push("sleep") { await self.send(.chargeSleep, p, L10n.shared.t("Sleep toast")) }
    }

    // MARK: 编辑当前键

    func select(_ id: UInt8) {
        guard id != selected else { return }
        if isDirty, let key = selectedKey {
            toast(L10n.shared.f("Unsaved", key.label))
        }
        selected = id
        draft = (mappings[id] ?? .blank(id)).normalized()
    }

    // MARK: 编辑草稿

    func setTarget(slot: Int, mode: UInt8, keyID: UInt8) {
        guard slot < 3 else { return }
        var m = draft
        m.maps[slot] = MapEntry(mode: mode, keyID: keyID)
        draft = m.normalized()
    }

    func addSlot() {
        var m = draft
        guard m.liveCount < 3 else { return }
        m.maps[min(m.liveCount, 2)] = MapEntry(mode: 1, keyID: 1)   // 默认给 A
        draft = m.normalized()
    }

    func removeSlot(_ slot: Int) {
        var m = draft
        guard slot < 3 else { return }
        m.maps.remove(at: slot)
        m.maps.append(.none)
        draft = m.normalized()
    }

    func setTurbo(_ v: Int) {
        draft.turbo = UInt8(max(0, min(30, v)))
    }

    func setToggle(_ on: Bool) {
        draft.toggle = on ? 1 : 0
    }

    func revertDraft() {
        draft = storedMapping.normalized()
    }

    // MARK: 写入

    func apply() async {
        if sapJoyController && connected {
            guard !sapJoyConfigBusy else { return }
            sapJoyConfigBusy = true
            defer { finishSAPJoyOperation() }
            await applySAPJoyMapping(reset: false)
            return
        }
        guard let session, connected else {
            // 演示模式：只走界面，不碰硬件，但动画照常给
            mappings[selected] = draft.normalized()
            writePulse += 1
            toast(L10n.shared.f("Demo key", PadKey.label(selected)))
            return
        }
        guard configLoaded else {
            toast(L10n.shared.t("Read config before writing"))
            return
        }
        let kid = selected
        let payload = draft.normalized().payload()
        let f = await session.request(cmd: GSCmd.keyMapping.rawValue,
                                      action: GSAction.write.rawValue,
                                      payload: payload, timeout: 1.0)
        guard let f, let m = KeyMapping.decode(f.payload) else {
            toast(L10n.shared.t("Write timeout").replacingOccurrences(of: "%@", with: ""))
            return
        }
        var copy = m
        copy.keyID = kid
        mappings[kid] = copy.normalized()
        draft = copy.normalized()
        writePulse += 1
        toast(L10n.shared.f("Wrote key", PadKey.label(kid), copy.summary))
    }

    func resetCurrent() async {
        if sapJoyController && connected {
            await applySAPJoyMapping(reset: true)
            return
        }
        guard let session, connected else {
            toast(L10n.shared.t("No pad"))
            return
        }
        guard configLoaded else {
            toast(L10n.shared.t("Read config before writing"))
            return
        }
        let kid = selected
        let f = await session.request(cmd: GSCmd.keyMapping.rawValue,
                                      action: GSAction.reset.rawValue,
                                      payload: [kid], timeout: 1.0)
        if let f, let m = KeyMapping.decode(f.payload) {
            var copy = m
            copy.keyID = kid
            mappings[kid] = copy.normalized()
        } else {
            mappings[kid] = .blank(kid)
        }
        draft = (mappings[kid] ?? .blank(kid)).normalized()
        toast(L10n.shared.f("Restored", PadKey.label(kid)))
    }

    private func applySAPJoyMapping(reset: Bool) async {
        guard !reset else {
            toast("T4N Pro 的出厂映射表尚未从这只手柄读出；为避免把按键清空，已取消恢复默认")
            return
        }
        let kid = selected
        guard let device = sapJoySession, let original = sapJoyMappings[kid] else {
            toast("此按键没有可读的机内配置，已取消写入")
            return
        }
        guard original.gamepadKeyCount <= 3,
              original.mappingType == 0 || original.mappingType == 1 else {
            toast("当前映射类型暂不支持安全改写")
            return
        }

        var desired = original.wire
        let entries = draft.normalized().maps.filter { $0.mode != 0 }
        guard entries.count <= 3, entries.allSatisfy({ $0.mode == 1 }) else {
            toast("T4N Pro 当前只支持改映射到手柄按键")
            return
        }
        desired[7] = draft.toggle
        desired[10] = entries.isEmpty ? 0 : 1
        desired[11] = UInt8(entries.count)
        desired.replaceSubrange(12..<16,
                                with: entries.map(\.keyID) + Array(repeating: 0, count: 4 - entries.count))

        guard desired.count == 16 else { return }
        if desired == original.wire {
            toast("配置没有变化")
            return
        }

        let writeAccepted = await device.writeMappingBlock(desired)
        guard let readback = await device.readMapping(key: kid) else {
            if writeAccepted {
                let restored = await restoreSAPJoyBlock(original.wire, key: kid, device: device)
                toast(restored ? "写入后读回超时，已恢复原值且未保存" : "写入后读回超时；请重新读取设备状态")
            } else {
                toast("HID 未确认写入，读回超时；没有执行保存，请重新扫描确认状态")
            }
            return
        }
        guard readback.wire == desired else {
            if !writeAccepted && readback.wire == original.wire {
                toast("HID 未确认写入，机内值保持原样；没有执行保存")
                return
            }
            let restored = await restoreSAPJoyBlock(original.wire, key: kid, device: device)
            toast(restored ? "读回不一致，已恢复原值且未保存" : "读回不一致；恢复状态待重新读取")
            return
        }

        guard await device.saveConfigPage() else {
            let restored = await restoreSAPJoyBlock(original.wire, key: kid, device: device)
            toast(restored ? "保存未确认，已恢复原值" : "保存未确认；请重新读取设备状态")
            return
        }
        guard let persisted = await device.readMapping(key: kid), persisted.wire == desired else {
            let restored = await restoreSAPJoyBlock(original.wire, key: kid, device: device)
            toast(restored ? "保存后校验失败，已恢复原值" : "保存后校验失败；请重新读取设备状态")
            return
        }

        sapJoyMappings[kid] = persisted
        let copy = editorMapping(from: persisted)
        mappings[kid] = copy
        draft = copy
        toast("已写入并保存：\(persisted.summary)")
        writePulse += 1
    }

    private func restoreSAPJoyBlock(_ original: [UInt8], key: UInt8,
                                    device: SAPJoyInfoProbe) async -> Bool {
        _ = await device.writeMappingBlock(original)
        guard let restored = await device.readMapping(key: key), restored.wire == original else { return false }
        guard await device.saveConfigPage() else { return false }
        return await device.readMapping(key: key)?.wire == original
    }

    private func editorMapping(from mapping: SAPJoyKeyMapping) -> KeyMapping {
        let entries = mapping.targetCodes.prefix(Int(mapping.gamepadKeyCount))
            .prefix(3).map { MapEntry(mode: 1, keyID: $0) }
        let padded = Array(entries) + Array(repeating: MapEntry.none, count: max(0, 3 - entries.count))
        return KeyMapping(keyID: mapping.sourceKey, maps: padded, turbo: 0, toggle: mapping.toggle)
    }

    func switchProfile(_ index: Int) async {
        guard index != profile else { return }
        if sapJoyController {
            toast("T4N Pro 配置档切换尚未实现")
            return
        }
        guard let session, connected else {
            profile = index
            toast(L10n.shared.t("Demo profile"))
            return
        }
        guard configLoaded else {
            toast(L10n.shared.t("Read config before writing"))
            return
        }
        let f = await session.request(cmd: GSCmd.profileSwitch.rawValue,
                                      action: GSAction.write.rawValue,
                                      payload: [UInt8(index)], timeout: 1.0)
        guard f != nil else {
            toast(L10n.shared.t("Profile timeout"))
            return
        }
        profile = index
        mappings = [:]
        draft = .blank(selected)
        writePulse += 1
        toast(L10n.shared.f("Switched", index < 4 ? "P\(index + 1)" : "Shift"))
        await loadAllMappings()
        await loadPanelConfigs()
    }

    // MARK: 通道缓存

    private func cachedCombo() -> HIDSession.Combo? {
        let d = UserDefaults.standard
        guard d.object(forKey: "gs.writeMode") != nil, d.object(forKey: "gs.readMode") != nil else { return nil }
        let w = HIDSession.WriteMode(rawValue: d.integer(forKey: "gs.writeMode")) ?? .output
        let r = HIDSession.ReadMode(rawValue: d.integer(forKey: "gs.readMode")) ?? .callback
        return HIDSession.Combo(write: w, read: r)
    }

    private func saveCombo(_ c: HIDSession.Combo) {
        UserDefaults.standard.set(c.write.rawValue, forKey: "gs.writeMode")
        UserDefaults.standard.set(c.read.rawValue, forKey: "gs.readMode")
    }

    // MARK: Toast

    func toast(_ msg: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) { toast = msg }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { self?.toast = nil }
        }
    }

    func clearComboCache() {
        UserDefaults.standard.removeObject(forKey: "gs.writeMode")
        UserDefaults.standard.removeObject(forKey: "gs.readMode")
    }
}
