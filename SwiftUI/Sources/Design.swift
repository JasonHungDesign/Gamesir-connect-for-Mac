import SwiftUI

// MARK: - 色板
//
// 全部取自 GameSir Connect 1.14.5 前端内嵌 CSS 的暗色主题变量（/tmp/driver.css）：
//   --app-bg      linear-gradient(90deg,#2a0a0e,#04051c)
//   --topbar-bg   linear-gradient(135deg,#705f60,#595861)
//   --widget-bg   linear-gradient(135deg,rgba(99,87,88,.3),rgba(75,77,82,.3))
//   --theme-color #e84950    --text-color #e2e2e3   --text-second-color #c9cacc
//   --bottom-item-bg #FFFFFF33   --slider-bg #ffffff29   --devider-color #4b4044

enum P {
    static let accent     = Color(hex: 0xE84950)
    static let accentDeep = Color(hex: 0xC71A2B)
    static let text       = Color(hex: 0xE2E2E3)
    static let text2      = Color(hex: 0xC9CACC)
    static let text3      = Color(hex: 0x8B868A)
    static let divider    = Color(hex: 0x4B4044)

    static let item       = Color.white.opacity(0.20)
    static let itemHover  = Color.white.opacity(0.30)
    static let itemSoft   = Color.white.opacity(0.10)
    static let track      = Color.white.opacity(0.16)
    static let iconBG     = Color.white.opacity(0.15)

    static let bgLeft     = Color(hex: 0x2A0A0E)
    static let bgRight    = Color(hex: 0x04051C)
    static let top1       = Color(hex: 0x705F60)
    static let top2       = Color(hex: 0x595861)

    static var bg: LinearGradient {
        LinearGradient(colors: [bgLeft, bgRight], startPoint: .leading, endPoint: .trailing)
    }
    static var topBar: LinearGradient {
        LinearGradient(colors: [top1, top2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// 卡片：rgba(99,87,88,.3) → rgba(75,77,82,.3)，叠在背景渐变上
    static var card: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x635758).opacity(0.30),
                                Color(hex: 0x4B4D52).opacity(0.30)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// 弹窗/底部条的浅色叠加
    static var sheet: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.06)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - 卡片

struct DCard<Content: View>: View {
    var title: String? = nil
    var icon: String? = nil
    var trailing: AnyView? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(spacing: 7) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(P.text2)
                    }
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(P.text)
                    Spacer(minLength: 0)
                    if let trailing { trailing }
                }
                .padding(.bottom, 12)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(P.card)
        )
    }
}

/// 分组标题：一竖条红杠 + 文字（驱动里叫 “▌ Deadzone ⓘ”）
struct GroupLabel: View {
    let text: String
    var info = false

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1)
                .fill(P.accent)
                .frame(width: 2.5, height: 10)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(P.text)
            if info {
                Image(systemName: "info.circle")
                    .font(.system(size: 9))
                    .foregroundColor(P.text3)
            }
            Spacer(minLength: 0)
        }
    }
}

struct SoftDivider: View {
    var body: some View {
        Rectangle().fill(P.divider.opacity(0.55)).frame(height: 1)
    }
}

// MARK: - 芯片按钮（灯效模式、曲线类型、扳机模式…）

struct Chip: View {
    let title: String
    var selected = false
    var enabled = true
    var wide = false
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: selected ? .medium : .regular))
            .foregroundColor(selected ? .white : (enabled ? P.text2 : P.text3.opacity(0.6)))
            .lineLimit(1)
            .frame(maxWidth: wide ? .infinity : nil)
            .padding(.horizontal, wide ? 6 : 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? P.accent
                          : (hover && enabled ? P.itemHover : P.itemSoft))
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .onHover { hover = $0 }
            .onTapGesture { if enabled { action() } }
    }
}

/// 三等分/多等分的芯片组（驱动 Lights 卡是 3 列 × 2 行）
struct ChipGrid: View {
    let items: [String]
    let selected: Int
    var columns = 3
    var enabled = true
    let onPick: (Int) -> Void

    private var rows: [[Int]] {
        stride(from: 0, to: items.count, by: columns).map { Array($0..<min($0 + columns, items.count)) }
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { i in
                        Chip(title: items[i], selected: i == selected,
                             enabled: enabled, wide: true) { onPick(i) }
                    }
                    if row.count < columns {
                        ForEach(0..<(columns - row.count), id: \.self) { _ in
                            Color.clear.frame(height: 26)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 滑块

/// 驱动里的滑块：细轨 + 红色进度 + 圆形红点
struct DSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double = 1
    var enabled = true
    var onEdit: ((Double) -> Void)? = nil

    var workspaceStyle = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var dragging = false

    private var knob: CGFloat { workspaceStyle ? 10 : 13 }
    private var trackColor: Color { workspaceStyle ? Color(hex: 0x3B5069) : P.track }
    private var progressColor: Color { workspaceStyle ? Color(hex: 0x96B6E2) : P.accent }
    private var thumbColor: Color { workspaceStyle ? Color(hex: 0xE1EDFF) : P.accent }

    var body: some View {
        GeometryReader { geo in
            let usable = max(1, geo.size.width - knob)
            let span = range.upperBound - range.lowerBound
            let frac = span <= 0 ? 0 : min(1, max(0, (value - range.lowerBound) / span))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(height: 4)
                Capsule()
                    .fill(LinearGradient(colors: [progressColor.opacity(0.85), progressColor],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: knob / 2 + usable * CGFloat(frac), height: 4)
                Circle()
                    .fill(thumbColor)
                    .overlay(Circle().stroke(Color.white.opacity(workspaceStyle ? 0 : 0.55), lineWidth: 1))
                    .frame(width: knob, height: knob)
                    .shadow(color: P.accentDeep.opacity(workspaceStyle ? 0 : 0.6), radius: dragging ? 6 : 3)
                    .offset(x: usable * CGFloat(frac))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard enabled, isEnabled else { return }
                        dragging = true
                        let x = min(max(0, v.location.x - knob / 2), usable)
                        var n = range.lowerBound + (x / usable) * span
                        n = (n / step).rounded() * step
                        n = min(max(n, range.lowerBound), range.upperBound)
                        if n != value { value = n; onEdit?(n) }
                    }
                    .onEnded { _ in dragging = false }
            )
            .opacity(enabled ? 1 : 0.45)
        }
        .frame(height: workspaceStyle ? 16 : 22)
    }
}

/// 双头区间滑块（Deadzone 的 Initial / Max）
struct DRange: View {
    @Binding var lo: Double
    @Binding var hi: Double
    var range: ClosedRange<Double>
    var step: Double = 1
    var enabled = true
    var onEdit: ((Double, Double) -> Void)? = nil

    @State private var active: Int = 1   // 0 = lo, 1 = hi

    private let knob: CGFloat = 13

    var body: some View {
        GeometryReader { geo in
            let usable = max(1, geo.size.width - knob)
            let span = range.upperBound - range.lowerBound
            let flo = span <= 0 ? 0 : (lo - range.lowerBound) / span
            let fhi = span <= 0 ? 0 : (hi - range.lowerBound) / span

            ZStack(alignment: .leading) {
                Capsule().fill(P.track).frame(height: 4)
                Capsule()
                    .fill(LinearGradient(colors: [P.accent.opacity(0.55), P.accent],
                                         startPoint: .leading, endPoint: .trailing))
                    // 区间条只覆盖 lo…hi，之前误用 fhi 当宽度导致右端越过 Max 滑块
                    .frame(width: usable * CGFloat(max(0, fhi - flo)) + knob / 2, height: 4)
                    .offset(x: usable * CGFloat(flo))
                ForEach(0..<2, id: \.self) { i in
                    Circle()
                        .fill(P.accent)
                        .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 1))
                        .frame(width: knob, height: knob)
                        .offset(x: usable * CGFloat(i == 0 ? flo : fhi))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard enabled else { return }
                        let x = min(max(0, v.location.x - knob / 2), usable)
                        var n = range.lowerBound + (x / usable) * span
                        n = (n / step).rounded() * step
                        n = min(max(n, range.lowerBound), range.upperBound)
                        // 抓住更近的那个头，拖过界就改抓另一个
                        let dl = abs(n - lo), dh = abs(n - hi)
                        if min(dl, dh) > (span / 6) { active = (n < lo) ? 0 : 1 }
                        else if dl < dh { active = 0 } else { active = 1 }
                        if active == 0 {
                            lo = min(n, hi); onEdit?(lo, hi)
                        } else {
                            hi = max(n, lo); onEdit?(lo, hi)
                        }
                    }
            )
            .opacity(enabled ? 1 : 0.45)
        }
        .frame(height: 22)
    }
}

/// 滑块上方的两个端点小字（Initial / Max）
struct SliderCaption: View {
    var left = "Initial"
    var right = "Max"
    var body: some View {
        HStack {
            Text(left).font(.system(size: 10)).foregroundColor(P.text3)
            Spacer()
            Text(right).font(.system(size: 10)).foregroundColor(P.text3)
        }
    }
}

// MARK: - 开关

struct DToggle: View {
    @Binding var on: Bool
    var enabled = true
    var onEdit: ((Bool) -> Void)? = nil

    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule()
                .fill(on ? P.accent : Color.white.opacity(0.18))
                .frame(width: 38, height: 21)
            Circle()
                .fill(Color.white)
                .frame(width: 17, height: 17)
                .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
                .padding(.horizontal, 2)
        }
        .frame(width: 38, height: 21)
        .opacity(enabled ? 1 : 0.45)
        .contentShape(Rectangle())
        .onTapGesture {
            guard enabled else { return }
            on.toggle()
            onEdit?(on)
        }
    }
}

// MARK: - 下拉

/// 驱动风格：左边标签，右边小胶囊（点开是菜单）
struct DPill: View {
    let title: String
    let options: [String]
    let index: Int
    var enabled = true
    var onPick: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundColor(P.text2)
            Spacer(minLength: 6)
            Menu {
                ForEach(Array(options.enumerated()), id: \.offset) { i, name in
                    Button(name) { onPick(i) }
                }
            } label: {
                Text(options.indices.contains(index) ? options[index] : "—")
                    .font(.system(size: 11))
                    .foregroundColor(P.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .frame(width: 116, height: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(P.item)
            )
            .opacity(enabled ? 1 : 0.45)
            .disabled(!enabled)
        }
        .frame(height: 26)
    }
}

// MARK: - 曲线图（驱动里的方形 Output / Input 图）

struct CurveBox: View {
    var points: [CGPoint] = []      // 归一化 0…1，按 x 升序
    var inputLabel = "Output"
    var size: CGFloat = 130
    var progress: Double? = nil      // 可选：画一个指示点

    var body: some View {
        VStack(spacing: 0) {
            HatchBand(width: size)
            ZStack {
                Rectangle()
                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
                // 对角线参考
                Path { p in
                    p.move(to: CGPoint(x: 0, y: size))
                    p.addLine(to: CGPoint(x: size, y: 0))
                }
                .stroke(Color.white.opacity(0.20), lineWidth: 1)

                if points.count >= 2 {
                    Path { p in
                        for (i, pt) in points.enumerated() {
                            let x = pt.x * size
                            let y = (1 - pt.y) * size
                            if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                            else { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(P.accent, lineWidth: 1.4)
                }
                if let progress {
                    Circle()
                        .fill(P.accent)
                        .frame(width: 5, height: 5)
                        .position(x: progress * size, y: (1 - progress) * size)
                }
            }
            .frame(width: size, height: size)
            HatchBand(width: size)
        }
        .overlay(alignment: .bottom) {
            Text("Input")
                .font(.system(size: 9))
                .foregroundColor(P.text3)
                .offset(y: 13)
        }
        .overlay(alignment: .leading) {
            Text(inputLabel)
                .font(.system(size: 9))
                .foregroundColor(P.text3)
                .rotationEffect(.degrees(-90))
                .fixedSize()
                .offset(x: -13)
        }
    }
}

private struct HatchBand: View {
    let width: CGFloat
    var body: some View {
        ZStack {
            Rectangle().fill(Color.white.opacity(0.05))
            Path { p in
                var x: CGFloat = -8
                while x < width + 8 {
                    p.move(to: CGPoint(x: x, y: 7))
                    p.addLine(to: CGPoint(x: x + 7, y: 0))
                    x += 7
                }
            }
            .stroke(Color.white.opacity(0.30), lineWidth: 1)
        }
        .frame(width: width, height: 7)
    }
}

// MARK: - 扳机仪表弧

struct GaugeArc: View {
    let progress: Double       // 0…1
    var size: CGFloat = 110

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: 0.75 * progress)
                .stroke(P.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(135))
            Text("\(Int((progress * 100).rounded()))%")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(P.text)
        }
        .frame(width: size, height: size)
    }
}

struct TriggerTravelBar: View {
    let value: Double?

    var body: some View {
        GeometryReader { geometry in
            let fraction = min(1, max(0, value ?? 0))
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x34465D))
                Capsule().fill(Color(hex: 0x96B6E2))
                    .frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 4)
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        .accessibilityHidden(true)
    }
}
