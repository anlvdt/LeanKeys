// Draws LeanKeys' app icon (an anodized squircle keycap housing with a pearl "L" + teal circumflex "ˆ")
// and writes AppIcon.icns next to this file.
// Run from anywhere: swift leankeys/Branding/make-icon.swift
import AppKit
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

func strokeGradientRim(_ path: NSBezierPath, lineWidth: CGFloat, topAlpha: CGFloat, bottomAlpha: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let stroked = path.copy() as! NSBezierPath
    stroked.lineWidth = lineWidth
    let cgPath = stroked.cgPath.copy(
        strokingWithWidth: lineWidth,
        lineCap: .round,
        lineJoin: .round,
        miterLimit: 4
    )
    let rimPath = NSBezierPath()
    rimPath.appendRect(NSRect(x: -2000, y: -2000, width: 4000, height: 4000))
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.addPath(cgPath)
    ctx.clip()
    let grad = NSGradient(
        starting: NSColor(white: 1, alpha: topAlpha),
        ending: NSColor(white: 1, alpha: bottomAlpha)
    )!
    grad.draw(in: path.bounds.insetBy(dx: -lineWidth, dy: -lineWidth), angle: -90)
    NSGraphicsContext.restoreGraphicsState()
}

private extension NSBezierPath {
    var cgPath: CGPath {
        let path = CGMutablePath()
        var points = [NSPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            switch element(at: i, associatedPoints: &points) {
            case .moveTo: path.move(to: points[0])
            case .lineTo: path.addLine(to: points[0])
            case .curveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
            case .closePath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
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

    // 1. Standard macOS 824x824 squircle body with soft grounded drop shadow.
    let bodyRect = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bodyPath = squirclePath(in: bodyRect, exponent: 5.0)

    NSGraphicsContext.saveGraphicsState()
    let dropShadow = NSShadow()
    dropShadow.shadowColor = color(0x000000, alpha: 0.30)
    dropShadow.shadowOffset = NSSize(width: 0, height: -14 * s)
    dropShadow.shadowBlurRadius = 24 * s
    dropShadow.set()
    color(0x0D1119).setFill()
    bodyPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // 2. Anodized slate housing gradient + subtle overhead radial studio light.
    NSGradient(
        colorsAndLocations:
        (color(0x252D3E), 0.0),
        (color(0x161C28), 0.52),
        (color(0x0D1119), 1.0)
    )!.draw(in: bodyPath, angle: -90)

    NSGraphicsContext.saveGraphicsState()
    bodyPath.addClip()
    if let topGlow = NSGradient(starting: NSColor(white: 1, alpha: 0.11), ending: NSColor(white: 1, alpha: 0.0)) {
        topGlow.draw(
            fromCenter: NSPoint(x: 512 * s, y: 860 * s),
            radius: 0,
            toCenter: NSPoint(x: 512 * s, y: 860 * s),
            radius: 520 * s,
            options: []
        )
    }
    NSGraphicsContext.restoreGraphicsState()

    strokeGradientRim(
        squirclePath(in: bodyRect.insetBy(dx: 1.5 * s, dy: 1.5 * s), exponent: 5.0),
        lineWidth: max(1.0, 2.5 * s),
        topAlpha: 0.22,
        bottomAlpha: 0.04
    )

    // 3. Recessed keycap well + sculpted raised matte graphite keycap top.
    let wellRect = NSRect(x: 182 * s, y: 170 * s, width: 660 * s, height: 660 * s)
    let wellPath = squirclePath(in: wellRect, exponent: 4.8)
    NSGradient(
        starting: color(0x070A10),
        ending: color(0x111722)
    )!.draw(in: wellPath, angle: -90)

    let capRect = NSRect(x: 214 * s, y: 216 * s, width: 596 * s, height: 596 * s)
    let capPath = squirclePath(in: capRect, exponent: 4.8)

    NSGraphicsContext.saveGraphicsState()
    let capShadow = NSShadow()
    capShadow.shadowColor = color(0x000000, alpha: 0.55)
    capShadow.shadowOffset = NSSize(width: 0, height: -18 * s)
    capShadow.shadowBlurRadius = 22 * s
    capShadow.set()
    color(0x1E2432).setFill()
    capPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(
        colorsAndLocations:
        (color(0x323C50), 0.0),
        (color(0x252C3C), 0.55),
        (color(0x1C2230), 1.0)
    )!.draw(in: capPath, angle: -90)

    // Soft concave highlight inside the keycap dish.
    NSGraphicsContext.saveGraphicsState()
    capPath.addClip()
    if let dishSheen = NSGradient(starting: NSColor(white: 1, alpha: 0.065), ending: NSColor(white: 1, alpha: 0.0)) {
        dishSheen.draw(
            fromCenter: NSPoint(x: 512 * s, y: 690 * s),
            radius: 0,
            toCenter: NSPoint(x: 512 * s, y: 690 * s),
            radius: 360 * s,
            options: []
        )
    }
    NSGraphicsContext.restoreGraphicsState()

    strokeGradientRim(
        squirclePath(in: capRect.insetBy(dx: 1.5 * s, dy: 1.5 * s), exponent: 4.8),
        lineWidth: max(0.8, 2.2 * s),
        topAlpha: 0.24,
        bottomAlpha: 0.04
    )

    // 4. Precision "L" monogram in pearl-white + Vietnamese circumflex "ˆ" in luminous cyan-teal.
    let lStroke = NSBezierPath()
    lStroke.move(to: NSPoint(x: 376 * s, y: 656 * s))
    lStroke.line(to: NSPoint(x: 376 * s, y: 374 * s))
    lStroke.line(to: NSPoint(x: 644 * s, y: 374 * s))
    lStroke.lineCapStyle = .round
    lStroke.lineJoinStyle = .round
    let lWidth = max(1.6, 74 * s)

    NSGraphicsContext.saveGraphicsState()
    let glyphShadow = NSShadow()
    glyphShadow.shadowColor = color(0x000000, alpha: 0.36)
    glyphShadow.shadowOffset = NSSize(width: 0, height: -8 * s)
    glyphShadow.shadowBlurRadius = 14 * s
    glyphShadow.set()
    color(0xF8FAFC).setStroke()
    lStroke.lineWidth = lWidth
    lStroke.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // Vietnamese circumflex accent nestled cleanly in L's upper-right quadrant.
    let chevron = NSBezierPath()
    chevron.move(to: NSPoint(x: 492 * s, y: 536 * s))
    chevron.line(to: NSPoint(x: 571 * s, y: 622 * s))
    chevron.line(to: NSPoint(x: 650 * s, y: 536 * s))
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    let chevronWidth = max(1.3, 56 * s)

    // Subtle luminous teal glow under chevron.
    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow()
    glow.shadowColor = color(0x2DD4BF, alpha: 0.32)
    glow.shadowOffset = NSSize(width: 0, height: 0)
    glow.shadowBlurRadius = 18 * s
    glow.set()
    color(0x2DD4BF).setStroke()
    chevron.lineWidth = chevronWidth
    chevron.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // Gradient fill inside stroked chevron path.
    NSGraphicsContext.saveGraphicsState()
    let chevronCG = chevron.cgPath.copy(
        strokingWithWidth: chevronWidth,
        lineCap: .round,
        lineJoin: .round,
        miterLimit: 4
    )
    let cgCtx = NSGraphicsContext.current!.cgContext
    cgCtx.addPath(chevronCG)
    cgCtx.clip()
    NSGradient(
        starting: color(0x38BDF8),
        ending: color(0x2DD4BF)
    )!.draw(in: NSRect(x: 440 * s, y: 490 * s, width: 270 * s, height: 200 * s), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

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
