import XCTest
@testable import LeanKeysKit

final class TerminalVietnameseSectionTests: XCTestCase {
    /// Only terminals installed on this Mac are listed, by display name.
    func testListsOnlyInstalledTerminals() {
        let installed = ["com.mitchellh.ghostty": URL(fileURLWithPath: "/Applications/Ghostty.app"),
                         "com.apple.Terminal": URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                         "com.raphaelamorim.rio": URL(fileURLWithPath: "/Applications/Rio.app"),
                         "com.termius-dmg.mac": URL(fileURLWithPath: "/Applications/Termius.app")]
        let rows = TerminalVietnameseSection.installedTerminals(appURL: { installed[$0] })
        XCTAssertEqual(Set(rows.map(\.bundleID)), Set(installed.keys))
        XCTAssertEqual(rows.map(\.name), rows.map(\.name).sorted(), "sorted by name")
        XCTAssertTrue(rows.allSatisfy { !$0.name.isEmpty })
    }

    func testNoTerminalInstalledListsNothing() {
        XCTAssertTrue(TerminalVietnameseSection.installedTerminals(appURL: { _ in nil }).isEmpty)
    }

    func testCopy() {
        XCTAssertEqual(TerminalVietnameseSection.title, "Gõ tiếng Việt trong Terminal")
        XCTAssertEqual(TerminalVietnameseSection.note,
                       "Tắt tiếng Việt trước khi gõ mật khẩu (sudo, ssh).")
    }
}

final class RemoteVietnameseSectionTests: XCTestCase {
    /// Only remote-control clients installed on this Mac are listed; nothing else, even if installed.
    func testListsOnlyInstalledRemotes() {
        let installed = ["dev.macviewer.app": URL(fileURLWithPath: "/Applications/MacViewer.app"),
                         "com.teamviewer.TeamViewer": URL(fileURLWithPath: "/Applications/TeamViewer.app"),
                         "com.apple.Notes": URL(fileURLWithPath: "/System/Applications/Notes.app")]
        let rows = RemoteVietnameseSection.installedRemotes(appURL: { installed[$0] })
        XCTAssertEqual(Set(rows.map(\.bundleID)), ["dev.macviewer.app", "com.teamviewer.TeamViewer"])
        XCTAssertEqual(rows.map(\.name), rows.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    func testCopyWarnsAboutPasswordsAndDoubleComposing() {
        XCTAssertEqual(RemoteVietnameseSection.title, "Gõ tiếng Việt khi điều khiển máy khác")
        XCTAssertTrue(RemoteVietnameseSection.note.contains("mật khẩu"))
        XCTAssertTrue(RemoteVietnameseSection.note.contains("lặp dấu"))
    }

    /// One installed app is a single sentence row (no header to repeat it); several are listed by name.
    func testRowLabelIsASentenceOnlyForASingleApp() {
        XCTAssertEqual(VietnameseAppsCard.rowLabel("Terminal", count: 1), "Gõ tiếng Việt trong Terminal")
        XCTAssertEqual(VietnameseAppsCard.rowLabel("iTerm", count: 2), "iTerm")
    }
}
