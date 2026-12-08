import AppKit
import SwiftUI

enum PhotoPadArt {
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

    private static let folder = [
        Bundle.main.resourceURL?.appendingPathComponent("SuperNovaArt", isDirectory: true),
        URL(fileURLWithPath: "Resources/SuperNovaArt", isDirectory: true),
        URL(fileURLWithPath: "SwiftUI/Resources/SuperNovaArt", isDirectory: true)
    ].compactMap { $0 }.first {
        FileManager.default.fileExists(atPath: $0.appendingPathComponent("parts.json").path)
    }

    private static let scenes: [String: Scene] = {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("parts.json")) else { return [:] }
        return (try? JSONDecoder().decode([String: Scene].self, from: data)) ?? [:]
    }()

    private static let images: [String: NSImage] = {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [:] }
        var result: [String: NSImage] = [:]
        for file in files where file.pathExtension == "png" {
            result[file.deletingPathExtension().lastPathComponent] = NSImage(contentsOf: file)
        }
        return result
    }()

    static func image(_ key: String) -> NSImage? { images[key] }
    static func scene(_ angle: Angle) -> Scene? { scenes[angle.rawValue] }

    static var availableAngles: [Angle] {
        Angle.allCases.filter { scene($0) != nil && image($0.rawValue) != nil }
    }

    static let frontSpots: [PadArt.Spot] = {
        guard image("front") != nil, let front = scene(.front) else { return PadArt.spots }
        let size = CGSize(width: PadArt.imageW, height: PadArt.imageH)
        return PadArt.spots.map { previous in
            guard let part = front.parts.first(where: { $0.id == previous.id }) else { return previous }
            let rect = front.bounds(for: part, in: size)
            return PadArt.Spot(previous.id, previous.label, x: rect.midX, y: rect.midY,
                               width: rect.width, height: rect.height, shape: part.hitShape,
                               labelCenter: previous.labelCenter)
        }
    }()

    static func highlight(_ id: UInt8, on angle: Angle, color: Color) -> some View {
        GeometryReader { geo in
            if let mask = image("\(angle.rawValue)-\(id)") {
                let part = Image(nsImage: mask).resizable().interpolation(.high)
                part
                    .overlay { color.opacity(0.18).mask(part) }
                    .compositingGroup()
                    .shadow(color: color.opacity(0.95), radius: 4)
                    .shadow(color: color.opacity(0.48), radius: 8)
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(color.opacity(0.44))
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .allowsHitTesting(false)
    }
}

struct PhotoPadAngle: View {
    let angle: PhotoPadArt.Angle
    var active: Set<UInt8> = []
    var sample: GamepadSample? = nil
    var onSelect: ((UInt8) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            if let image = PhotoPadArt.image(angle.rawValue), let scene = PhotoPadArt.scene(angle) {
                let scale = min(geo.size.width / scene.width, geo.size.height / scene.height)
                let size = CGSize(width: scene.width * scale, height: scene.height * scale)
                ZStack(alignment: .topLeading) {
                    if angle == .oblique {
                        Image(nsImage: image).resizable().interpolation(.high)
                            .clipShape(ObliqueSilhouette())
                            .accessibilityHidden(true)
                    } else {
                        Image(nsImage: image).resizable().interpolation(.high)
                            .accessibilityHidden(true)
                    }
                    ForEach(scene.parts) { part in
                        let rect = scene.bounds(for: part, in: size)
                        ZStack {
                            if isHighlighted(part.id) {
                                PhotoPadArt.highlight(part.id, on: angle, color: P.accent)
                            }
                            if let onSelect, PadKey.byID[part.id] != nil {
                                Button {
                                    onSelect(part.id)
                                } label: {
                                    part.hitShape.fill(.clear).contentShape(part.hitShape)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(part.label)
                                .help(part.label)
                            }
                            if angle == .oblique, let sample, part.id == 6 || part.id == 9 {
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

    private func isHighlighted(_ id: UInt8) -> Bool {
        if active.contains(id) { return true }
        if id == 5 { return (sample?.lt ?? 0) > 0.08 }
        if id == 8 { return (sample?.rt ?? 0) > 0.08 }
        return false
    }
}

// Keep the softly shaded cutout from extending onto the app background.
private struct ObliqueSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width / 1536, y: rect.minY + y * rect.height / 1024)
        }
        return Path { path in
            path.move(to: p(521, 102))
            path.addLine(to: p(1014, 102))
            path.addQuadCurve(to: p(1080, 76), control: p(1057, 103))
            path.addCurve(to: p(1272, 111), control1: p(1104, 29), control2: p(1225, 38))
            path.addCurve(to: p(1435, 438), control1: p(1349, 189), control2: p(1391, 289))
            path.addCurve(to: p(1517, 837), control1: p(1475, 552), control2: p(1528, 732))
            path.addCurve(to: p(1378, 1003), control1: p(1515, 922), control2: p(1473, 1005))
            path.addCurve(to: p(1100, 798), control1: p(1274, 1003), control2: p(1181, 873))
            path.addQuadCurve(to: p(1008, 773), control: p(1066, 773))
            path.addLine(to: p(528, 773))
            path.addQuadCurve(to: p(436, 798), control: p(470, 773))
            path.addCurve(to: p(158, 1003), control1: p(355, 873), control2: p(262, 1003))
            path.addCurve(to: p(19, 837), control1: p(63, 1005), control2: p(21, 922))
            path.addCurve(to: p(101, 438), control1: p(8, 732), control2: p(61, 552))
            path.addCurve(to: p(264, 111), control1: p(145, 289), control2: p(187, 189))
            path.addCurve(to: p(456, 76), control1: p(311, 38), control2: p(432, 29))
            path.addQuadCurve(to: p(521, 102), control: p(479, 103))
            path.closeSubpath()
        }
    }
}
