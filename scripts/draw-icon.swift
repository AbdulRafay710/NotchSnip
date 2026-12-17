// Draws the app icon and saves it as scripts/AppIcon.icns. Run it after changing the design:
//   swift scripts/draw-icon.swift
import AppKit
import SwiftUI

/// Everything is placed on a 1024 point square, with y pointing down. The icon's shape is 824 wide, like Apple's own.
func drawIcon(in context: CGContext, pixels: Int) {
    let isSmall = pixels <= 32  // Gets thicker lines.
    let scale = CGFloat(pixels) / 1024
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)

    let shape = Path(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerRadius: 185.4, style: .continuous).cgPath
    func grey(_ white: CGFloat, _ opacity: CGFloat = 1) -> CGColor { CGColor(srgbRed: white, green: white, blue: white, alpha: opacity) }
    func fade(_ colours: [CGColor]) {
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    }

    if !isSmall {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 32 * scale, color: grey(0, 0.35))
        context.addPath(shape)
        context.setFillColor(grey(0.2))
        context.fillPath()
        context.restoreGState()
    }
    context.addPath(shape)
    context.clip()
    fade([CGColor(srgbRed: 0.455, green: 0.467, blue: 0.498, alpha: 1), CGColor(srgbRed: 0.165, green: 0.169, blue: 0.184, alpha: 1)])

    // A thin bright edge, strongest at the top and bottom.
    context.saveGState()
    context.addPath(shape.copy(strokingWithWidth: 10, lineCap: .butt, lineJoin: .round, miterLimit: 10))
    context.clip()
    fade([grey(1, 0.5), grey(1, 0.12), grey(1, 0.25)])
    context.restoreGState()

    context.setStrokeColor(grey(1))
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(isSmall ? 82 : 66)
    context.addPath(frame())
    context.strokePath()
    context.setLineWidth(isSmall ? 86 : 69)
    context.addPath(scribble())
    context.strokePath()
}

/// A screenshot frame whose top line dips around the notch.
func frame() -> CGPath {
    let path = CGMutablePath()
    let left: CGFloat = 226, right: CGFloat = 798, top: CGFloat = 226, bottom: CGFloat = 798, corner: CGFloat = 108
    let notchLeft: CGFloat = 394, notchRight: CGFloat = 630, notchBottom: CGFloat = 330
    func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
    func curve(_ x: CGFloat, _ y: CGFloat, around a: CGFloat, _ b: CGFloat) {
        path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: a, y: b))
    }
    path.move(to: CGPoint(x: left, y: top + corner + 36))
    line(left, top + corner)
    curve(left + corner, top, around: left, top)
    line(notchLeft - 30, top)
    curve(notchLeft, top + 30, around: notchLeft, top)
    line(notchLeft, notchBottom - 46)
    curve(notchLeft + 46, notchBottom, around: notchLeft, notchBottom)
    line(notchRight - 46, notchBottom)
    curve(notchRight, notchBottom - 46, around: notchRight, notchBottom)
    line(notchRight, top + 30)
    curve(notchRight + 30, top, around: notchRight, top)
    line(right - corner, top)
    curve(right, top + corner, around: right, top)
    line(right, top + corner + 36)
    for (x, inward) in [(left, CGFloat(1)), (right, -1)] {
        path.move(to: CGPoint(x: x, y: bottom - 150))
        line(x, bottom - corner)
        curve(x + inward * corner, bottom, around: x, bottom)
        line(x + inward * 150, bottom)
    }
    return path
}

func scribble() -> CGPath {
    let path = CGMutablePath()
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 512 + x * 0.98, y: 566 + y * 0.98) }
    path.move(to: point(-140, 52))
    path.addCurve(to: point(-8, 0), control1: point(-98, -112), control2: point(-20, -106))
    path.addCurve(to: point(140, -54), control1: point(4, 106), control2: point(78, 116))
    return path
}

let scripts = URL(filePath: #filePath).deletingLastPathComponent()
let folder = URL.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }

for size in [16, 32, 128, 256, 512] {
    // With a 16 or 32 pixel picture for ordinary screens, macOS puts the icon in a light box there.
    // Without one, it shrinks a larger picture, which looks right.
    for multiple in size < 128 ? [2] : [1, 2] {
        let pixels = size * multiple
        let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        drawIcon(in: context, pixels: pixels)
        let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: folder.appending(path: "icon_\(size)x\(size)\(multiple == 2 ? "@2x" : "").png"))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["--convert", "icns", folder.path, "--output", scripts.appending(path: "AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Saved scripts/AppIcon.icns" : "iconutil couldn't make the icon")
