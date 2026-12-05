// Draws LeanKeys' app icon (a light squircle key with a deep blue "ê") and writes AppIcon.icns next to this file,
// plus assets/leankeys-logo.png (256 px) for the README.
// Run from anywhere: swift leankeys/Branding/make-icon.swift
import AppKit
import CoreText
import Foundation

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("LeanKeys-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// Builds a continuous superellipse (Apple squircle) path inside `rect`.
func squirclePath(in rect: NSRect, exponent: CGFloat = 5.0) -> NSBezierPath {
    let path = NSBezierPath()
    let cx = rect.midX
    let cy = rect.midY
    let rx = rect.width / 2
    let ry = rect.height / 2
    let exp = 2.0 / exponent
    let steps = 256
    for i in 0..<steps {
        let theta = CGFloat(i) * (2.0 * .pi / CGFloat(steps))
        let ct = cos(theta)
        let st = sin(theta)
        let x = cx + rx * copysign(pow(abs(ct), exp), ct)
        let y = cy + ry * copysign(pow(abs(st), exp), st)
        if i == 0 {
            path.move(to: NSPoint(x: x, y: y))
        } else {
            path.line(to: NSPoint(x: x, y: y))
        }
    }
    path.close()
    return path
}

/// Draws at an exact pixel size; lockFocus on an NSImage would render at the screen's scale instead.
func render(_ px: Int) throws -> Data {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "make-icon", code: 1)
    }
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let s = CGFloat(px) / 1024.0

    // 1. Standard macOS 824x824 squircle body with a soft grounded shadow.
    let bodyRect = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bodyPath = squirclePath(in: bodyRect, exponent: 5.0)

    NSGraphicsContext.saveGraphicsState()
    let dropShadow = NSShadow()
    dropShadow.shadowColor = color(0x000000, alpha: 0.22)
    dropShadow.shadowOffset = NSSize(width: 0, height: -12 * s)
    dropShadow.shadowBlurRadius = 22 * s
    dropShadow.set()
    color(0xFFFFFF).setFill()
    bodyPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // 2. Light key face: white to a faint cool grey, with a hairline edge so it holds on white backgrounds.
    NSGradient(starting: color(0xFFFFFF), ending: color(0xE9EEF5))!.draw(in: bodyPath, angle: -90)
    let edge = squirclePath(in: bodyRect.insetBy(dx: 2 * s, dy: 2 * s), exponent: 5.0)
    edge.lineWidth = max(0.6, 4 * s)
    color(0x000000, alpha: 0.08).setStroke()
    edge.stroke()

    // 3. The letter "ê" in deep blue, SF Rounded semibold, its ink centred optically on the key.
    var font = NSFont.systemFont(ofSize: 600 * s, weight: .semibold)
    if let rounded = font.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: rounded, size: 600 * s) {
        font = f
    }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "ê", attributes: [.font: font]))
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let cg = NSGraphicsContext.current!.cgContext
    cg.saveGState()
    cg.setFillColor(color(0x1D4ED8).cgColor)
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &positions)
        for i in 0 ..< count {
            guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
            var move = CGAffineTransform(translationX: 512 * s - ink.midX + positions[i].x,
                                         y: 500 * s - ink.midY + positions[i].y)
            if let placed = glyph.copy(using: &move) { cg.addPath(placed) }
        }
    }
    cg.fillPath()
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make-icon", code: 2)
    }
    return png
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

let out = here.appendingPathComponent("AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed\n".data(using: .utf8)!)
    exit(1)
}
print("wrote \(out.path)")

let logo = here.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("assets/leankeys-logo.png")
try render(256).write(to: logo)
print("wrote \(logo.path)")
