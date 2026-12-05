import AppKit
import CoreText
import Foundation

/// Precision template NSImages for LeanKeys' macOS menu bar icon (`V`, `E`, non-ABC layouts, and Secure Input lock).
/// Uses CoreText ink-path bounds for true optical centering and distinct silhouettes:
/// - Active (`V`): solid keycap with cleanly knocked-out rounded glyph.
/// - Passive (`E` or secondary input source): clean 1.35pt outlined keycap with solid rounded glyph.
/// - Secure Input (`lock.fill`): matching outlined keycap so menu bar width never shifts.
public enum MenuBarStatusIcon {
    public static let size = NSSize(width: 20, height: 15)

    public static func image(text: String, active: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            if active {
                let bg = NSBezierPath(roundedRect: rect, xRadius: 4.0, yRadius: 4.0)
                NSColor.black.setFill()
                bg.fill()
            } else {
                let strokeWidth: CGFloat = 1.35
                let inset = strokeWidth / 2
                let outline = NSBezierPath(
                    roundedRect: rect.insetBy(dx: inset, dy: inset),
                    xRadius: 4.0 - inset,
                    yRadius: 4.0 - inset
                )
                outline.lineWidth = strokeWidth
                NSColor.black.setStroke()
                outline.stroke()
            }

            drawCenteredGlyph(text, in: rect, active: active)
            return true
        }
        image.isTemplate = true
        return image
    }

    public static func secureInputImage() -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let strokeWidth: CGFloat = 1.35
            let inset = strokeWidth / 2
            let outline = NSBezierPath(
                roundedRect: rect.insetBy(dx: inset, dy: inset),
                xRadius: 4.0 - inset,
                yRadius: 4.0 - inset
            )
            outline.lineWidth = strokeWidth
            NSColor.black.setStroke()
            outline.stroke()

            if let symbol = NSImage(
                systemSymbolName: "lock.fill",
                accessibilityDescription: "Tạm dừng gõ tiếng Việt"
            )?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 8.8, weight: .semibold)) {
                let sz = symbol.size
                let sRect = NSRect(
                    x: (rect.width - sz.width) / 2,
                    y: (rect.height - sz.height) / 2,
                    width: sz.width,
                    height: sz.height
                )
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

    private static func drawCenteredGlyph(_ text: String, in rect: NSRect, active: Bool) {
        let baseFont = NSFont.systemFont(
            ofSize: active ? 10.6 : 10.2,
            weight: active ? .bold : .semibold
        )
        let font: NSFont = if let rounded = baseFont.fontDescriptor.withDesign(.rounded),
                              let derived = NSFont(descriptor: rounded, size: baseFont.pointSize) {
            derived
        } else {
            baseFont
        }

        let attr = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: NSColor.black,
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        if active {
            cg.setBlendMode(.destinationOut)
        }
        let tx = rect.midX - ink.midX
        let ty = rect.midY - ink.midY
        cg.textMatrix = .identity
        cg.textPosition = CGPoint(x: tx, y: ty)
        CTLineDraw(line, cg)
        cg.restoreGState()
    }
}
