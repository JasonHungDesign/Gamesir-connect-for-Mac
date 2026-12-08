import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// 生成 1024×1024 应用图标：深绿底 + 浅色手柄剪影 + 摇杆挖空 + 琥珀色点缀
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
let size = 1024

guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    exit(1)
}

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: a)
}

// 背景圆角方块（macOS 图标比例 ≈ 0.2237）
let inset: CGFloat = 64
let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
let radius = rect.width * 0.2237
let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.addPath(bgPath)
ctx.setFillColor(color(0x1D6B56))
ctx.fillPath()

// 内容坐标系：320×200 居中，纵向翻转成 CoreGraphics 方向
let padW: CGFloat = 320, padH: CGFloat = 200
let targetW: CGFloat = 700
let s = targetW / padW
ctx.saveGState()
ctx.translateBy(x: (CGFloat(size) - padW * s) / 2,
                y: (CGFloat(size) - padH * s) / 2 + CGFloat(size) * 0.02)
ctx.scaleBy(x: s, y: s)
ctx.translateBy(x: 0, y: padH)
ctx.scaleBy(x: 1, y: -1)

// 机身
let shell = CGMutablePath()
shell.move(to: CGPoint(x: 160, y: 33))
shell.addCurve(to: CGPoint(x: 95, y: 46), control1: CGPoint(x: 132, y: 33), control2: CGPoint(x: 110, y: 37))
shell.addCurve(to: CGPoint(x: 60, y: 110), control1: CGPoint(x: 78, y: 57), control2: CGPoint(x: 66, y: 81))
shell.addCurve(to: CGPoint(x: 67, y: 180), control1: CGPoint(x: 54, y: 139), control2: CGPoint(x: 57, y: 168))
shell.addCurve(to: CGPoint(x: 100, y: 175), control1: CGPoint(x: 77, y: 192), control2: CGPoint(x: 91, y: 187))
shell.addCurve(to: CGPoint(x: 131, y: 141), control1: CGPoint(x: 112, y: 159), control2: CGPoint(x: 119, y: 148))
shell.addCurve(to: CGPoint(x: 189, y: 141), control1: CGPoint(x: 142, y: 134), control2: CGPoint(x: 178, y: 134))
shell.addCurve(to: CGPoint(x: 220, y: 175), control1: CGPoint(x: 201, y: 148), control2: CGPoint(x: 208, y: 159))
shell.addCurve(to: CGPoint(x: 253, y: 180), control1: CGPoint(x: 229, y: 187), control2: CGPoint(x: 243, y: 192))
shell.addCurve(to: CGPoint(x: 260, y: 110), control1: CGPoint(x: 263, y: 168), control2: CGPoint(x: 266, y: 139))
shell.addCurve(to: CGPoint(x: 225, y: 46), control1: CGPoint(x: 254, y: 81), control2: CGPoint(x: 242, y: 57))
shell.addCurve(to: CGPoint(x: 160, y: 33), control1: CGPoint(x: 210, y: 37), control2: CGPoint(x: 188, y: 33))
shell.closeSubpath()

ctx.addPath(shell)
ctx.setFillColor(color(0xF6F5F2))
ctx.fillPath()

// 摇杆挖空
for (cx, cy, r) in [(104.0, 82.0, 23.0), (216.0, 140.0, 22.0)] {
    ctx.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
    ctx.setFillColor(color(0x1D6B56))
    ctx.fillPath()
    ctx.addEllipse(in: CGRect(x: cx - 13, y: cy - 13, width: 26, height: 26))
    ctx.setFillColor(color(0xF6F5F2, 0.92))
    ctx.fillPath()
}

// ABXY 四点
for (cx, cy) in [(216.0, 58.0), (196.0, 78.0), (236.0, 78.0), (216.0, 98.0)] {
    ctx.addEllipse(in: CGRect(x: cx - 9, y: cy - 9, width: 18, height: 18))
    ctx.setFillColor(color(0x1D6B56))
    ctx.fillPath()
}

// 十字键
let dpad: [(CGRect)] = [
    CGRect(x: 99, y: 121, width: 10, height: 13),
    CGRect(x: 99, y: 134, width: 10, height: 13),
    CGRect(x: 91, y: 129, width: 13, height: 10),
    CGRect(x: 104, y: 129, width: 13, height: 10),
]
for r in dpad {
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 2, cornerHeight: 2, transform: nil))
    ctx.setFillColor(color(0x1D6B56))
    ctx.fillPath()
}

ctx.restoreGState()

// 右下角琥珀色点，作为品牌记号
ctx.addEllipse(in: CGRect(x: size - 236, y: 168, width: 74, height: 74))
ctx.setFillColor(color(0xB45309))
ctx.fillPath()

guard let img = ctx.makeImage() else { exit(1) }
let url = URL(fileURLWithPath: out)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    exit(1)
}
CGImageDestinationAddImage(dest, img, nil)
CGImageDestinationFinalize(dest)
print("wrote \(out)")
