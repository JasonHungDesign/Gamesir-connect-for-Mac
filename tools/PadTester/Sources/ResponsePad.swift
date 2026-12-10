import SwiftUI
import AppKit

/// 手柄图形与热区，沿用主 App `PadArt` 的坐标（封面图 881 × 593 逻辑尺寸）。
enum PadArt {
    static let imageW: CGFloat = 881
    static let imageH: CGFloat = 593
    static let imageOrigin = CGPoint(x: 154, y: 84)
    static let canvasSize = CGSize(width: imageW + imageOrigin.x * 2,
                                   height: imageOrigin.y + imageH + 58)

    struct Spot: Identifiable {
        let id: UInt8
        let bounds: CGRect
        let shape: AnyShape

        init(_ id: UInt8, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, shape: AnyShape) {
            self.id = id
            self.bounds = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
            self.shape = shape
        }
    }

    private static func round(_ id: UInt8, _ x: CGFloat, _ y: CGFloat, _ d: CGFloat) -> Spot {
        Spot(id, x: x, y: y, width: d, height: d, shape: AnyShape(Ellipse()))
    }

    private static func pad(_ id: UInt8, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Spot {
        Spot(id, x: x, y: y, width: w, height: h,
             shape: AnyShape(RoundedRectangle(cornerRadius: 7)))
    }

    private static func pill(_ id: UInt8, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Spot {
        Spot(id, x: x, y: y, width: w, height: h, shape: AnyShape(Capsule()))
    }

    static let spots: [Spot] = [
        Spot(4, x: 214, y: 20, width: 113, height: 38, shape: AnyShape(Shoulder())),
        Spot(7, x: 667, y: 20, width: 113, height: 38, shape: AnyShape(Shoulder(mirrored: true))),

        round(2, 670, 134, 57),
        round(0, 727, 191, 57),
        round(3, 613, 191, 57),
        round(1, 670, 247, 57),
        round(6, 208, 188, 110),
        round(9, 553, 306, 110),

        pad(14, 327, 260, 43, 43),
        pad(12, 284, 306, 43, 43),
        pad(13, 370, 306, 43, 43),
        pad(15, 327, 349, 43, 43),

        round(10, 354, 99, 34),
        pill(45, 386, 153, 53, 25),
        pill(250, 494, 152, 54, 22),
        round(11, 527, 99, 34),
        pill(251, 440, 360, 54, 18)
    ]

    static let backKeys: [UInt8] = [36, 37]

    static var coverImage: NSImage? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "pad_cover", withExtension: "png"),
            URL(fileURLWithPath: "Resources/pad_cover.png"),
            URL(fileURLWithPath: "tools/PadTester/Resources/pad_cover.png")
        ]
        return candidates.compactMap { $0 }.lazy.compactMap { NSImage(contentsOf: $0) }.first
    }

    private struct Shoulder: Shape {
        var mirrored = false

        func path(in rect: CGRect) -> Path {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: rect.minX + (mirrored ? 1 - x : x) * rect.width,
                        y: rect.minY + y * rect.height)
            }
            var path = Path()
            path.move(to: point(0, 0.53))
            path.addQuadCurve(to: point(0.92, 0.02), control: point(0.45, -0.10))
            path.addQuadCurve(to: point(1, 0.23), control: point(0.99, 0.03))
            path.addLine(to: point(1, 0.55))
            path.addQuadCurve(to: point(0, 1), control: point(0.50, 0.68))
            path.closeSubpath()
            return path
        }
    }
}

/// 测试页的按键响应面板：按下的键在手柄图上亮起，摇杆画成实心点。
struct ResponsePad: View {
    let sample: PadSample?

    var body: some View {
        GeometryReader { geo in
            let canvas = PadArt.canvasSize
            let scale = min(geo.size.width / canvas.width, geo.size.height / canvas.height)
            ZStack(alignment: .topLeading) {
                artwork(scale)
                ForEach(PadArt.spots) { spot in
                    highlight(spot, scale: scale)
                }
                sticks(scale)
                backKeys(scale)
            }
            .frame(width: canvas.width * scale, height: canvas.height * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func artwork(_ scale: CGFloat) -> some View {
        if let image = PadArt.coverImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: PadArt.imageW * scale, height: PadArt.imageH * scale)
                .position(x: (PadArt.imageOrigin.x + PadArt.imageW / 2) * scale,
                          y: (PadArt.imageOrigin.y + PadArt.imageH / 2) * scale)
                .opacity(0.98)
                .allowsHitTesting(false)
        } else {
            RoundedRectangle(cornerRadius: 26 * scale)
                .fill(Palette.card)
                .overlay(RoundedRectangle(cornerRadius: 26 * scale).strokeBorder(Palette.stroke))
                .frame(width: PadArt.imageW * scale, height: PadArt.imageH * scale)
                .position(x: (PadArt.imageOrigin.x + PadArt.imageW / 2) * scale,
                          y: (PadArt.imageOrigin.y + PadArt.imageH / 2) * scale)
        }
    }

    /// 按下 = 1；扳机按模拟量给强度，摇杆按下也走满值。
    private func level(_ id: UInt8) -> Double {
        guard let sample else { return 0 }
        // 封面里肩键区域同时代表 LB/RB 与 LT/RT，扳机按行程显示强度。
        switch id {
        case 4: return max(sample.pressed.contains(4) ? 1 : 0, sample.lt)
        case 7: return max(sample.pressed.contains(7) ? 1 : 0, sample.rt)
        default: return sample.pressed.contains(id) ? 1 : 0
        }
    }

    private func highlight(_ spot: PadArt.Spot, scale: CGFloat) -> some View {
        let level = level(spot.id)
        let on = level > 0.02
        return ZStack {
            spot.shape.fill(on ? Palette.accent.opacity(0.16 + 0.44 * level) : Color.clear)
            spot.shape.stroke(on ? Palette.accent.opacity(0.55 + 0.45 * level) : Color.clear,
                              lineWidth: on ? 1.6 : 0)
        }
        .frame(width: spot.bounds.width * scale, height: spot.bounds.height * scale)
        .position(x: (PadArt.imageOrigin.x + spot.bounds.midX) * scale,
                  y: (PadArt.imageOrigin.y + spot.bounds.midY) * scale)
        .shadow(color: on ? Palette.accent.opacity(0.55) : .clear, radius: on ? 7 : 0)
        .animation(.easeOut(duration: 0.08), value: on)
    }

    private func sticks(_ scale: CGFloat) -> some View {
        ZStack {
            stick(id: 6, axis: sample?.left ?? .zero, scale: scale)
            stick(id: 9, axis: sample?.right ?? .zero, scale: scale)
        }
    }

    private func stick(id: UInt8, axis: CGPoint, scale: CGFloat) -> some View {
        let spot = PadArt.spots.first { $0.id == id }
        let centerX = PadArt.imageOrigin.x + (spot?.bounds.midX ?? 0)
        let centerY = PadArt.imageOrigin.y + (spot?.bounds.midY ?? 0)
        let travel = (spot?.bounds.width ?? 110) / 2 * 0.58
        let pressed = sample?.pressed.contains(id) == true
        return Circle()
            .fill(Palette.accent.opacity(pressed ? 1 : 0.8))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            .frame(width: pressed ? 17 : 15, height: pressed ? 17 : 15)
            .shadow(color: Palette.accent.opacity(0.6), radius: 6)
            .position(x: (centerX + Double(axis.x) * travel) * scale,
                      y: (centerY - Double(axis.y) * travel) * scale)
            .animation(.linear(duration: 0.05), value: axis)
    }

    private func backKeys(_ scale: CGFloat) -> some View {
        HStack(spacing: 8) {
            ForEach(PadArt.backKeys, id: \.self) { id in
                let on = sample?.pressed.contains(id) == true
                Text(PadSample.label(id))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(on ? Palette.bg : Palette.text2)
                    .padding(.horizontal, 9)
                    .frame(height: 19)
                    .background(Capsule().fill(on ? Palette.accent : Palette.card.opacity(0.9)))
                    .overlay(Capsule().strokeBorder(on ? Palette.accent : Palette.stroke))
                    .shadow(color: on ? Palette.accent.opacity(0.5) : .clear, radius: 5)
            }
        }
        .position(x: PadArt.canvasSize.width / 2 * scale,
                  y: (PadArt.canvasSize.height - 12) * scale)
    }
}
