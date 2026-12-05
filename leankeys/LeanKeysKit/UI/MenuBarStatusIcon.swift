import AppKit
import CoreText
import Foundation

/// Template NSImages for LeanKeys' menu bar icon (`V`, `E`, a non-ABC layout's letter, and the Secure Input lock).
/// One calm shape for every state: the same thin rounded frame, so the icon never changes weight or width; the
/// letter alone says which language types now. Letters are optically centred with CoreText ink bounds.
public enum MenuBarStatusIcon {
    /// The image size, kept so the status item's width never shifts.
    public static let size = NSSize(width: 20, height: 15)
    /// The frame drawn inside `size`: about the height of the system's own menu bar glyphs.
    static let frameRect = NSRect(x: 1.5, y: 1, width: 17, height: 13)
    static let strokeWidth: CGFloat = 1.2
    static let cornerRadius: CGFloat = 3.2

    /// `active` is kept for callers; the drawing is the same for every state.
    public static func image(text: String, active _: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            drawFrame()
            drawCenteredGlyph(text)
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

    private static func drawCenteredGlyph(_ text: String) {
        let base = NSFont.systemFont(ofSize: 9.5, weight: .bold)
        let font: NSFont = if let rounded = base.fontDescriptor.withDesign(.rounded),
                              let derived = NSFont(descriptor: rounded, size: base.pointSize) {
            derived
        } else {
            base
        }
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
