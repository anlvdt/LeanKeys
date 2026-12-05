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
            XCTAssertEqual(image.size, NSSize(width: 20, height: 15))
        }
    }

    /// Every state draws the same thin frame with a letter: similar, light ink, and V and E still differ.
    func testAllStatesShareOneLightFrame() throws {
        let v = alphaCoverage(try render2x(MenuBarStatusIcon.image(text: "V", active: true)))
        let e = alphaCoverage(try render2x(MenuBarStatusIcon.image(text: "E", active: false)))
        let lock = alphaCoverage(try render2x(MenuBarStatusIcon.secureInputImage()))

        for fill in [v, e, lock] {
            XCTAssertGreaterThan(fill, 0.15)
            XCTAssertLessThan(fill, 0.45)
        }
        XCTAssertLessThan(abs(v - e), 0.08)
        XCTAssertNotEqual(
            try render2x(MenuBarStatusIcon.image(text: "V", active: true)).tiffRepresentation,
            try render2x(MenuBarStatusIcon.image(text: "E", active: true)).tiffRepresentation
        )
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
