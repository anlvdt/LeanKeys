import AppKit
import XCTest
@testable import LeanKeysKit

final class MenuBarStatusIconTests: XCTestCase {
    func testTemplateMetadataAndUnifiedDimensions() {
        let activeV = MenuBarStatusIcon.image(text: "V", active: true)
        let inactiveE = MenuBarStatusIcon.image(text: "E", active: false)
        let lock = MenuBarStatusIcon.secureInputImage()

        for image in [activeV, inactiveE, lock] {
            XCTAssertTrue(image.isTemplate)
            XCTAssertEqual(image.size, MenuBarStatusIcon.size)
            XCTAssertEqual(image.size, NSSize(width: 25, height: 18))
        }
    }

    /// Every state is the same thin outline, so no state is a heavy block beside the system's thin glyphs.
    /// Vietnamese on and the Secure Input lock are drawn at full strength; English is the same key, faded.
    func testEveryStateIsAThinOutlineAndPassiveIsFaded() throws {
        let v = try render2x(MenuBarStatusIcon.image(text: "V", active: true))
        let e = try render2x(MenuBarStatusIcon.image(text: "E", active: false))
        let lock = try render2x(MenuBarStatusIcon.secureInputImage())

        for rep in [v, e, lock] {
            XCTAssertLessThan(alphaCoverage(rep), 0.40)
        }
        XCTAssertGreaterThan(peakAlpha(v), 0.95)
        XCTAssertGreaterThan(peakAlpha(lock), 0.95)
        XCTAssertLessThan(peakAlpha(e), 0.7)
        XCTAssertNotEqual(
            v.tiffRepresentation,
            try render2x(MenuBarStatusIcon.image(text: "E", active: true)).tiffRepresentation
        )
    }

    /// "Ô thì đội mũ": Vietnamese draws the O with its hat above it; English is the O alone, nothing above.
    func testVietnameseOWearsAHatAndEnglishDoesNot() throws {
        let v = try render2x(MenuBarStatusIcon.image(text: "V", active: true))
        let e = try render2x(MenuBarStatusIcon.image(text: "E", active: true))
        // The hat's apex band: 14.5 to 15.5 pt from the bottom, across the middle of the key (rows count from the top at 2x).
        func hatInk(_ rep: NSBitmapImageRep) -> CGFloat {
            var ink: CGFloat = 0
            for y in 5...6 {
                for x in 21...29 { ink = max(ink, rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) }
            }
            return ink
        }
        XCTAssertGreaterThan(hatInk(v), 0.6)
        XCTAssertLessThan(hatInk(e), 0.1)
    }

    /// The letter fills most of the key's height, so the filled key is not a heavy white block with a small V in it.
    func testLetterIsAtLeastSixtyPercentOfTheKeyHeight() {
        for text in ["V", "E"] {
            let attr = NSAttributedString(string: text, attributes: [.font: MenuBarStatusIcon.glyphFont])
            let ink = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(attr), .useGlyphPathBounds)
            XCTAssertGreaterThanOrEqual(ink.height / MenuBarStatusIcon.frameRect.height, 0.6, text)
            XCTAssertLessThanOrEqual(ink.height / MenuBarStatusIcon.frameRect.height, 0.7, text)
        }
    }

    private func render2x(_ image: NSImage) throws -> NSBitmapImageRep {
        let w = Int(MenuBarStatusIcon.size.width * 2)
        let h = Int(MenuBarStatusIcon.size.height * 2)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        rep.size = MenuBarStatusIcon.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        image.draw(in: NSRect(origin: .zero, size: MenuBarStatusIcon.size))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func peakAlpha(_ rep: NSBitmapImageRep) -> CGFloat {
        var peak: CGFloat = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                peak = max(peak, rep.colorAt(x: x, y: y)?.alphaComponent ?? 0)
            }
        }
        return peak
    }

    private func alphaCoverage(_ rep: NSBitmapImageRep) -> Double {
        var opaque = 0
        let total = rep.pixelsWide * rep.pixelsHigh
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.25 {
                    opaque += 1
                }
            }
        }
        return Double(opaque) / Double(total)
    }
}
