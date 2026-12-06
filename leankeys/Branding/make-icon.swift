// Draws LeanKeys' app icon (a light squircle key with a deep blue "ê") and writes AppIcon.icns next to this file,
// plus assets/leankeys-logo.png (256 px) for the README and the Xcode asset catalog's AppIcon and AppLogo.
// Also writes LeanKeysIcon.icon, the Icon Composer bundle macOS 26 uses for its light, dark and tinted icons.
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

/// Icons shown at 32 pt or less (16, 16@2x, 32 and 32@2x) get their own drawing: every file up to 64 px.
let smallStyleMaxPixels = 64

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
    let small = px <= smallStyleMaxPixels

    // 1. Body. Large: the standard macOS 824x824 squircle with a soft grounded shadow.
    //    Small: almost the whole canvas and no shadow, so the key is not a speck in Finder lists and menus.
    let bodyRect = small
        ? NSRect(x: 48 * s, y: 48 * s, width: 928 * s, height: 928 * s)
        : NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bodyPath = squirclePath(in: bodyRect, exponent: 5.0)

    if !small {
        NSGraphicsContext.saveGraphicsState()
        let dropShadow = NSShadow()
        dropShadow.shadowColor = color(0x000000, alpha: 0.22)
        dropShadow.shadowOffset = NSSize(width: 0, height: -12 * s)
        dropShadow.shadowBlurRadius = 22 * s
        dropShadow.set()
        color(0xFFFFFF).setFill()
        bodyPath.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // 2. Key face: a pale blue, so the key reads on white windows as well as dark ones, and an edge that is
    //    a hairline when large and a firm pixel line when small.
    NSGradient(starting: color(0xF7FAFF), ending: color(small ? 0xD3E0F8 : 0xDCE6F7))!.draw(in: bodyPath, angle: -90)
    let edgeWidth = small ? max(1, 24 * s) : max(0.6, 4 * s)
    let edge = squirclePath(in: bodyRect.insetBy(dx: edgeWidth / 2, dy: edgeWidth / 2), exponent: 5.0)
    edge.lineWidth = edgeWidth
    color(0x1D3A8A, alpha: small ? 0.24 : 0.10).setStroke()
    edge.stroke()

    // 3. The letter "ê" in deep blue, SF Rounded, sized by its ink: 60 % of the key's height when large,
    //    72 % and bold when small so the circumflex survives at 16 px. Ink centred optically on the key.
    let weight: NSFont.Weight = small ? .bold : .semibold
    func glyphLine(_ size: CGFloat) -> CTLine {
        var font = NSFont.systemFont(ofSize: size, weight: weight)
        if let rounded = font.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: rounded, size: size) {
            font = f
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: "ê", attributes: [.font: font]))
    }
    let probe = CTLineGetBoundsWithOptions(glyphLine(100), .useGlyphPathBounds)
    let line = glyphLine(100 * bodyRect.height * (small ? 0.72 : 0.60) / probe.height)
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
            var move = CGAffineTransform(translationX: bodyRect.midX - ink.midX + positions[i].x,
                                         y: bodyRect.midY - 12 * s - ink.midY + positions[i].y)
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

// The upstream Xcode project's asset catalog gets the same drawings, one file per pixel size.
let assets = here.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("platforms/macos/Assets.xcassets")
for px in [16, 32, 64, 128, 256, 512, 1024] {
    try render(px).write(to: assets.appendingPathComponent("AppIcon.appiconset/icon_\(px).png"))
}
try render(128).write(to: assets.appendingPathComponent("AppLogo.imageset/AppLogo.png"))
try render(256).write(to: assets.appendingPathComponent("AppLogo.imageset/AppLogo@2x.png"))
print("wrote \(assets.path)")

// macOS 26 icon: an Icon Composer bundle (LeanKeysIcon.icon) with one glass "ê" layer over a gradient fill, each
// with a dark specialization. The system draws the squircle, the Liquid Glass and the tinted/clear variants itself.
// build.sh compiles it with actool; AppIcon.icns stays as CFBundleIconFile for macOS 13 to 15.
func svgPathData(_ path: CGPath) -> String {
    var d = ""
    func p(_ pt: CGPoint) -> String { String(format: "%.2f %.2f", pt.x, 1024 - pt.y) }
    path.applyWithBlock { element in
        let e = element.pointee
        switch e.type {
        case .moveToPoint: d += "M\(p(e.points[0]))"
        case .addLineToPoint: d += "L\(p(e.points[0]))"
        case .addQuadCurveToPoint: d += "Q\(p(e.points[0])) \(p(e.points[1]))"
        case .addCurveToPoint: d += "C\(p(e.points[0])) \(p(e.points[1])) \(p(e.points[2]))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

func glyphSVG() -> String {
    func line(_ size: CGFloat) -> CTLine {
        var font = NSFont.systemFont(ofSize: size, weight: .semibold)
        if let rounded = font.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: rounded, size: size) {
            font = f
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: "ê", attributes: [.font: font]))
    }
    // The same proportions as the large .icns drawing: ink 60 % of the key, nudged 12/824 of it below centre.
    let probe = CTLineGetBoundsWithOptions(line(100), .useGlyphPathBounds)
    let glyphLine = line(100 * 1024 * 0.60 / probe.height)
    let ink = CTLineGetBoundsWithOptions(glyphLine, .useGlyphPathBounds)
    let combined = CGMutablePath()
    for run in CTLineGetGlyphRuns(glyphLine) as! [CTRun] {
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &positions)
        for i in 0 ..< count {
            guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
            let move = CGAffineTransform(translationX: 512 - ink.midX + positions[i].x,
                                         y: 512 - 15 - ink.midY + positions[i].y)
            combined.addPath(glyph, transform: move)
        }
    }
    return """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
    <path fill="#1D4ED8" d="\(svgPathData(combined))"/>
    </svg>

    """
}

func srgb(_ hex: UInt32) -> String {
    let c = color(hex)
    return String(format: "srgb:%.5f,%.5f,%.5f,1.00000", c.redComponent, c.greenComponent, c.blueComponent)
}

func gradient(_ top: UInt32, _ bottom: UInt32) -> [String: Any] {
    ["linear-gradient": [srgb(top), srgb(bottom)],
     "orientation": ["start": ["x": 0.5, "y": 0.0], "stop": ["x": 0.5, "y": 1.0]]]
}

let iconBundle = here.appendingPathComponent("LeanKeysIcon.icon")
try? FileManager.default.removeItem(at: iconBundle)
try FileManager.default.createDirectory(at: iconBundle.appendingPathComponent("Assets"), withIntermediateDirectories: true)
try glyphSVG().write(to: iconBundle.appendingPathComponent("Assets/glyph.svg"), atomically: true, encoding: .utf8)
let iconJSON: [String: Any] = [
    "fill-specializations": [
        ["value": gradient(0xF7FAFF, 0xDCE6F7)],
        ["appearance": "dark", "value": gradient(0x2A3552, 0x121A2E)],
    ],
    "groups": [[
        "layers": [[
            "name": "glyph",
            "image-name": "glyph.svg",
            "glass": true,
            "fill-specializations": [
                ["value": ["solid": srgb(0x1D4ED8)]],
                ["appearance": "dark", "value": ["solid": srgb(0x8FB4FF)]],
                // Tinted and clear icons are made from luminance: a white letter keeps it readable over any tint.
                ["appearance": "tinted", "value": ["solid": srgb(0xFFFFFF)]],
            ],
        ]],
        "shadow": ["kind": "neutral", "opacity": 0.5],
        "translucency": ["enabled": true, "value": 0.4],
    ]],
    "supported-platforms": ["squares": ["macOS"]],
]
try JSONSerialization.data(withJSONObject: iconJSON, options: [.prettyPrinted, .sortedKeys])
    .write(to: iconBundle.appendingPathComponent("icon.json"))
print("wrote \(iconBundle.path)")
