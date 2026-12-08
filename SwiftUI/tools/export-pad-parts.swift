import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Export registered sprites from the product photos with transparent edges.
// The app reads the same geometry to position highlights and hit targets.
struct Art: Decodable {
    let width: Int
    let height: Int
    let parts: [Part]
}

struct Part: Decodable {
    let id: UInt8
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    let shape: String
    let outline: [[CGFloat]]?

    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    func path(in rect: CGRect) -> CGPath {
        if let outline {
            let path = CGMutablePath()
            for (index, vertex) in outline.enumerated() {
                let point = CGPoint(x: vertex[0] * rect.width, y: vertex[1] * rect.height)
                if index == 0 { path.move(to: point) }
                else { path.addLine(to: point) }
            }
            path.closeSubpath()
            return path
        }
        if shape == "ellipse" { return CGPath(ellipseIn: rect, transform: nil) }
        let radius = shape == "capsule" ? min(rect.width, rect.height) / 2 : 12
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}

func bitmap(width: Int, height: Int) throws -> CGContext {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    return context
}

func save(_ context: CGContext, to target: URL) throws {
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

guard CommandLine.arguments.count == 2 else {
    fatalError("Pass the SuperNovaArt folder containing parts.json and the source PNGs")
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let data = try Data(contentsOf: folder.appendingPathComponent("parts.json"))
let scenes = try JSONDecoder().decode([String: Art].self, from: data)
for (angle, scene) in scenes {
    let sourceURL = folder.appendingPathComponent("\(angle).png")
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == scene.width, image.height == scene.height else { throw CocoaError(.fileReadCorruptFile) }
    for part in scene.parts {
        guard let crop = image.cropping(to: part.rect), crop.width == part.width, crop.height == part.height
        else { throw CocoaError(.fileReadCorruptFile) }
        let context = try bitmap(width: part.width, height: part.height)
        let canvas = CGRect(x: 0, y: 0, width: part.width, height: part.height)
        let topDown = CGAffineTransform(translationX: 0, y: canvas.height).scaledBy(x: 1, y: -1)
        context.concatenate(topDown)
        context.addPath(part.path(in: canvas))
        context.clip()
        context.concatenate(topDown.inverted())
        context.draw(crop, in: canvas)
        try save(context, to: folder.appendingPathComponent("\(angle)-\(part.id).png"))
    }
}
if let front = scenes["front"] {
    for side in ["left", "right"] {
        let context = try bitmap(width: front.width, height: front.height)
        context.translateBy(x: 0, y: CGFloat(front.height))
        context.scaleBy(x: 1, y: -1)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: side == "left" ? x : CGFloat(front.width) - x, y: y)
        }
        context.move(to: point(173, 335))
        context.addCurve(to: point(221, 524), control1: point(146, 418), control2: point(171, 466))
        context.addCurve(to: point(442, 741), control1: point(288, 608), control2: point(371, 674))
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(7)
        context.setLineCap(.round)
        context.strokePath()
        try save(context, to: folder.appendingPathComponent("strip-\(side).png"))
    }
}
