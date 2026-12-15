import AppKit
import SwiftUI

struct PhotoPadArt {
    enum Angle: String, CaseIterable, Identifiable {
        case front, oblique, top, rear

        var id: String { rawValue }
        var title: String {
            switch self {
            case .front: return "正面"
            case .oblique: return "正面斜视"
            case .top: return "顶部"
            case .rear: return "背面"
            }
        }
    }

    struct Part: Decodable, Identifiable {
        let id: UInt8
        let label: String
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
        let shape: String
        let outline: [[CGFloat]]?

        var hitShape: AnyShape {
            if let outline { return AnyShape(PartOutline(vertices: outline)) }
            if shape == "ellipse" { return AnyShape(Ellipse()) }
            return AnyShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private struct PartOutline: Shape {
        let vertices: [[CGFloat]]

        func path(in rect: CGRect) -> Path {
            Path { path in
                for (index, vertex) in vertices.enumerated() where vertex.count == 2 {
                    let point = CGPoint(x: rect.minX + vertex[0] * rect.width,
                                        y: rect.minY + vertex[1] * rect.height)
                    if index == 0 { path.move(to: point) }
                    else { path.addLine(to: point) }
                }
                path.closeSubpath()
            }
        }
    }

    struct Scene: Decodable {
        let width: CGFloat
        let height: CGFloat
        let parts: [Part]

        func bounds(for part: Part, in size: CGSize) -> CGRect {
            CGRect(x: part.x / width * size.width, y: part.y / height * size.height,
                   width: part.width / width * size.width, height: part.height / height * size.height)
        }
    }

    private static let firstNova = PhotoPadArt(folderName: "NovaLiteArt")
    private static let secondNova = PhotoPadArt(folderName: "Nova2LiteArt")
    static func nova(_ model: NovaModel) -> PhotoPadArt {
        model == .second ? secondNova : firstNova
    }

    private static let collections = Dictionary(uniqueKeysWithValues:
        SAPJoyHardwareProfile.allCases.map { ($0, PhotoPadArt(folderName: $0.artworkFolder)) })

    static func artwork(for profile: SAPJoyHardwareProfile) -> PhotoPadArt {
        collections[profile] ?? PhotoPadArt(folderName: profile.artworkFolder)
    }

    private static let candidateCollections: [String: PhotoPadArt] = Dictionary(uniqueKeysWithValues:
        Set(ControllerCatalog.identities.compactMap(\.assetsFolder)).map {
            ($0, PhotoPadArt(folderName: "ControllerArt/\($0)"))
        })

    static func preview(for identity: ControllerCatalog.Identity?) -> PhotoPadArt? {
        guard let folder = identity?.assetsFolder, let art = candidateCollections[folder],
              art.image("front") != nil else { return nil }
        return art
    }

    private let scenes: [String: Scene]
    private let images: [String: NSImage]

    private init(folderName: String) {
        let folder = [
            Bundle.main.resourceURL?.appendingPathComponent(folderName, isDirectory: true),
            URL(fileURLWithPath: "Resources/\(folderName)", isDirectory: true),
            URL(fileURLWithPath: "SwiftUI/Resources/\(folderName)", isDirectory: true)
        ].compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("parts.json").path)
        }

        guard let folder else {
            scenes = [:]
            images = [:]
            return
        }
        let data = try? Data(contentsOf: folder.appendingPathComponent("parts.json"))
        scenes = data.flatMap { try? JSONDecoder().decode([String: Scene].self, from: $0) } ?? [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var loadedImages: [String: NSImage] = [:]
        for file in files where file.pathExtension == "png" {
            loadedImages[file.deletingPathExtension().lastPathComponent] = NSImage(contentsOf: file)
        }
        images = loadedImages
    }

    func image(_ key: String) -> NSImage? { images[key] }
    func scene(_ angle: Angle) -> Scene? { scenes[angle.rawValue] }

    var availableAngles: [Angle] {
        Angle.allCases.filter { scene($0) != nil && image($0.rawValue) != nil }
    }

    var frontSpots: [PadArt.Spot] {
        guard image("front") != nil, let front = scene(.front) else { return PadArt.spots }
        let size = CGSize(width: PadArt.imageW, height: PadArt.imageH)
        return PadArt.spots.map { previous in
            guard let part = front.parts.first(where: { $0.id == previous.id }) else { return previous }
            let rect = front.bounds(for: part, in: size)
            return PadArt.Spot(previous.id, previous.label, x: rect.midX, y: rect.midY,
                               width: rect.width, height: rect.height, shape: part.hitShape,
                               labelCenter: previous.labelCenter)
        }
    }

    func highlight(_ id: UInt8, on angle: Angle, color: Color,
                          fallbackShape: AnyShape = AnyShape(RoundedRectangle(cornerRadius: 6))) -> some View {
        GeometryReader { geo in
            if let mask = image("\(angle.rawValue)-\(id)") {
                let part = Image(nsImage: mask).resizable().interpolation(.high)
                part
                    .overlay { color.opacity(0.18).mask(part) }
                    .compositingGroup()
                    .shadow(color: color.opacity(0.95), radius: 4)
                    .shadow(color: color.opacity(0.48), radius: 8)
            } else {
                fallbackShape.fill(color.opacity(0.25))
                    .overlay { fallbackShape.stroke(color.opacity(0.78), lineWidth: 1) }
                    .shadow(color: color.opacity(0.58), radius: 5)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ControllerArtworkKey: EnvironmentKey {
    static var defaultValue: PhotoPadArt { PhotoPadArt.artwork(for: .superNova) }
}

extension EnvironmentValues {
    var controllerArtwork: PhotoPadArt {
        get { self[ControllerArtworkKey.self] }
        set { self[ControllerArtworkKey.self] = newValue }
    }
}

struct PhotoPadAngle: View {
    @Environment(\.controllerArtwork) private var artwork
    let angle: PhotoPadArt.Angle
    var active: Set<UInt8> = []
    var sample: GamepadSample? = nil
    var onSelect: ((UInt8) -> Void)? = nil
    var stripColor: Color? = nil
    var selectableKeys: Set<UInt8>? = nil
    var highlightColor = P.accent

    var body: some View {
        GeometryReader { geo in
            if let image = artwork.image(angle.rawValue), let scene = artwork.scene(angle) {
                let scale = min(geo.size.width / scene.width, geo.size.height / scene.height)
                let size = CGSize(width: scene.width * scale, height: scene.height * scale)
                ZStack(alignment: .topLeading) {
                    Image(nsImage: image).resizable().interpolation(.high)
                        .accessibilityHidden(true)
                    if let stripColor {
                        lighting(stripColor, size: size)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    ForEach(scene.parts) { part in
                        let rect = scene.bounds(for: part, in: size)
                        ZStack {
                            if isHighlighted(part.id) {
                                artwork.highlight(part.id, on: angle, color: highlightColor,
                                                      fallbackShape: part.hitShape)
                            }
                            if let onSelect, PadKey.byID[part.id] != nil, selectableKeys?.contains(part.id) ?? true {
                                Button {
                                    onSelect(part.id)
                                } label: {
                                    part.hitShape.fill(.clear).contentShape(part.hitShape)
                                }
                                .buttonStyle(.plain)
                                .modifier(ClickablePadCursor())
                                .accessibilityLabel(part.label)
                                .help(part.label)
                            }
                            if let sample, part.id == 6 || part.id == 9 {
                                let input = part.id == 6 ? sample.left : sample.right
                                Circle()
                                    .fill(Color(hex: 0x68D8AE))
                                    .frame(width: 6, height: 6)
                                    .offset(x: input.x * rect.width * 0.28,
                                            y: -input.y * rect.height * 0.28)
                                    .allowsHitTesting(false)
                            }
                        }
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                    }
                }
                .frame(width: size.width, height: size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func lighting(_ color: Color, size: CGSize) -> some View {
        if angle == .front {
            ForEach(["strip-left", "strip-right"], id: \.self) { key in
                if let mask = artwork.image(key) {
                    color.mask(Image(nsImage: mask).resizable().interpolation(.high))
                        .shadow(color: color.opacity(0.38), radius: 3)
                }
            }
        } else if angle == .oblique {
            Path { path in
                for mirrored in [false, true] {
                    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                        CGPoint(x: (mirrored ? 1 - x : x) * size.width, y: y * size.height)
                    }
                    path.move(to: point(0.166, 0.193))
                    path.addCurve(to: point(0.111, 0.44), control1: point(0.138, 0.261),
                                  control2: point(0.099, 0.354))
                    path.addCurve(to: point(0.287, 0.772), control1: point(0.117, 0.532),
                                  control2: point(0.226, 0.666))
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            .shadow(color: color.opacity(0.38), radius: 3)
        }
    }

    private func isHighlighted(_ id: UInt8) -> Bool {
        if active.contains(id) { return true }
        if id == 5 { return (sample?.lt ?? 0) > 0.08 }
        if id == 8 { return (sample?.rt ?? 0) > 0.08 }
        return false
    }
}


struct ClickablePadCursor: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var cursorPushed = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in update(inside && isEnabled) }
            .onChange(of: isEnabled) { enabled in
                if !enabled { update(false) }
            }
            .onDisappear { update(false) }
    }

    private func update(_ active: Bool) {
        guard active != cursorPushed else { return }
        if active { NSCursor.pointingHand.push() }
        else { NSCursor.pop() }
        cursorPushed = active
    }
}
