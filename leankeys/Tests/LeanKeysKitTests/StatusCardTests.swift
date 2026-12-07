import XCTest
@testable import LeanKeysKit

final class StatusCardTests: XCTestCase {
    func testLanguageTitle() {
        XCTAssertEqual(StatusSnapshot(vietnamese: true, blocked: false, blockingApp: nil).languageTitle, "Tiếng Việt")
        XCTAssertEqual(StatusSnapshot(vietnamese: false, blocked: false, blockingApp: nil).languageTitle, "English")
    }

    /// No automatic switching any more: the card shows the language and, when blocked, the warning. Nothing else.
    func testCardHasNoAutoSwitchLine() {
        let snapshot = StatusSnapshot(vietnamese: true, blocked: false, blockingApp: nil)
        XCTAssertNil(snapshot.warningLine)
        XCTAssertEqual(snapshot.languageTitle, "Tiếng Việt")
    }

    func testWarningLine() {
        XCTAssertEqual(StatusSnapshot(vietnamese: true, blocked: true, blockingApp: "1Password").warningLine, "⚠︎ 1Password đang chặn gõ tiếng Việt")
        XCTAssertEqual(StatusSnapshot(vietnamese: true, blocked: true, blockingApp: nil).warningLine, "⚠︎ Một ứng dụng đang chặn gõ tiếng Việt")
        XCTAssertNil(StatusSnapshot(vietnamese: true, blocked: false, blockingApp: "1Password").warningLine)
    }

    func testWarningLineDisplayDropsGlyphOnlyForRender() {
        // The copy keeps the glyph; the orange triangle symbol replaces it on screen.
        XCTAssertEqual(WarningLine.displayText(for: "⚠︎ 1Password đang chặn gõ tiếng Việt"), "1Password đang chặn gõ tiếng Việt")
        XCTAssertEqual(WarningLine.displayText(for: "Vikey không hỗ trợ VNI — đang dùng Gõ Nhanh"), "Vikey không hỗ trợ VNI — đang dùng Gõ Nhanh")
    }

    func testWarningIsReadAsAWarningWithANextStep() {
        // Copy audit D3/D5: the triangle is hidden from VoiceOver, so the label says "Cảnh báo"; the tooltip says what to do.
        XCTAssertEqual(WarningLine.accessibilityText(for: "⚠︎ 1Password đang chặn gõ tiếng Việt"),
                       "Cảnh báo: 1Password đang chặn gõ tiếng Việt")
        XCTAssertTrue(StatusSnapshot.warningHelp.contains("Rời ô đó"))
    }

    func testStatusItemAccessibilityLabel() {
        // Copy audit J3: the drawn V/E icon has no description of its own.
        XCTAssertEqual(StatusItemAccessibility.label(blocked: false, iconText: "V"), "LeanKeys: Tiếng Việt")
        XCTAssertEqual(StatusItemAccessibility.label(blocked: false, iconText: "E"), "LeanKeys: English")
        XCTAssertEqual(StatusItemAccessibility.label(blocked: false, iconText: "あ"), "LeanKeys: bàn phím khác")
        XCTAssertEqual(StatusItemAccessibility.label(blocked: true, iconText: ""),
                       "LeanKeys: tạm dừng, một ô mật khẩu đang chặn gõ tiếng Việt")
    }
}
