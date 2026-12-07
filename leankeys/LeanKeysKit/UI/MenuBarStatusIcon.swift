import AppKit
import CoreText
import Foundation

/// Template NSImages for LeanKeys' menu bar icon (`V`, `E`, a non-ABC layout's letter, and the Secure Input lock).
/// The key is a small slate (bảng con), like the app icon; the letter says which language (V, E, or another layout's
/// own letter). Vietnamese on (`active`) is a solid slate with the letter cut out of it, so "on" is the filled key
/// and finds the eye at once; off is the same slate as a thin outline with the letter drawn in, faded to
/// `passiveAlpha`. Fill tells the state at a glance; the letter says which. The icon never changes width.
/// The Secure Input lock is a solid slate too, so a blocked state never reads as "English".
/// Letters are optically centred with CoreText ink bounds.
public enum MenuBarStatusIcon {
    /// The image size, kept so the status item's width never shifts.
    public static let size = NSSize(width: 25, height: 18)
    /// The frame drawn inside `size`: 21 x 16 pt, a little taller than the battery glyph, so the key is easy to find
    /// and its letter reads at a glance (the menu bar is 24 pt tall).
    static let frameRect = NSRect(x: 2, y: 1, width: 21, height: 16)
    static let strokeWidth: CGFloat = 1.0
    /// Opacity of the key and its letter when Vietnamese typing is off.
    static let passiveAlpha: CGFloat = 0.55
    static let cornerRadius: CGFloat = 3.8

    /// `active`: Vietnamese typing is on, drawn at full strength with a heavy letter. Otherwise the same key, faded.
    public static func image(text: String, active: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            if active {
                drawSolidSlate { drawLetter(text, heavy: true) }
            } else if let cg = NSGraphicsContext.current?.cgContext {
                cg.saveGState()
                cg.setAlpha(passiveAlpha)
                cg.beginTransparencyLayer(auxiliaryInfo: nil)
                drawFrame()
                drawLetter(text, heavy: false)
                cg.endTransparencyLayer()
                cg.restoreGState()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    public static func secureInputImage() -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            drawSolidSlate {
            if let symbol = NSImage(
                systemSymbolName: "lock.fill",
                accessibilityDescription: "Tạm dừng gõ tiếng Việt"
            )?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)) {
                let sz = symbol.size
                let sRect = NSRect(x: frameRect.midX - sz.width / 2, y: frameRect.midY - sz.height / 2,
                                   width: sz.width, height: sz.height)
                if let cg = NSGraphicsContext.current?.cgContext {
                    cg.saveGState()
                    cg.beginTransparencyLayer(auxiliaryInfo: nil)
                    symbol.draw(in: sRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                    cg.setBlendMode(.sourceIn)
                    cg.setFillColor(NSColor.black.cgColor)
                    cg.fill(sRect)
                    cg.endTransparencyLayer()
                    cg.restoreGState()
                }
            }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawLetter(_ text: String, heavy: Bool) {
        drawCenteredGlyph(text, font: heavy ? glyphFont : outlineGlyphFont)
    }

    /// The filled slate; `cutOut` draws in black and whatever it draws is punched out of the slate.
    private static func drawSolidSlate(_ cutOut: () -> Void) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: frameRect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        cg.setBlendMode(.destinationOut)
        cutOut()
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    private static func drawFrame() {
        let inset = strokeWidth / 2
        let outline = NSBezierPath(roundedRect: frameRect.insetBy(dx: inset, dy: inset),
                                   xRadius: cornerRadius, yRadius: cornerRadius)
        outline.lineWidth = strokeWidth
        NSColor.black.setStroke()
        outline.stroke()
    }

    /// SF Rounded heavy, its capitals about 62 % of the key's height, so the active letter reads at a glance inside
    /// the thin frame.
    static let glyphFont = roundedFont(weight: .heavy)
    /// The faded key uses the same size two weights lighter, so its letter looks quieter, not only paler.
    static let outlineGlyphFont = roundedFont(weight: .semibold)

    private static func roundedFont(weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: 14, weight: weight)
        if let rounded = base.fontDescriptor.withDesign(.rounded),
           let derived = NSFont(descriptor: rounded, size: base.pointSize) {
            return derived
        }
        return base
    }

    private static func drawCenteredGlyph(_ text: String, font: NSFont) {
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.black])
        let line = CTLineCreateWithAttributedString(attr)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.textMatrix = .identity
        cg.textPosition = CGPoint(x: frameRect.midX - ink.midX, y: frameRect.midY - ink.midY)
        CTLineDraw(line, cg)
        cg.restoreGState()
    }
}
