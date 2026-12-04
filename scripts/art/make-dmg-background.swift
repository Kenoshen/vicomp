// Draws the DMG window background (640×400 points) as a PNG.
// Usage: swift scripts/art/make-dmg-background.swift <AppName> <scale 1|2> out.png
// Icon centers (set in build-app.sh): app at (170, 180), Applications at (470, 180), from top left.
import AppKit

let appName = CommandLine.arguments[1]
let scale = CGFloat(Double(CommandLine.arguments[2])!)
let out = CommandLine.arguments[3]
let width: CGFloat = 640, height: CGFloat = 400

// Accent for the arrow; text color.
let accent: UInt32 = 0xA855F7
let ink: UInt32 = 0x1B1F3B

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha)
}

let ctx = CGContext(
    data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: scale, y: scale)

// Drawing below uses top-left coordinates to match Finder's icon positions.
func y(_ top: CGFloat) -> CGFloat { height - top }

// Background: a quiet light gradient (Finder draws icon labels in dark text).
let background = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                            colors: [color(0xFBFCFF), color(0xE8EDF8)] as CFArray, locations: nil)!
ctx.drawLinearGradient(background, start: CGPoint(x: 0, y: height), end: CGPoint(x: 0, y: 0), options: [])

// Dotted arrow from the app to Applications.
let arrowY = y(172)
let startX: CGFloat = 252, endX: CGFloat = 388
ctx.setStrokeColor(color(accent, 0.55))
ctx.setLineWidth(5)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.setLineDash(phase: 0, lengths: [0.1, 13])
ctx.move(to: CGPoint(x: startX, y: arrowY))
ctx.addLine(to: CGPoint(x: endX - 16, y: arrowY))
ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])
ctx.move(to: CGPoint(x: endX - 18, y: arrowY + 14))
ctx.addLine(to: CGPoint(x: endX, y: arrowY))
ctx.addLine(to: CGPoint(x: endX - 18, y: arrowY - 14))
ctx.strokePath()

func text(_ string: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat = 1, top: CGFloat) {
    let attributed = NSAttributedString(string: string, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(cgColor: color(ink, alpha))!,
    ])
    let line = CTLineCreateWithAttributedString(attributed)
    let bounds = CTLineGetBoundsWithOptions(line, [])
    ctx.textPosition = CGPoint(x: (width - bounds.width) / 2, y: y(top) - size)
    CTLineDraw(line, ctx)
}

text("Install \(appName)", size: 22, weight: .semibold, top: 34)
text("Drag \(appName) onto the Applications folder.", size: 13, weight: .regular, alpha: 0.6, top: 318)
text("Then open it from Applications. Your data stays on this Mac.", size: 13, weight: .regular, alpha: 0.6, top: 338)

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
rep.size = NSSize(width: width, height: height)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
