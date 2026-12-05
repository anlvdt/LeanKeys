import XCTest
@testable import LeanKeysKit

final class SettingsRootTests: XCTestCase {
    func testPagesInOrder() {
        XCTAssertEqual(SettingsPage.allCases.map(\.title), ["Gõ", "Gõ tắt", "Ứng dụng"])
    }

    func testSymbols() {
        XCTAssertEqual(SettingsPage.allCases.map(\.symbol),
                       ["keyboard", "text.badge.plus", "square.grid.2x2"])
    }

    func testLegacyMapping() {
        XCTAssertEqual(SettingsPage(legacyRawValue: "Cài đặt"), .typing)
        XCTAssertEqual(SettingsPage(legacyRawValue: "Nâng cao"), .typing)
        XCTAssertEqual(SettingsPage(legacyRawValue: "Giới thiệu"), .typing)
        XCTAssertNil(SettingsPage(legacyRawValue: "x"))
    }
}
