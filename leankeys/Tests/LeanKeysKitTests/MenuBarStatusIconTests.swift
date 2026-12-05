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

    func testActiveSolidKeycapHasHigherInkRatioThanPassiveOutline() throws {
        let activeBitmap = try render2x(MenuBarStatusIcon.image(text: "V", active: true))
        let passiveBitmap = try render2x(MenuBarStatusIcon.image(text: "E", active: false))
        let lockBitmap = try render2x(MenuBarStatusIcon.secureInputImage())

        let activeFill = alphaCoverage(activeBitmap)
        let passiveFill = alphaCoverage(passiveBitmap)
        let lockFill = alphaCoverage(lockBitmap)

        XCTAssertGreaterThan(activeFill, 0.55)
        XCTAssertLessThan(passiveFill, 0.45)
        XCTAssertGreaterThan(passiveFill, 0.15)
        XCTAssertGreaterThan(lockFill, 0.15)
        XCTAssertGreaterThan(activeFill, passiveFill)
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
