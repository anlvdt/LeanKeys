// Draws LeanKeys' app icon (a slate in a wooden frame with a chalk O wearing a yellow hat: "Ô thì đội mũ") and writes
// AppIcon.icns next to this file,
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

/// The first Vietnamese lesson, "O tròn như quả trứng gà, Ô thì đội mũ": a chalk O, egg-tall, wearing a chalk-yellow
/// hat, on a slate (bảng con). Drawn in the mockup's 72-unit SVG box (y down), where the body spans 2...70.
/// Shared by the bitmap icons and the macOS 26 Icon Composer layers so both draw the same shapes.
/// Small icons (32 pt and below) get heavier chalk so the O and its hat survive at 16 px.
func artwork(in body: CGRect, small: Bool) -> (o: CGPath, hat: CGPath) {
    let u = body.width / 68
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: body.minX + (x - 2) * u, y: body.maxY - (y - 2) * u)
    }
    let chalk = (small ? 7.0 : 5.2) * u
    let egg = CGMutablePath()
    egg.move(to: pt(36, 28.5))
    egg.addCurve(to: pt(49, 43.5), control1: pt(44.5, 28.5), control2: pt(49, 35.5))
    egg.addCurve(to: pt(36, 57), control1: pt(49, 51.5), control2: pt(43.5, 57))
    egg.addCurve(to: pt(23, 43.5), control1: pt(28.5, 57), control2: pt(23, 51.5))
    egg.addCurve(to: pt(36, 28.5), control1: pt(23, 35.5), control2: pt(27.5, 28.5))
    egg.closeSubpath()
    let hat = CGMutablePath()
    hat.move(to: pt(25.5, 25))
    hat.addLine(to: pt(36, 15.5))
    hat.addLine(to: pt(46.5, 25))
    return (egg.copy(strokingWithWidth: chalk, lineCap: .round, lineJoin: .round, miterLimit: 4),
            hat.copy(strokingWithWidth: chalk, lineCap: .round, lineJoin: .round, miterLimit: 4))
}

/// Brand colours (see the "Vỡ lòng" design): slate, wooden frame, white and yellow chalk.
let slate: UInt32 = 0x22362E, slateDark: UInt32 = 0x1A2621, wood: UInt32 = 0xB8864E
let chalkWhite: UInt32 = 0xF3F0E6, chalkYellow: UInt32 = 0xF5C84C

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
        dropShadow.shadowColor = color(0x000000, alpha: 0.28)
        dropShadow.shadowOffset = NSSize(width: 0, height: -12 * s)
        dropShadow.shadowBlurRadius = 22 * s
        dropShadow.set()
        color(0xFFFFFF).setFill()
        bodyPath.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // 2. The wooden frame is the body; the slate is the body inset by about 4 % (a firm 1 px rim even at 16 px).
    color(wood).setFill()
    bodyPath.fill()
    let rim = max(1, (small ? 44 : 36) * s)
    let slateRect = bodyRect.insetBy(dx: rim, dy: rim)
    let slatePath = squirclePath(in: slateRect, exponent: 5.0)
    color(slate).setFill()
    slatePath.fill()
    if !small {
        // A faint chalk smudge low on the slate, as on a board that has been wiped.
        let smudge = NSBezierPath()
        smudge.move(to: NSPoint(x: slateRect.minX + 0.14 * slateRect.width, y: slateRect.minY + 0.12 * slateRect.height))
        smudge.curve(to: NSPoint(x: slateRect.minX + 0.46 * slateRect.width, y: slateRect.minY + 0.12 * slateRect.height),
                     controlPoint1: NSPoint(x: slateRect.minX + 0.26 * slateRect.width, y: slateRect.minY + 0.17 * slateRect.height),
                     controlPoint2: NSPoint(x: slateRect.minX + 0.36 * slateRect.width, y: slateRect.minY + 0.15 * slateRect.height))
        smudge.lineWidth = 60 * s
        smudge.lineCapStyle = .round
        color(chalkWhite, alpha: 0.08).setStroke()
        smudge.stroke()
    }

    // 3. The chalk O and its hat.
    let art = artwork(in: bodyRect, small: small)
    let cg = NSGraphicsContext.current!.cgContext
    for (path, hex) in [(art.o, chalkWhite), (art.hat, chalkYellow)] {
        cg.addPath(path)
        cg.setFillColor(color(hex).cgColor)
        cg.fillPath()
    }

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

// macOS 26 icon: an Icon Composer bundle (LeanKeysIcon.icon): the slate is the fill, the wooden frame, the O and its
// hat are layers, each with a dark specialization. The system draws the squircle, the Liquid Glass and the tinted/clear
// variants itself. build.sh compiles it with actool; AppIcon.icns stays as CFBundleIconFile for macOS 13 to 15.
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

/// One Icon Composer layer: `path` in the 1024-pt canvas, filled with `hex` (icon.json overrides the fill).
func layerSVG(_ path: CGPath, _ hex: String) -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
    <path fill="\(hex)" fill-rule="evenodd" d="\(svgPathData(path))"/>
    </svg>

    """
}

func srgb(_ hex: UInt32) -> String {
    let c = color(hex)
    return String(format: "srgb:%.5f,%.5f,%.5f,1.00000", c.redComponent, c.greenComponent, c.blueComponent)
}

let iconBundle = here.appendingPathComponent("LeanKeysIcon.icon")
try? FileManager.default.removeItem(at: iconBundle)
try FileManager.default.createDirectory(at: iconBundle.appendingPathComponent("Assets"), withIntermediateDirectories: true)
// The whole 1024 canvas is the system's squircle: the artwork uses it as the body.
let layerArt = artwork(in: CGRect(x: 0, y: 0, width: 1024, height: 1024), small: false)
let frameRing = CGMutablePath()
frameRing.addRect(CGRect(x: -8, y: -8, width: 1040, height: 1040))
frameRing.addPath(squirclePath(in: NSRect(x: 44, y: 44, width: 936, height: 936)).cgPath)
try layerSVG(frameRing, "#B8864E").write(to: iconBundle.appendingPathComponent("Assets/frame.svg"), atomically: true, encoding: .utf8)
try layerSVG(layerArt.o, "#F3F0E6").write(to: iconBundle.appendingPathComponent("Assets/o.svg"), atomically: true, encoding: .utf8)
try layerSVG(layerArt.hat, "#F5C84C").write(to: iconBundle.appendingPathComponent("Assets/hat.svg"), atomically: true, encoding: .utf8)
func layer(_ name: String, light: UInt32, dark: UInt32, glass: Bool) -> [String: Any] {
    [
        "name": name,
        "image-name": "\(name).svg",
        "glass": glass,
        "fill-specializations": [
            ["value": ["solid": srgb(light)]],
            ["appearance": "dark", "value": ["solid": srgb(dark)]],
            // Tinted and clear icons are made from luminance: white shapes stay readable over any tint.
            ["appearance": "tinted", "value": ["solid": srgb(0xFFFFFF)]],
        ],
    ]
}
let iconJSON: [String: Any] = [
    "fill-specializations": [
        ["value": ["solid": srgb(slate)]],
        ["appearance": "dark", "value": ["solid": srgb(slateDark)]],
    ],
    "groups": [[
        // Icon Composer lists layers front to back: the hat over the O, the frame behind both.
        "layers": [layer("hat", light: chalkYellow, dark: chalkYellow, glass: true),
                   layer("o", light: chalkWhite, dark: chalkWhite, glass: true),
                   layer("frame", light: wood, dark: 0x8A6438, glass: false)],
        "shadow": ["kind": "neutral", "opacity": 0.5],
        "translucency": ["enabled": true, "value": 0.2],
    ]],
    "supported-platforms": ["squares": ["macOS"]],
]
try JSONSerialization.data(withJSONObject: iconJSON, options: [.prettyPrinted, .sortedKeys])
    .write(to: iconBundle.appendingPathComponent("icon.json"))
print("wrote \(iconBundle.path)")
