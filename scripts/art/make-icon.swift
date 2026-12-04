// Draws the app icon as a 1024×1024 PNG: an invoice on a pink-to-purple tile.
// Usage: swift scripts/art/make-icon.swift <AppName> out.png
import AppKit

// Tile colors, top-left to bottom-right.
let tileColors: [UInt32] = [0xEC4899, 0xBC54CB, 0x8B5CF6]

let appName = CommandLine.arguments[1]
let out = CommandLine.arguments[2]
let size: CGFloat = 1024

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha)
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// macOS icon grid: an 824pt rounded square centered on the 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.30))
ctx.addPath(tilePath)
ctx.setFillColor(color(tileColors[1]))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
let gradient = CGGradient(colorsSpace: sRGB, colors: tileColors.map { color($0) } as CFArray, locations: nil)!
ctx.drawLinearGradient(gradient, start: CGPoint(x: tile.minX, y: tile.maxY),
                       end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
let glow = CGGradient(colorsSpace: sRGB, colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)] as CFArray, locations: nil)!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 260, y: 860), startRadius: 0,
                       endCenter: CGPoint(x: 260, y: 860), endRadius: 620, options: [])
drawSymbol(in: tile)
ctx.restoreGState()

/// The icon's subject: an invoice sheet with a check mark, the same drawing as
/// the original web favicon (a 64-unit grid whose tile spans 2…62).
func drawSymbol(in tile: CGRect) {
    let scale = tile.width / 60
    // Favicon coordinates (y down) to canvas points (y up).
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: tile.minX + (x - 2) * scale, y: tile.maxY - (y - 2) * scale)
    }

    // Sheet with a folded top-right corner and rounded other corners.
    let sheet = CGMutablePath()
    sheet.move(to: p(18, 12))
    sheet.addLine(to: p(38, 12))
    sheet.addLine(to: p(48, 22))
    sheet.addArc(tangent1End: p(48, 52), tangent2End: p(44, 52), radius: 4 * scale)
    sheet.addArc(tangent1End: p(14, 52), tangent2End: p(14, 48), radius: 4 * scale)
    sheet.addArc(tangent1End: p(14, 12), tangent2End: p(18, 12), radius: 4 * scale)
    sheet.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x3B0764, 0.35))
    ctx.addPath(sheet)
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    let fold = CGMutablePath()
    fold.move(to: p(38, 12))
    fold.addLine(to: p(48, 22))
    fold.addLine(to: p(40, 22))
    fold.addArc(tangent1End: p(38, 22), tangent2End: p(38, 20), radius: 2 * scale)
    fold.closeSubpath()
    ctx.addPath(fold)
    ctx.setFillColor(color(0xE9D5FF))
    ctx.fillPath()

    // Text lines.
    ctx.setFillColor(color(0xD8B4FE))
    for (y, width) in [(CGFloat(28), CGFloat(14)), (35, 20)] {
        let origin = p(20, y + 3.2)
        let bar = CGRect(x: origin.x, y: origin.y, width: width * scale, height: 3.2 * scale)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 1.6 * scale, cornerHeight: 1.6 * scale, transform: nil))
        ctx.fillPath()
    }

    // Check mark: paid.
    ctx.setStrokeColor(color(0xA855F7))
    ctx.setLineWidth(5 * scale)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: p(21, 44.5))
    ctx.addLine(to: p(27, 50.5))
    ctx.addLine(to: p(39, 37))
    ctx.strokePath()
}

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
