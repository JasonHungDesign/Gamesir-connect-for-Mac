import SwiftUI
import AppKit

enum PadArt {
    // Logical dimensions of the bundled 1762 × 1186 cover.
    static let imageW: CGFloat = 881
    static let imageH: CGFloat = 593
    static let imageOrigin = CGPoint(x: 154, y: 84)
    static let canvasSize = CGSize(width: imageW + imageOrigin.x * 2,
                                   height: imageOrigin.y + imageH + 58)

    struct Spot: Identifiable {
        let id: UInt8
        let label: String
        let bounds: CGRect
        let shape: AnyShape
        let labelCenter: CGPoint

        init(_ id: UInt8, _ label: String, x: CGFloat, y: CGFloat,
             width: CGFloat, height: CGFloat, shape: AnyShape,
             labelCenter: CGPoint) {
            self.id = id
            self.label = label
            self.bounds = CGRect(x: x - width / 2, y: y - height / 2,
                                 width: width, height: height)
            self.shape = shape
            self.labelCenter = labelCenter
        }
    }

    private static func button(_ id: UInt8, _ label: String, _ x: CGFloat, _ y: CGFloat,
                               _ diameter: CGFloat, to labelCenter: CGPoint) -> Spot {
        Spot(id, label, x: x, y: y, width: diameter, height: diameter,
             shape: AnyShape(Ellipse()), labelCenter: labelCenter)
    }

    private static func dpad(_ id: UInt8, _ label: String, _ x: CGFloat, _ y: CGFloat,
                             to labelCenter: CGPoint) -> Spot {
        Spot(id, label, x: x, y: y, width: 43, height: 43,
             shape: AnyShape(RoundedRectangle(cornerRadius: 7)), labelCenter: labelCenter)
    }

    private static func left(_ y: CGFloat) -> CGPoint {
        CGPoint(x: 72, y: imageOrigin.y + y)
    }

    private static func right(_ y: CGFloat) -> CGPoint {
        CGPoint(x: canvasSize.width - 72, y: imageOrigin.y + y)
    }

    private static func top(_ x: CGFloat) -> CGPoint {
        CGPoint(x: imageOrigin.x + x, y: 54)
    }

    // Hotspots are in cover coordinates. Label centres are in canvas coordinates.
    static let spots: [Spot] = [
        Spot(4, "LB", x: 214, y: 20, width: 113, height: 38,
             shape: AnyShape(Shoulder()), labelCenter: left(22)),
        Spot(7, "RB", x: 667, y: 20, width: 113, height: 38,
             shape: AnyShape(Shoulder(mirrored: true)), labelCenter: right(22)),

        button(2, "Y", 670, 134, 57, to: right(119)),
        button(0, "B", 727, 191, 57, to: right(183)),
        button(3, "X", 613, 191, 57, to: right(237)),
        button(1, "A", 670, 247, 57, to: right(294)),
        button(6, "L3", 208, 188, 110, to: left(160)),
        button(9, "R3", 553, 306, 110, to: right(352)),

        dpad(14, "↑", 327, 260, to: left(222)),
        dpad(12, "←", 284, 306, to: left(282)),
        dpad(13, "→", 370, 306, to: left(342)),
        dpad(15, "↓", 327, 349, to: left(402)),

        button(10, "−", 354, 99, 34, to: top(354)),
        Spot(45, "截图", x: 386, y: 153, width: 53, height: 25,
             shape: AnyShape(Capsule()), labelCenter: top(440)),
        button(11, "+", 527, 99, 34, to: top(527)),
    ]

    static let t4nProBackKeys: [UInt8] = [36, 37]
    static let legacyBackKeys: [UInt8] = [36, 37, 38, 39, 40, 41]

    static func backKeyLabel(_ id: UInt8, t4nPro: Bool) -> String {
        if t4nPro {
            if id == 36 { return "L4" }
            if id == 37 { return "R4" }
        }
        return PadKey.label(id)
    }

    static let coverImage: NSImage? = {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "pad_cover", withExtension: "png"),
            URL(fileURLWithPath: "Resources/pad_cover.png"),
            URL(fileURLWithPath: "SwiftUI/Resources/pad_cover.png"),
        ]
        return candidates.compactMap { $0 }.lazy.compactMap { NSImage(contentsOf: $0) }.first
    }()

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

struct PadMapPad: View {
    @Environment(\.controllerArtwork) private var artwork
    let selected: UInt8
    let modified: Set<UInt8>
    let t4nPro: Bool
    let onSelect: (UInt8) -> Void

    @State private var hovered: UInt8?
    @State private var angle: PhotoPadArt.Angle = .front

    private var photos: [PhotoPadArt.Angle] { t4nPro ? artwork.availableAngles : [] }
    private var usePhoto: Bool { photos.contains(.front) }

    var body: some View {
        VStack(spacing: 4) {
            if photos.count > 1 {
                Picker("查看角度", selection: $angle) {
                    ForEach(photos) { angle in Text(angle.title).tag(angle) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: photos.contains(.oblique) ? 280 : 210)
                .padding(.top, 8)
            }
            if angle != .front && photos.contains(angle) {
                PhotoPadAngle(angle: angle, active: [selected], onSelect: onSelect)
                    .padding(20)
            } else {
                front
            }
        }
    }

    private var front: some View {
        GeometryReader { geo in
            let size = PadArt.canvasSize
            let scale = min(geo.size.width / size.width, geo.size.height / size.height)
            let active = hovered ?? selected
            let spots = usePhoto ? artwork.frontSpots : PadArt.spots
            let backKeys = t4nPro ? PadArt.t4nProBackKeys : PadArt.legacyBackKeys

            ZStack {
                PadFaceImage(realistic: usePhoto)
                    .frame(width: PadArt.imageW * scale, height: PadArt.imageH * scale)
                    .position(x: (PadArt.imageOrigin.x + PadArt.imageW / 2) * scale,
                              y: (PadArt.imageOrigin.y + PadArt.imageH / 2) * scale)
                    .allowsHitTesting(false)

                if let spot = spots.first(where: { $0.id == active }) {
                    connector(for: spot, scale: scale, active: active)
                }

                ForEach(spots) { spot in
                    hotspot(spot, scale: scale)
                    pill(spot.id, label: spot.label, scale: scale)
                        .position(scaled(spot.labelCenter, by: scale))
                }

                // Triggers are behind the visible shoulder buttons in this front view.
                pill(5, label: "LT", scale: scale)
                    .help("左扳机")
                    .position(scaled(CGPoint(x: PadArt.imageOrigin.x + 214, y: 32), by: scale))
                pill(8, label: "RT", scale: scale)
                    .help("右扳机")
                    .position(scaled(CGPoint(x: PadArt.imageOrigin.x + 667, y: 32), by: scale))

                HStack(spacing: 9) {
                    if t4nPro {
                        Text("背键")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(P.text3)
                    }
                    ForEach(backKeys, id: \.self) { id in
                        pill(id, label: PadArt.backKeyLabel(id, t4nPro: t4nPro), scale: scale)
                    }
                }
                .position(x: size.width * scale / 2, y: (size.height - 24) * scale)
            }
            .frame(width: size.width * scale, height: size.height * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func scaled(_ point: CGPoint, by scale: CGFloat) -> CGPoint {
        CGPoint(x: point.x * scale, y: point.y * scale)
    }

    private func center(of spot: PadArt.Spot, scale: CGFloat) -> CGPoint {
        scaled(CGPoint(x: PadArt.imageOrigin.x + spot.bounds.midX,
                       y: PadArt.imageOrigin.y + spot.bounds.midY), by: scale)
    }

    private func connector(for spot: PadArt.Spot, scale: CGFloat, active: UInt8) -> some View {
        Path { path in
            path.move(to: scaled(spot.labelCenter, by: scale))
            path.addLine(to: center(of: spot, scale: scale))
        }
        .stroke(active == selected ? P.accent.opacity(0.76) : Color.white.opacity(0.52),
                style: StrokeStyle(lineWidth: 1, lineCap: .round))
        .allowsHitTesting(false)
    }

    private func hotspot(_ spot: PadArt.Spot, scale: CGFloat) -> some View {
        let isSelected = selected == spot.id
        let isHovered = hovered == spot.id
        return Button {
            onSelect(spot.id)
        } label: {
            spot.shape.fill(isSelected && !usePhoto ? P.accent.opacity(0.24)
                            : (isHovered ? Color.white.opacity(0.14) : .clear))
                .overlay(spot.shape.stroke(isSelected && !usePhoto ? P.accent
                                           : Color.white.opacity(isHovered ? 0.65 : 0),
                                           lineWidth: isSelected ? 1.5 : 1))
                .overlay {
                    if usePhoto && (isSelected || isHovered) {
                        artwork.highlight(spot.id, on: .front, color: isSelected ? P.accent : .white)
                    }
                }
                .contentShape(spot.shape)
                .frame(width: spot.bounds.width * scale, height: spot.bounds.height * scale)
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true) // The corresponding labelled button is the keyboard/VoiceOver target.
        .modifier(ClickablePadCursor())
        .onHover { updateHover(spot.id, inside: $0) }
        .position(center(of: spot, scale: scale))
    }

    private func pill(_ id: UInt8, label: String, scale: CGFloat) -> some View {
        let isSelected = selected == id
        let isHovered = hovered == id
        return Button {
            onSelect(id)
            if [5, 8].contains(id), photos.contains(.top) { angle = .top }
            if PadArt.t4nProBackKeys.contains(id), photos.contains(.rear) { angle = .rear }
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? .white : P.text2)
                .padding(.horizontal, 8)
                .frame(minWidth: 23, minHeight: max(21, 26 * scale))
                .background(Capsule().fill(isSelected ? P.accent
                                           : Color.white.opacity(isHovered ? 0.24 : 0.12)))
                .overlay(Capsule().strokeBorder(.white.opacity(isSelected ? 0 : 0.19), lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if modified.contains(id) && !isSelected {
                        Circle().fill(P.accent).frame(width: 5, height: 5).offset(x: -2, y: 1)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t4nPro && PadArt.t4nProBackKeys.contains(id) ? label : PadKey.label(id))
        .modifier(ClickablePadCursor())
        .onHover { updateHover(id, inside: $0) }
    }

    private func updateHover(_ id: UInt8, inside: Bool) {
        if inside { hovered = id }
        else if hovered == id { hovered = nil }
    }
}
