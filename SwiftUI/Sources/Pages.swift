import SwiftUI

// 整数 → 滑块绑定
func intBinding(_ get: @escaping () -> Int, _ set: @escaping (Int) -> Void) -> Binding<Double> {
    Binding(get: { Double(get()) }, set: { set(Int($0.rounded())) })
}

/// 有下钻箭头的卡片标题（驱动里 Sticks 卡右上角那个 ›）
func cardChevron(_ action: @escaping () -> Void) -> AnyView {
    AnyView(
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(P.text2)
            .frame(width: 18, height: 18)
            .background(Circle().fill(Color.white.opacity(0.12)))
            .contentShape(Circle())
            .onTapGesture(perform: action)
    )
}

// MARK: - 子页面骨架：左参数卡 + 右舞台

struct SubLayout<L: View, R: View>: View {
    @ViewBuilder var left: () -> L
    @ViewBuilder var right: () -> R

    var body: some View {
        HStack(spacing: 8) {
            left()
                .frame(width: 300)
                .frame(maxHeight: .infinity, alignment: .top)

            right()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(10)
    }
}

// MARK: - 总览

struct DashboardPage: View {
    @EnvironmentObject var model: AppModel
    let onNavigate: (Page) -> Void

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 8
            let side = max(226, geo.size.width * 0.262)
            let h1 = (geo.size.height - gap) * 0.50
            let h2 = geo.size.height - gap - h1

            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    Group {
                        if model.usesT4NProLayout { nativeShortcut(.lights) } else { lightsCard }
                    }
                        .frame(width: side, height: h1)
                    stage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Group {
                        if model.usesT4NProLayout { nativeShortcut(.motion) } else { motionCard }
                    }
                        .frame(width: side, height: h1)
                }
                HStack(spacing: gap) {
                    Group {
                        if model.usesT4NProLayout { nativeShortcut(.triggers) } else { triggersCard }
                    }
                        .frame(width: side, height: h2)
                    Group {
                        if model.usesT4NProLayout {
                            HStack(spacing: gap) { nativeShortcut(.sticks); nativeShortcut(.vibrations) }
                        } else {
                            sticksCard
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    buttonsCard
                        .frame(width: side, height: h2)
                }
            }
            .padding(10)
        }
    }

    private func nativeShortcut(_ page: Page) -> some View {
        Button { onNavigate(page) } label: {
            VStack(spacing: 11) {
                Image(systemName: page.icon).font(.system(size: 24, weight: .medium))
                Text(page.title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(P.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(P.card, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 舞台

    private var stage: some View {
        VStack(spacing: 0) {
            PadStage(title: model.info?.model.isEmpty == false ? model.info!.model.uppercased() : "GAMESIR CONNECT",
                     subtitle: model.connected ? (model.info?.transport == "Bluetooth" ? "BLE" : "USB") : nil,
                     scaleLimit: 0.78, realistic: model.usesT4NProLayout)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 8)
    }

    private var lightsCard: some View {
        DCard(title: L10n.shared.t("Lights"), icon: "lightbulb.fill") {
            VStack(alignment: .leading, spacing: 10) {
                GroupLabel(text: L10n.shared.t("Animations"))
                ChipGrid(items: LightConfig.modeNames,
                         selected: Int(model.light.mode),
                         columns: 3,
                         enabled: true) { i in
                    model.light.mode = UInt8(i)
                    model.writeLight()
                }
            }
        }
    }

    private var triggersCard: some View {
        DCard(title: L10n.shared.t("TriggersText"), icon: "chart.bar.fill",
              trailing: cardChevron { onNavigate(.triggers) }) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0..<2, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(i == 0 ? "LT" : "RT")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundColor(P.text2)
                                .frame(width: 20, height: 13)
                                .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.16)))
                            GroupLabel(text: L10n.shared.t("Deadzone"), info: true)
                        }
                        SliderCaption()
                        DSlider(value: intBinding({ model.triggers[i].pressPoint },
                                                  { model.triggers[i].pressPoint = $0 }),
                                range: 0...255, step: 1,
                                onEdit: { _ in model.writeTrigger(i) })
                        HStack(spacing: 4) {
                            Text(L10n.shared.t("Hair Trigger"))
                                .font(.system(size: 10.5))
                                .foregroundColor(P.text3)
                            Spacer(minLength: 0)
                            Text(TriggerConfig.quickNames[Int(model.triggers[i].quickMode)])
                                .font(.system(size: 10.5))
                                .foregroundColor(P.text2)
                        }
                    }
                }
            }
        }
    }

    private var sticksCard: some View {
        DCard(title: L10n.shared.t("SticksText"), icon: "circle.dotted",
              trailing: cardChevron { onNavigate(.sticks) }) {
            HStack(alignment: .top, spacing: 18) {
                ForEach(0..<2, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        GroupLabel(text: L10n.shared.t("Deadzone"), info: true)
                        SliderCaption()
                        DRange(lo: intBinding({ model.sticks[i].deadzone },
                                              { model.sticks[i].deadzone = $0 }),
                               hi: intBinding({ model.sticks[i].sideDeadzone },
                                              { model.sticks[i].sideDeadzone = $0 }),
                               range: 0...Double(max(100, model.sticks[i].sideDeadzone * 2)),
                               onEdit: { _, _ in model.writeStick(i) })
                        GroupLabel(text: L10n.shared.t("AntiDeadzone"), info: true)
                        SliderCaption()
                        DRange(lo: intBinding({ model.sticks[i].antiDeadzone },
                                              { model.sticks[i].antiDeadzone = $0 }),
                               hi: intBinding({ model.sticks[i].antiSideDeadzone },
                                              { model.sticks[i].antiSideDeadzone = $0 }),
                               range: 0...Double(max(100, model.sticks[i].antiSideDeadzone * 2)),
                               onEdit: { _, _ in model.writeStick(i) })
                        CurveBox(points: model.sticks[i].normalized, size: 54)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var motionCard: some View {
        DCard(title: L10n.shared.t("Motion"), icon: "cube.fill",
              trailing: cardChevron { onNavigate(.motion) }) {
            VStack(alignment: .leading, spacing: 9) {
                DPill(title: L10n.shared.t("MotionMode"), options: MotionConfig.modes,
                      index: model.motion.imuType) { i in
                    model.motion.imuType = i
                    model.writeMotion()
                }
                DPill(title: L10n.shared.t("Orientation"), options: ["Yaw", "Roll", "Pitch"].map { L10n.shared.t($0) },
                      index: model.motion.axis) { i in
                    model.motion.axis = i
                    model.writeMotion()
                }
                DPill(title: L10n.shared.t("Activatebehavior"), options: MotionConfig.openWays,
                      index: model.motion.openWay) { i in
                    model.motion.openWay = i
                    model.writeMotion()
                }
                GroupLabel(text: L10n.shared.t("Deadzone"), info: true)
                SliderCaption()
                DSlider(value: intBinding({ model.motion.deadzone },
                                          { model.motion.deadzone = $0 }),
                        range: 0...Double(max(100, model.motion.sideDeadzone * 2)),
                        onEdit: { _ in model.writeMotion() })
            }
        }
    }

    private var buttonsCard: some View {
        DCard(title: L10n.shared.t("MappingsText"), icon: "circle.grid.cross.fill",
              trailing: cardChevron { onNavigate(.buttons) }) {
            VStack(spacing: 8) {
                ForEach(model.usesT4NProLayout ? PadArt.t4nProBackKeys : PadArt.legacyBackKeys, id: \.self) { id in
                    HStack(spacing: 6) {
                        Text(PadArt.backKeyLabel(id, t4nPro: model.usesT4NProLayout))
                            .font(.system(size: 10.5))
                            .foregroundColor(P.text2)
                            .frame(width: 30, height: 22)
                            .background(Circle().fill(Color.white.opacity(0.13)))
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(P.accent)
                        Spacer(minLength: 0)
                        Text(mappingTarget(id))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(model.isModified(id) ? .white : P.text3)
                            .lineLimit(1)
                            .frame(minWidth: 34)
                            .frame(height: 22)
                            .padding(.horizontal, 6)
                            .background(
                                Capsule().fill(model.isModified(id)
                                               ? P.accent : Color.white.opacity(0.10))
                            )
                    }
                }
            }
        }
    }

    private func mappingTarget(_ id: UInt8) -> String {
        guard let m = model.mappings[id], model.isModified(id) else { return L10n.shared.t("Original") }
        let parts = m.maps.compactMap { e -> String? in
            guard e.mode != 0 else { return nil }
            return e.mode == 4 ? "Shift" : PadKey.label(e.keyID)
        }
        return parts.isEmpty ? "原样" : parts.joined(separator: "+")
    }
}

// MARK: - Buttons（按键映射）

struct ButtonsPage: View {
    @Environment(\.controllerArtwork) private var artwork
    @EnvironmentObject var model: AppModel
    @State private var angle: PhotoPadArt.Angle = .front
    @State private var showDetails = false

    private var photoAngle: PhotoPadArt.Angle {
        angle == .front && !visibleKeys(on: .front).contains(model.selected)
            && visibleKeys(on: .oblique).contains(model.selected) ? .oblique : angle
    }

    private func visibleKeys(on angle: PhotoPadArt.Angle) -> Set<UInt8> {
        Set(artwork.scene(angle)?.parts.map(\.id) ?? [])
    }

    private var modifiedIDs: Set<UInt8> {
        var s = Set<UInt8>()
        for key in PadKey.all where model.isModified(key.id) { s.insert(key.id) }
        return s
    }

    var body: some View {
        if model.usesT4NProLayout { workspace } else { legacy }
    }

    private var workspace: some View {
        SuperNovaWorkspace {
            SuperNovaStage { width, height in
                SuperNovaPhoto(angle: photoAngle, active: [model.selected],
                               onSelect: { model.select($0) })
                    .frame(width: width, height: height)
            }
            .overlay(alignment: .bottom) { anglePicker }
        } controls: {
            HStack(spacing: 20) {
                Text("按键映射").font(.system(size: 14, weight: .semibold))
                keyPicker
                Divider().frame(height: 34)
                Text("映射到").foregroundStyle(P.text2)
                MapPicker(entry: model.draft.maps[0], allowShift: !model.sapJoyController) { entry in
                    model.setTarget(slot: 0, mode: entry.mode, keyID: entry.keyID)
                }
                .disabled(!model.canEditSelected || model.sapJoyConfigBusy)
                Button("更多") { showDetails.toggle() }
                    .popover(isPresented: $showDetails) {
                        ScrollView { editorCard }.frame(width: 330, height: 335)
                    }
                SuperNovaApply(enabled: model.isDirty && model.canEditSelected && !model.sapJoyConfigBusy) {
                    Task { await model.apply() }
                }
            }
            .font(.system(size: 12))
        }
        .onAppear {
            if PadArt.t4nProBackKeys.contains(model.selected) { angle = .rear }
        }
    }

    private var keyPicker: some View {
        let front = visibleKeys(on: .front).union(visibleKeys(on: .oblique))
        let back = Set(PadArt.t4nProBackKeys)
        return WorkspaceKeyPicker(selected: model.selected,
            front: PadKey.all.map(\.id).filter(front.contains),
            back: PadKey.all.map(\.id).filter(back.contains)) { key, view in
                model.select(key)
                angle = view
            }
    }

    private var anglePicker: some View {
        SuperNovaAnglePicker(selection: $angle)
        .onChange(of: angle) { value in
            var keys = visibleKeys(on: value)
            if value == .front { keys.formUnion(visibleKeys(on: .oblique)) }
            if !keys.contains(model.selected) { model.select(value == .rear ? 36 : 1) }
        }
    }

    private var legacy: some View {
        SubLayout {
            editorCard
        } right: {
            PadMapPad(selected: model.selected,
                      modified: modifiedIDs,
                      t4nPro: model.usesT4NProLayout,
                      onSelect: { model.select($0) })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(P.accent).frame(width: 2.5, height: 12)
                Text(L10n.shared.t("MappingsText"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(P.text)
                Spacer(minLength: 0)
                Text(model.tagText)
                    .font(.system(size: 9.5))
                    .foregroundColor(model.isDirty ? .white : P.text3)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule().fill(model.isDirty ? P.accent : Color.white.opacity(0.12))
                    )
            }
            .padding(.bottom, 14)

            // 当前键
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.selectedKey.map { PadArt.backKeyLabel($0.id, t4nPro: model.usesT4NProLayout) } ?? "—")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.selectedKey?.group ?? "")
                        .font(.system(size: 10))
                        .foregroundColor(P.text3)
                    Text(model.selectedKey.map { PadKey.detail($0.id) } ?? "")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(P.text3)
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 14)

            GroupLabel(text: L10n.shared.t("Mapping"))
                .padding(.bottom, 8)

            VStack(spacing: 7) {
                let shown = max(1, model.draft.liveCount)
                ForEach(0..<shown, id: \.self) { i in
                    HStack(spacing: 6) {
                        MapPicker(entry: model.draft.maps[i], allowShift: !model.sapJoyController) { entry in
                            model.setTarget(slot: i, mode: entry.mode, keyID: entry.keyID)
                        }
                        if shown > 1 {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(P.text3)
                                .frame(width: 26, height: 26)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.10)))
                                .contentShape(Rectangle())
                                .onTapGesture { model.removeSlot(i) }
                        }
                    }
                }
                if shown < 3 {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 8, weight: .bold))
                        Text(L10n.shared.t("Add combo"))
                            .font(.system(size: 10.5))
                    }
                    .foregroundColor(P.text2)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22),
                                          style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { model.addSlot() }
                }
            }
            .padding(.bottom, 16)

            if !model.sapJoyController {
                GroupLabel(text: L10n.shared.t("TurboAutoClick"))
                    .padding(.bottom, 6)
                HStack(spacing: 8) {
                    DSlider(value: intBinding({ Int(model.draft.turbo) },
                                              { model.setTurbo($0) }),
                            range: 0...30, step: 1)
                    Text(model.draft.turbo == 0 ? L10n.shared.t("Off") : "×\(model.draft.turbo)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(P.text2)
                        .frame(width: 30, alignment: .trailing)
                }
                .padding(.bottom, 14)

                GroupLabel(text: L10n.shared.t("Trigger Mode"))
                    .padding(.bottom, 6)
                HStack(spacing: 8) {
                    Text(model.draft.toggle == 0 ? L10n.shared.t("Hold") : L10n.shared.t("Toggle"))
                        .font(.system(size: 11))
                        .foregroundColor(P.text2)
                    Spacer(minLength: 0)
                    DToggle(on: Binding(get: { model.draft.toggle != 0 },
                                        set: { model.setToggle($0) }))
                }
                .padding(.bottom, 18)
            }

            HStack(spacing: 8) {
                PrimaryButton(title: model.connected
                              ? (model.isDirty ? L10n.shared.t("Apply") : L10n.shared.t("Up to date"))
                              : L10n.shared.t("Demo mode"),
                              enabled: model.isDirty && model.canEditSelected && !model.sapJoyConfigBusy) {
                    Task { await model.apply() }
                }
                GhostDarkButton(title: L10n.shared.t("RestoreToDefault")) {
                    Task { await model.resetCurrent() }
                }
                .disabled(!model.canEditSelected || model.sapJoyController)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(P.card))
    }
}

// MARK: 映射目标选择

struct MapPicker: View {
    let entry: MapEntry
    var targetIDs: [UInt8] = PadKey.all.map(\.id)
    var allowShift = true
    let onPick: (MapEntry) -> Void

    private var options: [MapEntry] {
        var o: [MapEntry] = [MapEntry(mode: 0, keyID: 0)]
        for id in targetIDs { o.append(MapEntry(mode: 1, keyID: id)) }
        if allowShift { o.append(MapEntry(mode: 4, keyID: 0)) }
        return o
    }

    private var name: String {
        switch entry.mode {
        case 0: return L10n.shared.t("As-is")
        case 1: return PadKey.label(entry.keyID)
        case 4: return L10n.shared.t("Shift slot")
        default: return "mode\(entry.mode):\(entry.keyID)"
        }
    }

    var body: some View {
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, e in
                Button {
                    onPick(e)
                } label: {
                    Text(label(for: e))
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(name)
                    .font(.system(size: 11))
                    .foregroundColor(entry.mode == 0 ? P.text2 : .white)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundColor(P.text3)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.14)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func label(for e: MapEntry) -> String {
        switch e.mode {
        case 0: return L10n.shared.t("As-is")
        case 1: return "\(PadKey.label(e.keyID)) · \(PadKey.byID[e.keyID]?.name ?? "")"
        case 4: return L10n.shared.t("Shift slot tip")
        default: return "mode\(e.mode):\(e.keyID)"
        }
    }
}

// MARK: 按钮

struct PrimaryButton: View {
    let title: String
    var enabled = true
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(enabled ? .white : P.text3)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(enabled ? (hover ? P.accentDeep : P.accent) : Color.white.opacity(0.10))
            )
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { if enabled { action() } }
    }
}

struct GhostDarkButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Text(title)
            .font(.system(size: 11.5))
            .foregroundColor(hover ? .white : P.text2)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hover ? Color.white.opacity(0.18) : Color.white.opacity(0.10))
            )
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
    }
}

// MARK: - Sticks

struct SticksPage: View {
    @EnvironmentObject var model: AppModel
    @State private var tab = 0

    private var stick: StickConfig { model.sticks[tab] }

    var body: some View {
        SubLayout {
            DCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 5) {
                        Chip(title: L10n.shared.t("LeftStick"), selected: tab == 0, wide: true) { tab = 0 }
                        Chip(title: L10n.shared.t("RightStick"), selected: tab == 1, wide: true) { tab = 1 }
                    }
                    SoftDivider()

                    GroupLabel(text: L10n.shared.t("Deadzone"), info: true)
                    SliderCaption()
                    DRange(lo: intBinding({ model.sticks[tab].deadzone },
                                         { model.sticks[tab].deadzone = $0 }),
                           hi: intBinding({ model.sticks[tab].sideDeadzone },
                                          { model.sticks[tab].sideDeadzone = $0 }),
                           range: 0...Double(max(100, model.sticks[tab].sideDeadzone * 2)),
                           onEdit: { _, _ in model.writeStick(tab) })

                    GroupLabel(text: L10n.shared.t("AntiDeadzone"), info: true)
                    SliderCaption()
                    DRange(lo: intBinding({ model.sticks[tab].antiDeadzone },
                                         { model.sticks[tab].antiDeadzone = $0 }),
                           hi: intBinding({ model.sticks[tab].antiSideDeadzone },
                                          { model.sticks[tab].antiSideDeadzone = $0 }),
                           range: 0...Double(max(100, model.sticks[tab].antiSideDeadzone * 2)),
                           onEdit: { _, _ in model.writeStick(tab) })

                    GroupLabel(text: L10n.shared.t("CurveAdjustment"))
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { i in
                            Chip(title: StickConfig.curveTypes[i],
                                 selected: model.sticks[tab].curveType == i, wide: true) {
                                model.sticks[tab].curveType = i
                                model.writeStick(tab)
                            }
                        }
                    }

                    GroupLabel(text: L10n.shared.t("Curve Rate"))
                    DSlider(value: intBinding({ model.sticks[tab].curveRate },
                                              { model.sticks[tab].curveRate = $0 }),
                            range: 0...255, onEdit: { _ in model.writeStick(tab) })

                    GroupLabel(text: L10n.shared.t("Sensitivity"))
                    DSlider(value: intBinding({ model.sticks[tab].sensitivity },
                                              { model.sticks[tab].sensitivity = $0 }),
                            range: 0...255, onEdit: { _ in model.writeStick(tab) })

                    if !model.configLoaded {
                        Text(L10n.shared.t("No stick data"))
                            .font(.system(size: 10))
                            .foregroundColor(P.text3)
                            .padding(.top, 4)
                    }
                }
            }
        } right: {
            HStack(spacing: 26) {
                CurveBox(points: stick.normalized, size: 170)
                VStack(spacing: 8) {
                    Circle()
                        .stroke(Color.white.opacity(0.25), lineWidth: 1)
                        .frame(width: 88, height: 88)
                        .overlay(
                            Circle()
                                .fill(P.accent)
                                .frame(width: 9, height: 9)
                        )
                    Text(L10n.shared.t(tab == 0 ? "LeftStick" : "RightStick"))
                        .font(.system(size: 10.5))
                        .foregroundColor(P.text3)
                }
                PadStage(scaleLimit: 0.78)
                    .frame(maxWidth: 320)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Triggers

struct TriggersPage: View {
    @EnvironmentObject var model: AppModel
    @State private var tab = 0

    private var trig: TriggerConfig { model.triggers[tab] }

    var body: some View {
        SubLayout {
            DCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 5) {
                        Chip(title: "LT", selected: tab == 0, wide: true) { tab = 0 }
                        Chip(title: "RT", selected: tab == 1, wide: true) { tab = 1 }
                    }
                    SoftDivider()

                    GroupLabel(text: L10n.shared.t("Deadzone"), info: true)
                    SliderCaption()
                    DSlider(value: intBinding({ model.triggers[tab].pressPoint },
                                              { model.triggers[tab].pressPoint = $0 }),
                            range: 0...255, onEdit: { _ in model.writeTrigger(tab) })

                    GroupLabel(text: L10n.shared.t("AntiDeadzone"), info: true)
                    SliderCaption()
                    DSlider(value: intBinding({ model.triggers[tab].releasePoint },
                                              { model.triggers[tab].releasePoint = $0 }),
                            range: 0...255, onEdit: { _ in model.writeTrigger(tab) })

                    GroupLabel(text: L10n.shared.t("HairTriggerMode"))
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { i in
                            Chip(title: TriggerConfig.quickNames[i],
                                 selected: model.triggers[tab].quickMode == i, wide: true) {
                                model.triggers[tab].quickMode = i
                                model.writeTrigger(tab)
                            }
                        }
                    }

                    GroupLabel(text: L10n.shared.t("CurveAdjustment"))
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { i in
                            Chip(title: "\(i + 1)",
                                 selected: model.triggers[tab].curveType == i, wide: true) {
                                model.triggers[tab].curveType = i
                                model.writeTrigger(tab)
                            }
                        }
                    }

                    GroupLabel(text: L10n.shared.t("Curve Rate"))
                    DSlider(value: intBinding({ model.triggers[tab].curveRate },
                                              { model.triggers[tab].curveRate = $0 }),
                            range: 0...255, onEdit: { _ in model.writeTrigger(tab) })

                    if !model.configLoaded {
                        Text(L10n.shared.t("No trigger data"))
                            .font(.system(size: 10))
                            .foregroundColor(P.text3)
                    }
                }
            }
        } right: {
            HStack(spacing: 28) {
                CurveBox(points: trig.normalized, size: 170)
                GaugeArc(progress: Double(trig.pressPoint) / 255, size: 120)
                PadStage(scaleLimit: 0.78)
                    .frame(maxWidth: 320)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Motion

struct MotionPage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        SubLayout {
            DCard {
                VStack(alignment: .leading, spacing: 11) {
                    DPill(title: L10n.shared.t("MotionMode"), options: MotionConfig.modes,
                          index: model.motion.imuType) { i in
                        model.motion.imuType = i
                        model.writeMotion()
                    }
                    DPill(title: L10n.shared.t("Orientation"), options: ["Yaw", "Roll", "Pitch"].map { L10n.shared.t($0) },
                          index: model.motion.axis) { i in
                        model.motion.axis = i
                        model.writeMotion()
                    }
                    DPill(title: L10n.shared.t("Activatebehavior"), options: MotionConfig.openWays,
                          index: model.motion.openWay) { i in
                        model.motion.openWay = i
                        model.writeMotion()
                    }
                    DPill(title: L10n.shared.t("Output"), options: ["RightStick", "LeftStick", "Mouse"].map { L10n.shared.t($0) },
                          index: model.motion.rocker) { i in
                        model.motion.rocker = i
                        model.writeMotion()
                    }
                    SoftDivider()
                    GroupLabel(text: L10n.shared.t("Cross"), info: true)
                    SliderCaption()
                    DSlider(value: intBinding({ model.motion.overlayRegion },
                                              { model.motion.overlayRegion = $0 }),
                            range: 0...255, onEdit: { _ in model.writeMotion() })
                    GroupLabel(text: L10n.shared.t("Deadzone"), info: true)
                    SliderCaption()
                    DSlider(value: intBinding({ model.motion.deadzone },
                                              { model.motion.deadzone = $0 }),
                            range: 0...Double(max(100, model.motion.sideDeadzone * 2)),
                            onEdit: { _ in model.writeMotion() })
                    GroupLabel(text: L10n.shared.t("Sensitivity"))
                    DSlider(value: intBinding({ model.motion.joySens },
                                              { model.motion.joySens = $0 }),
                            range: 0...255, onEdit: { _ in model.writeMotion() })
                    if !model.configLoaded {
                        Text(L10n.shared.t("No motion data"))
                            .font(.system(size: 10))
                            .foregroundColor(P.text3)
                    }
                }
            }
        } right: {
            HStack(spacing: 28) {
                CurveBox(points: model.motion.normalized, size: 170)
                PadStage(scaleLimit: 0.78)
                    .frame(maxWidth: 340)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Vibrations

struct VibrationsPage: View {
    @EnvironmentObject var model: AppModel
    @State private var tryOn = false

    var body: some View {
        SubLayout {
            DCard {
                VStack(alignment: .leading, spacing: 16) {
                    GroupLabel(text: L10n.shared.t("LeftVibrationMotorStrengthText"))
                    HStack(spacing: 8) {
                        DSlider(value: intBinding({ model.vibration.leftGrip },
                                                  { model.vibration.leftGrip = $0 }),
                                range: 0...4, step: 1,
                                onEdit: { _ in model.writeVibration() })
                        Text("\(model.vibration.leftGrip)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(P.text2)
                            .frame(width: 12, alignment: .trailing)
                    }
                    GroupLabel(text: L10n.shared.t("RightVibrationMotorStrengthText"))
                    HStack(spacing: 8) {
                        DSlider(value: intBinding({ model.vibration.rightGrip },
                                                  { model.vibration.rightGrip = $0 }),
                                range: 0...4, step: 1,
                                onEdit: { _ in model.writeVibration() })
                        Text("\(model.vibration.rightGrip)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(P.text2)
                            .frame(width: 12, alignment: .trailing)
                    }
                    SoftDivider()
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.shared.t("GripMotorsText"))
                                .font(.system(size: 11.5))
                                .foregroundColor(P.text)
                            Text(L10n.shared.t("Vibe tip"))
                                .font(.system(size: 9.5))
                                .foregroundColor(P.text3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        DToggle(on: $tryOn) { on in
                            if on {
                                model.testVibration()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { tryOn = false }
                            }
                        }
                    }
                    if !model.configLoaded {
                        Text(L10n.shared.t("No vibration data"))
                            .font(.system(size: 10))
                            .foregroundColor(P.text3)
                    }
                }
            }
        } right: {
            ZStack {
                PadStage(scaleLimit: 0.86).frame(maxWidth: 420)
                HStack(spacing: 0) {
                    Spacer()
                    vibeGrip(level: model.vibration.leftGrip)
                    Spacer()
                    Spacer()
                    vibeGrip(level: model.vibration.rightGrip)
                    Spacer()
                }
                .frame(height: 60)
                .offset(y: 96)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func vibeGrip(level: Int) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(P.accent.opacity(level == 0 ? 0.15 : 0.35 + Double(level) * 0.16), lineWidth: 2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(P.accent.opacity(level == 0 ? 0.03 : Double(level) * 0.05))
            )
            .frame(width: 62, height: 62)
    }
}

// MARK: - Lights

struct LightsPage: View {
    @EnvironmentObject var model: AppModel

    private var glow: Color {
        Color(hue: Double(model.light.hue) / 359,
              saturation: Double(model.light.saturation) / 100,
              brightness: max(0.15, Double(model.light.value) / 100))
    }

    var body: some View {
        SubLayout {
            DCard {
                VStack(alignment: .leading, spacing: 14) {
                    GroupLabel(text: L10n.shared.t("Animations"))
                    ChipGrid(items: LightConfig.modeNames,
                             selected: Int(model.light.mode), columns: 3) { i in
                        model.light.mode = UInt8(i)
                        model.writeLight()
                    }
                    SoftDivider()

                    GroupLabel(text: L10n.shared.t("Hue"))
                    DSlider(value: intBinding({ model.light.hue },
                                              { model.light.hue = $0 }),
                            range: 0...359, onEdit: { _ in model.writeLight() })
                    GroupLabel(text: L10n.shared.t("Saturation"))
                    DSlider(value: intBinding({ model.light.saturation },
                                              { model.light.saturation = $0 }),
                            range: 0...100, onEdit: { _ in model.writeLight() })
                    GroupLabel(text: L10n.shared.t("Color"))
                    DSlider(value: intBinding({ model.light.value },
                                              { model.light.value = $0 }),
                            range: 0...100, onEdit: { _ in model.writeLight() })
                    GroupLabel(text: L10n.shared.t("Brightness"))
                    DSlider(value: intBinding({ model.light.brightness },
                                              { model.light.brightness = $0 }),
                            range: 0...100, step: 25,
                            onEdit: { _ in model.writeLight() })
                    GroupLabel(text: L10n.shared.t("Speed"))
                    DSlider(value: intBinding({ model.light.speed },
                                              { model.light.speed = $0 }),
                            range: 0...255, onEdit: { _ in model.writeLight() })

                    SoftDivider()
                    HStack {
                        Text(L10n.shared.t("Color Preview"))
                            .font(.system(size: 10.5))
                            .foregroundColor(P.text3)
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(glow)
                            .frame(width: 44, height: 16)
                    }
                    if !model.configLoaded {
                        Text(L10n.shared.t("No light data"))
                            .font(.system(size: 10))
                            .foregroundColor(P.text3)
                    }
                }
            }
        } right: {
            PadStage(glow: model.light.mode == 0 ? nil : glow, scaleLimit: 0.86)
                .frame(maxWidth: 420, maxHeight: .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct WorkspaceKeyPicker: View {
    let selected: UInt8
    let front: [UInt8]
    let back: [UInt8]
    let select: (UInt8, PhotoPadArt.Angle) -> Void
    @State private var showKeyPicker = false

    var body: some View {
        Button {
            showKeyPicker.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(PadArt.backKeyLabel(selected, t4nPro: true)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up").font(.system(size: 9, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .frame(width: 72, height: 28)
            .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择要调整的按键")
        .accessibilityValue(PadArt.backKeyLabel(selected, t4nPro: true))
        .popover(isPresented: $showKeyPicker, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                keyChoices("正面与肩键", keys: front, view: .front)
                if !back.isEmpty {
                    Divider()
                    keyChoices("背键", keys: back, view: .rear)
                }
            }
            .padding(14)
            .frame(width: 258)
        }
    }

    private func keyChoices(_ title: String, keys: [UInt8], view: PhotoPadArt.Angle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(P.text2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(keys, id: \.self) { key in
                    Button {
                        select(key, view)
                        showKeyPicker = false
                    } label: {
                        Text(PadArt.backKeyLabel(key, t4nPro: true))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 26)
                            .background(.white.opacity(key == selected ? 0.21 : 0.07),
                                        in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(key == selected ? .isSelected : [])
                }
            }
        }
    }
}
