import Combine
import SwiftUI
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

/// Crash 2026-12-07 (1.20): SwiftUI pushed each tab's min/max size into the window while `resizeWindow` animated it,
/// until AppKit threw "more Update Constraints in Window passes than there are views". The controller sizes the window
/// itself, so no tab's hosting controller may size it too.
@MainActor
final class SettingsWindowSizingTests: XCTestCase {
    func testNoTabLetsSwiftUISizeTheWindow() {
        let empty = AnyView(EmptyView())
        let content = SettingsTabController.Content(
            typing: empty, snippets: empty, apps: empty, about: empty, versionBadge: empty)
        let controller = SettingsTabController(content: content, requests: Empty().eraseToAnyPublisher())
        XCTAssertEqual(controller.tabViewItems.count, SettingsPage.allCases.count)
        for item in controller.tabViewItems {
            let host = item.viewController as? NSHostingController<SettingsPageContainer>
            XCTAssertNotNil(host, item.label)
            XCTAssertEqual(host?.sizingOptions, [], item.label)
        }
    }

    func testControllerDeallocatesCleanly() {
        let empty = AnyView(EmptyView())
        let content = SettingsTabController.Content(
            typing: empty, snippets: empty, apps: empty, about: empty, versionBadge: empty)
        weak var weakController: SettingsTabController?
        autoreleasepool {
            let controller = SettingsTabController(content: content, requests: Empty().eraseToAnyPublisher())
            weakController = controller
            _ = controller.view
        }
        XCTAssertNil(weakController)
    }
}

/// Each tab is as tall as its content, so a scroll bar only shows when the content is taller than the screen.
final class SettingsWindowFitTests: XCTestCase {
    func testFitsTheContentWhenItFitsOnScreen() {
        XCTAssertEqual(SettingsTabController.fittedContentHeight(documentHeight: 607.4, fallback: 612, maxHeight: 900), 608)
    }

    func testStopsAtTheScreenSoOnlyThenItScrolls() {
        XCTAssertEqual(SettingsTabController.fittedContentHeight(documentHeight: 1400, fallback: 612, maxHeight: 900), 900)
    }

    func testUsesTheFallbackBeforeTheContentIsLaidOut() {
        XCTAssertEqual(SettingsTabController.fittedContentHeight(documentHeight: nil, fallback: 430, maxHeight: 900), 430)
        XCTAssertEqual(SettingsTabController.fittedContentHeight(documentHeight: 0, fallback: 430, maxHeight: 900), 430)
    }

    func testNeverShorterThanTheMinimum() {
        XCTAssertEqual(SettingsTabController.fittedContentHeight(documentHeight: 120, fallback: 612, maxHeight: 900), 300)
    }
}
