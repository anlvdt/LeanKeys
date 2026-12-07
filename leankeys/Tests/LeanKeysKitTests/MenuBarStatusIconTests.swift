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

    /// Vietnamese on and the Secure Input lock are a solid slate with the letter cut out; English is a thin outline,
    /// faded. Fill tells the state, so "on" never looks like "off".
    func testOnIsASolidSlateAndOffIsAFadedOutline() throws {
        let v = try render2x(MenuBarStatusIcon.image(text: "V", active: true))
        let e = try render2x(MenuBarStatusIcon.image(text: "E", active: false))
        let lock = try render2x(MenuBarStatusIcon.secureInputImage())

        XCTAssertGreaterThan(alphaCoverage(v), 0.45)
        XCTAssertGreaterThan(alphaCoverage(lock), 0.45)
        XCTAssertLessThan(alphaCoverage(e), 0.30)
        XCTAssertGreaterThan(peakAlpha(v), 0.95)
        XCTAssertLessThan(peakAlpha(e), 0.7)
        // The lock is cut out of the slate: the centre of the key is not solid.
        XCTAssertLessThan(alphaCoverage(lock), alphaCoverage(try render2x(MenuBarStatusIcon.image(text: "", active: true))))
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
