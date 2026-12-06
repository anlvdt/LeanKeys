import AppKit
import CoreText
import Foundation

/// Template NSImages for LeanKeys' menu bar icon (`V`, `E`, a non-ABC layout's letter, and the Secure Input lock).
/// One shape for every state, so the icon never changes width: Vietnamese on (`active`) is a filled key with the letter
/// cut out, everything else is the same key as a thin outline. The fill tells the state at a glance; the letter says
/// which. Letters are optically centred with CoreText ink bounds.
public enum MenuBarStatusIcon {
    /// The image size, kept so the status item's width never shifts.
    public static let size = NSSize(width: 20, height: 15)
    /// The frame drawn inside `size`: 16 x 12 pt, the middle of the system's menu bar glyph heights (11 to 13 pt),
    /// so the filled key does not outweigh the thin glyphs around it.
    static let frameRect = NSRect(x: 2, y: 1.5, width: 16, height: 12)
    static let strokeWidth: CGFloat = 1.2
    static let cornerRadius: CGFloat = 3.2

    /// `active`: Vietnamese typing is on, drawn filled with the letter cut out. Otherwise an outline with the letter.
    public static func image(text: String, active: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            if active {
                drawFilledKey(cuttingOut: text)
            } else {
                drawFrame()
                drawCenteredGlyph(text, font: outlineGlyphFont)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    public static func secureInputImage() -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            drawFrame()
            if let symbol = NSImage(
                systemSymbolName: "lock.fill",
                accessibilityDescription: "Tạm dừng gõ tiếng Việt"
            )?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 7.5, weight: .semibold)) {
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
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawFrame() {
        let inset = strokeWidth / 2
        let outline = NSBezierPath(roundedRect: frameRect.insetBy(dx: inset, dy: inset),
                                   xRadius: cornerRadius, yRadius: cornerRadius)
        outline.lineWidth = strokeWidth
        NSColor.black.setStroke()
        outline.stroke()
    }

    private static func drawFilledKey(cuttingOut text: String) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: frameRect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        cg.setBlendMode(.destinationOut)
        drawCenteredGlyph(text, font: glyphFont)
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    /// SF Rounded heavy, its capitals about 62 % of the key's height: a large cut-out keeps the filled key from
    /// reading as a heavy white block beside the system's thin menu bar glyphs.
    static let glyphFont = roundedFont(weight: .heavy)
    /// The outline keys use the same size one weight lighter, so the letter does not crowd the thin frame.
    static let outlineGlyphFont = roundedFont(weight: .bold)

    private static func roundedFont(weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: 10.5, weight: weight)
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
