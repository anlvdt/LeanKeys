import XCTest
@testable import LeanKeysKit

final class SettingsRootTests: XCTestCase {
    func testPagesInOrder() {
        XCTAssertEqual(SettingsPage.allCases.map(\.title), ["Gõ", "Gõ tắt", "Ứng dụng", "Giới thiệu"])
    }

    func testSymbols() {
        XCTAssertEqual(SettingsPage.allCases.map(\.symbol),
                       ["keyboard", "text.badge.plus", "square.grid.2x2", "info.circle"])
    }

    func testLegacyMapping() {
        XCTAssertEqual(SettingsPage(legacyRawValue: "Cài đặt"), .typing)
        XCTAssertEqual(SettingsPage(legacyRawValue: "Nâng cao"), .typing)
        XCTAssertEqual(SettingsPage(legacyRawValue: "Giới thiệu"), .about)
        XCTAssertNil(SettingsPage(legacyRawValue: "x"))
    }

    /// About shows the version itself, so only the other tabs carry the version footer.
    func testEveryTabButAboutHasTheVersionFooter() {
        XCTAssertEqual(SettingsPage.allCases.filter(\.showsFooter), [], "the version and update button live in Giới thiệu")
    }
}
