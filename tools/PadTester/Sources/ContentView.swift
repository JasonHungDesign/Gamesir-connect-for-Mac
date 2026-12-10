import SwiftUI
import AppKit

enum Palette {
    static let bg = Color(hex: 0x0A111C)
    static let card = Color(hex: 0x111C2C)
    static let stroke = Color(hex: 0x2C3C50)
    static let text = Color(hex: 0xE5EFFF)
    static let text2 = Color(hex: 0x8FA6C4)
    static let text3 = Color(hex: 0x5C7290)
    static let accent = Color(hex: 0x78B5F7)
    static let good = Color(hex: 0x72D6B1)
    static let warn = Color(hex: 0xE2B96A)
    static let bad = Color(hex: 0xE07A7A)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

struct ContentView: View {
    @EnvironmentObject private var hid: HIDEngine
    @EnvironmentObject private var pads: GamepadEngine
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Palette.stroke)
            if hid.needsPermission { permissionBanner }
            HStack(alignment: .top, spacing: 14) {
                sidebar.frame(width: 322)
                detail
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            Divider().overlay(Palette.stroke)
            modeBar
        }
        .background(Palette.bg)
        .foregroundStyle(Palette.text)
        .background(WindowDragArea())
        .onAppear {
            pads.attach(hid)
            hid.requestAccess()
        }
    }

    // MARK: 顶部

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("手柄测试").font(.system(size: 17, weight: .semibold))
                Text("改键后逐一切换模式，确认每个模式都能识别手柄、按键名对得上")
                    .font(.system(size: 11)).foregroundStyle(Palette.text2)
            }
            Spacer()
            pill("HID 接口 \(hid.snapshots.count)", color: hid.snapshots.isEmpty ? Palette.warn : Palette.accent)
            pill("游戏输入 \(pads.pads.count)", color: pads.pads.isEmpty ? Palette.warn : Palette.good)
            if let mode = hid.lastSwitch {
                pill(mode, color: Palette.text2)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield").font(.system(size: 13)).foregroundStyle(Palette.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text("需要在「输入监控」里授权才能读手柄").font(.system(size: 12, weight: .medium))
                Text("系统设置 → 隐私与安全性 → 输入监控 → 勾选「手柄测试」，再回来点重新检测。")
                    .font(.system(size: 10)).foregroundStyle(Palette.text2)
            }
            Spacer()
            OutlinedButton(text: "打开系统设置") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                    NSWorkspace.shared.open(url)
                }
            }
            BoxButton(text: "重新检测") { hid.recheck() }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Palette.warn.opacity(0.10))
        .overlay(Rectangle().frame(height: 1).foregroundStyle(Palette.warn.opacity(0.25)), alignment: .bottom)
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.35)))
    }

    // MARK: 左栏

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("当前 HID 接口")
                if hid.snapshots.isEmpty {
                    emptyCard("没有检测到手柄接口",
                              detail: "用 USB 线连接，并在手柄上切换到 Xbox 模式。蓝牙私有模式（3537:100F）不会出现在这里，属预期。")
                } else {
                    ForEach(hid.snapshots) { snap in
                        deviceCard(snap, selected: snap.id == hid.selectedID)
                            .onTapGesture { hid.selectedID = snap.id }
                    }
                }
                sectionTitle("身份对照（实测）").padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(IdentityCatalog.all) { identity in
                        let online = hid.snapshots.contains { $0.vid == identity.vid && $0.pid == identity.pid }
                        HStack(spacing: 8) {
                            Circle()
                                .fill(online ? Palette.accent : (identity.testable ? Palette.good.opacity(0.55) : Palette.text3))
                                .frame(width: 6, height: 6)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(identity.mode).font(.system(size: 11, weight: .medium))
                                Text(identity.note).font(.system(size: 10)).foregroundStyle(Palette.text3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            if online {
                                Text("在线").font(.system(size: 9, weight: .medium)).foregroundStyle(Palette.accent)
                            }
                            Text(identity.hexID).font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Palette.text2)
                        }
                        .padding(.vertical, 7).padding(.horizontal, 10)
                        if identity.id != IdentityCatalog.all.last?.id {
                            Divider().overlay(Palette.stroke.opacity(0.6))
                        }
                    }
                }
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.stroke))
            }
            .padding(.bottom, 6)
        }
        .scrollIndicators(.hidden)
    }

    private func deviceCard(_ snap: PadSnapshot, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(snap.modeName).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 2)
                Text(String(format: "%04X:%04X", snap.vid, snap.pid))
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.text2)
            }
            Text("\(snap.product) · \(snap.transport)")
                .font(.system(size: 10)).foregroundStyle(Palette.text3).lineLimit(1)
            HStack(spacing: 6) {
                tag(snap.identity?.configurable == true ? "可改键" : "只读输入",
                    color: snap.identity?.configurable == true ? Palette.good : Palette.text2)
                tag("\(snap.rate) Hz", color: Palette.accent)
                tag(String(format: "r0x%02X", snap.reportID), color: Palette.text2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Palette.accent.opacity(0.10) : Palette.card,
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(selected ? Palette.accent.opacity(0.55) : Palette.stroke))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 9, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text2)
    }

    private func emptyCard(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium))
            Text(detail).font(.system(size: 10)).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.stroke))
    }

    // MARK: 右栏

    private var detail: some View {
        VStack(spacing: 12) {
            if let snap = hid.selectedSnapshot {
                deviceHeader(snap)
                responseCard(snap).frame(height: 322)
                HStack(alignment: .top, spacing: 12) {
                    reportCard(snap).frame(width: 300)
                    eventCard
                }
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "gamecontroller").font(.system(size: 34)).foregroundStyle(Palette.text3)
                    Text("等待手柄").font(.system(size: 14, weight: .medium))
                    Text("USB 线连接 + 手柄切到 Xbox 模式后这里会显示接口明细")
                        .font(.system(size: 11)).foregroundStyle(Palette.text2)
                }
                Spacer()
            }
        }
    }

    private func deviceHeader(_ snap: PadSnapshot) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(snap.modeName).font(.system(size: 14, weight: .semibold))
                Text(String(format: "%04X:%04X · %@ · 描述符 %d 字节 · 累计 %d 帧",
                            snap.vid, snap.pid, snap.transport, snap.descriptorLength, snap.frames))
                    .font(.system(size: 10)).foregroundStyle(Palette.text3)
            }
            Spacer()
            pill(snap.identity?.configurable == true ? "SAPJoy 配置通道可用" : "无配置通道",
                 color: snap.identity?.configurable == true ? Palette.good : Palette.warn)
            pill(activeSample?.source ?? "无按键输入",
                 color: activeSample == nil ? Palette.warn : Palette.good)
        }
        .padding(12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.stroke))
    }

    private func reportCard(_ snap: PadSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("原始报表").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text2)
                Spacer()
                Text(String(format: "0x%02X · %dB · %dHz", snap.reportID, snap.reportLength, snap.rate))
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.text3)
                    .lineLimit(1).fixedSize()
            }
            if snap.latest.isEmpty {
                Text("还没有收到输入报表").font(.system(size: 11)).foregroundStyle(Palette.text3)
                Spacer(minLength: 0)
            } else {
                if snap.latest.count <= 16 {
                    hexText(snap)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView {
                        hexText(snap)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 104)
                    .scrollIndicators(.hidden)
                }
                HStack(spacing: 5) {
                    Text("状态帧前 14 字节 · 高亮 = 与空闲帧不同").font(.system(size: 9)).foregroundStyle(Palette.text3)
                    Spacer()
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.stroke))
    }
    private func hexText(_ snap: PadSnapshot) -> Text {
        var result = Text("")
        for (index, byte) in snap.latest.enumerated() {
            let piece = String(format: "%02X ", byte)
            if snap.changed.contains(index) {
                result = result + Text(piece).foregroundColor(Palette.accent).bold()
            } else {
                result = result + Text(piece).foregroundColor(Palette.text3)
            }
            if (index + 1) % 16 == 0 && index + 1 < snap.latest.count {
                result = result + Text("\n")
            }
        }
        return result
    }

    private func responseCard(_ snap: PadSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("按键响应").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text2)
                Spacer()
                if activeSample == nil {
                    Text("没有可用按键源").font(.system(size: 10)).foregroundStyle(Palette.warn)
                }
            }
            HStack(alignment: .center, spacing: 18) {
                Spacer(minLength: 0)
                ResponsePad(sample: activeSample)
                    .frame(width: 430, height: 258)
                readoutPanel
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            if activeSample == nil {
                Text(snap.identity?.configurable == true
                     ? "这条接口既没有可解码的按键帧，也没有被系统注册成手柄，只能用原始字节判断。"
                     : "HID 接口在，但既没有按键帧也没被注册成手柄；切到 DS4 / Switch 模式才能看到按键。")
                    .font(.system(size: 10)).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            chips
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.stroke))
    }

    /// 摇杆与扳机的数值读数，改键后对轴/行程一目了然。
    private var readoutPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("摇杆").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.text3)
            axisBar("LX", Double(activeSample?.left.x ?? 0), symmetric: true)
            axisBar("LY", Double(activeSample?.left.y ?? 0), symmetric: true)
            axisBar("RX", Double(activeSample?.right.x ?? 0), symmetric: true)
            axisBar("RY", Double(activeSample?.right.y ?? 0), symmetric: true)
            Text("扳机").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.text3)
                .padding(.top, 3)
            axisBar("LT", activeSample?.lt ?? 0, symmetric: false)
            axisBar("RT", activeSample?.rt ?? 0, symmetric: false)
        }
        .frame(width: 168)
    }

    private func axisBar(_ label: String, _ value: Double, symmetric: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 9, design: .monospaced)).foregroundStyle(Palette.text3)
                Spacer(minLength: 0)
                Text(value == 0 ? "0.00" : String(format: "%+.2f", value))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(abs(value) > 0.02 ? Palette.accent : Palette.text3)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.bg)
                    if symmetric {
                        let center = geo.size.width / 2
                        let width = min(center, CGFloat(abs(value)) * center)
                        Capsule().fill(Palette.accent.opacity(0.85))
                            .frame(width: width)
                            .offset(x: value >= 0 ? center : center - width)
                    } else {
                        Capsule().fill(Palette.accent.opacity(0.85))
                            .frame(width: max(0, min(1, CGFloat(value))) * geo.size.width)
                    }
                }
            }
            .frame(height: 4)
        }
    }

    /// 按键源：SAPJoy 状态帧解出来的优先（有线 Xbox 只有这条），否则退回 GameController。
    private var activeSample: PadSample? {
        hid.sample ?? pads.sample
    }

    @ViewBuilder
    private var chips: some View {
        HStack(spacing: 5) {
            if let sample = activeSample {
                let items = chipItems(sample)
                if items.isEmpty {
                    Text("等待按键…").font(.system(size: 10)).foregroundStyle(Palette.text3)
                } else {
                    ForEach(items, id: \.self) { item in
                        Text(item)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.bg)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Palette.accent, in: Capsule())
                    }
                }
            } else {
                Text("无按键源").font(.system(size: 10)).foregroundStyle(Palette.text3)
            }
            Spacer(minLength: 0)
        }
    }

    private func chipItems(_ sample: PadSample) -> [String] {
        var items = sample.pressed.sorted().map { PadSample.label($0) }
        if sample.lt > 0.05 { items.append(String(format: "LT %.0f%%", sample.lt * 100)) }
        if sample.rt > 0.05 { items.append(String(format: "RT %.0f%%", sample.rt * 100)) }
        return items
    }


    private var eventCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("事件日志").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text2)
                Spacer()
                Button(copied ? "已复制" : "复制记录") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(hid.textReport(), forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
                }
                .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Palette.accent)
                Button("清空") { hid.clearEvents() }
                    .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Palette.text3)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(hid.events.suffix(60).reversed()) { event in
                        HStack(spacing: 8) {
                            Text(time(event.time)).font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.text3)
                            Text(event.mode).font(.system(size: 10)).foregroundStyle(Palette.text2).lineLimit(1)
                            Text(event.text).font(.system(size: 10)).foregroundStyle(Palette.text)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(12).frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.stroke))
    }

    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    // MARK: 底部模式记录

    private var modeBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("模式验证").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text2)
            if hid.modes.isEmpty {
                Text("每切换一次模式，这里自动记一行；按过的键会累加，方便对比改键结果")
                    .font(.system(size: 10)).foregroundStyle(Palette.text3)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(hid.modes) { record in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(record.mode).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                                Text(record.identity).font(.system(size: 9, design: .monospaced)).foregroundStyle(Palette.text3)
                                Text(record.buttons.isEmpty ? "尚未按键" : record.buttons.sorted().joined(separator: " "))
                                    .font(.system(size: 9)).foregroundStyle(record.buttons.isEmpty ? Palette.text3 : Palette.good)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.stroke))
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            Spacer(minLength: 0)
            if !hid.modes.isEmpty {
                Button("清空记录") { hid.clearModes() }
                    .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Palette.text3)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

/// 无标题栏时让窗口可以拖动。
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.isMovableByWindowBackground = true
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}


struct OutlinedButton: View {
    let text: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .overlay(Capsule().strokeBorder(Palette.stroke))
        }
        .buttonStyle(.plain)
    }
}

struct BoxButton: View {
    let text: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.bg)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Palette.accent, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
