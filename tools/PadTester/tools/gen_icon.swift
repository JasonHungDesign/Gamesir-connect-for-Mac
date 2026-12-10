import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// 1024×1024 图标：深蓝底 + 浅蓝手柄剪影。无渐变高光，避免圆心圆点。
let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    exit(1)
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

let margin: CGFloat = 60
let rect = CGRect(x: margin, y: margin, width: CGFloat(size) - margin * 2, height: CGFloat(size) - margin * 2)
let radius = rect.width * 0.2237
let base = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.addPath(base)
ctx.clip()
let gradient = CGGradient(colorsSpace: space,
                          colors: [color(0x1B2A44), color(0x0A111C)] as CFArray,
                          locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: 0, y: 0), options: [])
ctx.restoreGState()

// 手柄主体
let body = CGRect(x: 150, y: 400, width: 724, height: 250)
ctx.addPath(CGPath(roundedRect: body, cornerWidth: 120, cornerHeight: 120, transform: nil))
ctx.setFillColor(color(0x78B5F7))
ctx.fillPath()

// 左右握把
for cx in [CGFloat(250), CGFloat(774)] {
    ctx.addEllipse(in: CGRect(x: cx - 148, y: 560, width: 296, height: 296))
    ctx.setFillColor(color(0x78B5F7))
    ctx.fillPath()
}

// 十字键（挖底色）
ctx.setFillColor(color(0x0E1726))
ctx.fill(CGRect(x: 300, y: 500, width: 150, height: 46))
ctx.fill(CGRect(x: 352, y: 448, width: 46, height: 150))

// 右侧两个按键
ctx.addEllipse(in: CGRect(x: 636, y: 552, width: 74, height: 74))
ctx.fillPath()
ctx.addEllipse(in: CGRect(x: 730, y: 470, width: 74, height: 74))
ctx.fillPath()

// 顶部灯条
ctx.addPath(CGPath(roundedRect: CGRect(x: 460, y: 700, width: 104, height: 22),
                   cornerWidth: 11, cornerHeight: 11, transform: nil))
ctx.setFillColor(color(0x72D6B1))
ctx.fillPath()

guard let image = ctx.makeImage() else { exit(1) }
let url = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png")
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
print("icon -> \(url.path)")
