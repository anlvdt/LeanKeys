import ApplicationServices
import CoreGraphics
@testable import LeanKeysKit
import XCTest

/// Where the suggestion list goes. The AX values are the ones real apps returned on 2026-11-29 (single 1728×1117 display,
/// Quartz coordinates, collapsed caret), read without typing: see `CaretLocator.anchor`.
final class CaretPlacementTests: XCTestCase {
    private let screenH: CGFloat = 1117
    private lazy var screens = [CGRect(x: 0, y: 0, width: 1728, height: screenH)]

    private func anchor(role: String? = "AXTextArea", range: CGRect?, marker: CGRect? = nil,
                        element: CGRect?) -> CaretLocator.CaretAnchor? {
        CaretLocator.anchor(role: role, rangeBounds: range, markerBounds: { marker }, elementFrame: element,
                            screens: screens, primaryScreenHeight: screenH)
    }

    private func cocoa(_ quartz: CGRect) -> CGRect {
        CaretLocator.cocoaRect(fromQuartz: quartz, primaryScreenHeight: screenH)
    }

    // MARK: - Real app answers

    /// Antigravity (Electron) chat box: the range answer is a zero rect, and the text-marker answer is the whole
    /// 1193×63 field. That field rect used to pass as the caret, so the list sat at the field's left edge.
    func testElectronWholeFieldMarkerIsNotTakenForTheCaret() {
        let field = CGRect(x: 490, y: 958, width: 1193, height: 63)
        XCTAssertFalse(CaretLocator.isPlausibleCaretRect(field, element: field, screens: screens))

        let a = anchor(range: CGRect(x: 0, y: 1117, width: 0, height: 0), marker: field, element: field)
        XCTAssertEqual(a?.isFieldFallback, true)
        // Fallback sits on the field's bottom edge, so the list opens just under the box, not over its text.
        XCTAssertEqual(a?.rect, cocoa(CGRect(x: 502, y: 1001, width: 2, height: 20)))
    }

    func testChromeEmptyTextareaZeroRectFallsBackToTheField() {
        let field = CGRect(x: 98, y: 547, width: 665, height: 68)
        let bogus = CGRect(x: 58, y: 154, width: 0, height: 0)
        let a = anchor(range: bogus, marker: bogus, element: field)
        XCTAssertEqual(a?.isFieldFallback, true)
        XCTAssertEqual(a?.rect, cocoa(CGRect(x: 110, y: 595, width: 2, height: 20)))
    }

    func testChromeContentEditableUsesTheTextMarkerCaret() {
        let caret = CGRect(x: 212, y: 254, width: 0, height: 18)
        let a = anchor(range: CGRect(x: 0, y: 1117, width: 0, height: 0), marker: caret,
                       element: CGRect(x: 98, y: 229, width: 718, height: 318))
        XCTAssertEqual(a, CaretLocator.CaretAnchor(rect: cocoa(caret), isFieldFallback: false))
    }

    func testGoodRangeCaretsAreKeptAndTheMarkerIsNotAsked() {
        let cases: [(caret: CGRect, field: CGRect)] = [
            (CGRect(x: 188, y: 187, width: 2, height: 13), CGRect(x: 98, y: 159, width: 642, height: 162)), // Safari
            (CGRect(x: 254, y: 263, width: 0, height: 15), CGRect(x: 98, y: 229, width: 745, height: 192)), // Chrome
            (CGRect(x: 104, y: 162, width: 4, height: 12), CGRect(x: 98, y: 159, width: 642, height: 162)), // first char
        ]
        for c in cases {
            var markerAsked = false
            let a = CaretLocator.anchor(role: "AXTextArea", rangeBounds: c.caret,
                                        markerBounds: { markerAsked = true; return nil },
                                        elementFrame: c.field, screens: screens, primaryScreenHeight: screenH)
            XCTAssertEqual(a, CaretLocator.CaretAnchor(rect: cocoa(c.caret), isFieldFallback: false), "\(c)")
            XCTAssertFalse(markerAsked)
        }
    }

    /// A 1×1 hidden textarea, as Monaco (VS Code, Antigravity's editor) keeps at the caret. Chrome's caret rects for its
    /// wrapped text run far below it, off the screen; the old check took them, so the list showed far away.
    func testHiddenOnePixelInputProxyAnchorsAtTheProxy() {
        let proxy = CGRect(x: 358, y: 454, width: 1, height: 1)
        XCTAssertFalse(CaretLocator.isPlausibleCaretRect(CGRect(x: 366, y: 671, width: 0, height: 16), element: proxy,
                                                         screens: screens))
        let a = anchor(range: CGRect(x: 366, y: 1322, width: 0, height: 16), marker: CGRect(x: 58, y: 154, width: 0, height: 0),
                       element: proxy)
        XCTAssertEqual(a, CaretLocator.CaretAnchor(rect: cocoa(CGRect(x: 358, y: 454, width: 2, height: 18)), isFieldFallback: true))

        // Before the text wraps, Chrome's own rect is right at the proxy and is kept.
        let first = CGRect(x: 358, y: 454, width: 0, height: 16)
        XCTAssertEqual(anchor(range: first, element: proxy), CaretLocator.CaretAnchor(rect: cocoa(first), isFieldFallback: false))
    }

    // MARK: - Sanity checks

    func testRectOutsideTheFocusedFieldIsRejected() {
        // Window- or view-relative coordinates: a caret-sized rect nowhere near the field.
        let field = CGRect(x: 500, y: 600, width: 400, height: 30)
        XCTAssertFalse(CaretLocator.isPlausibleCaretRect(CGRect(x: 10, y: 20, width: 2, height: 16),
                                                         element: field, screens: screens))
        let a = anchor(range: CGRect(x: 10, y: 20, width: 2, height: 16), element: field)
        XCTAssertEqual(a?.isFieldFallback, true)
    }

    func testCaretOnThePaddedEdgeOfTheFieldIsKept() {
        let field = CGRect(x: 100, y: 100, width: 300, height: 22)
        XCTAssertTrue(CaretLocator.isPlausibleCaretRect(CGRect(x: 404, y: 102, width: 0, height: 18),
                                                        element: field, screens: screens))
    }

    func testRectOffEveryDisplayIsRejected() {
        XCTAssertFalse(CaretLocator.isPlausibleCaretRect(CGRect(x: 5000, y: 300, width: 2, height: 16),
                                                         element: nil, screens: screens))
        XCTAssertNil(anchor(role: "AXWebArea", range: CGRect(x: 5000, y: 300, width: 2, height: 16), element: nil))
    }

    func testLineOrFieldSizedRectsAreRejected() {
        XCTAssertFalse(CaretLocator.isPlausibleCaretRect(CGRect(x: 347, y: 51, width: 1175, height: 16)))
        XCTAssertFalse(CaretLocator.isPlausibleCaretRect(CGRect(x: 100, y: 100, width: 300, height: 22)))
        XCTAssertTrue(CaretLocator.isPlausibleCaretRect(CGRect(x: 100, y: 100, width: 40, height: 40)), "a wide glyph")
    }

    /// With no caret, a whole web page or a tall editor gives no idea where the caret is: hide rather than open the
    /// list at the page's top-left corner.
    func testNoFallbackForWebAreasOrTallFields() {
        let noCaret = CGRect(x: 0, y: 1117, width: 0, height: 0)
        XCTAssertNil(anchor(role: "AXWebArea", range: noCaret, element: CGRect(x: 58, y: 154, width: 1670, height: 963)))
        XCTAssertNil(anchor(role: "AXTextArea", range: noCaret, element: CGRect(x: 0, y: 60, width: 900, height: 700)))
        XCTAssertNil(anchor(role: "AXGroup", range: nil, element: CGRect(x: 100, y: 100, width: 300, height: 22)))
        XCTAssertEqual(anchor(role: "AXTextField", range: nil, element: CGRect(x: 100, y: 100, width: 300, height: 22))?
            .isFieldFallback, true)
    }

    // MARK: - Panel placement across displays (Cocoa coordinates)

    private let panel = CGSize(width: 260, height: 90)
    private let primary = CandidatePanelController.Display(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
                                                           visible: CGRect(x: 0, y: 0, width: 1728, height: 1084))
    /// External display to the right, shorter, with its own menu bar (25) and a Dock at the bottom (80).
    private let right = CandidatePanelController.Display(frame: CGRect(x: 1728, y: 0, width: 1920, height: 1080),
                                                         visible: CGRect(x: 1728, y: 80, width: 1920, height: 975))
    /// External display to the left and above the primary.
    private let leftUp = CandidatePanelController.Display(frame: CGRect(x: -1920, y: 600, width: 1920, height: 1200),
                                                          visible: CGRect(x: -1920, y: 600, width: 1920, height: 1175))

    func testCaretInASecondaryDisplaysDockStripStaysOnThatDisplay() {
        // Used to match no visible frame and jump to the first display, clamped to its right edge (x 1460).
        let o = CandidatePanelController.panelOrigin(panelSize: panel, caretRect: CGRect(x: 2000, y: 40, width: 2, height: 18),
                                                     displays: [primary, right, leftUp])
        XCTAssertEqual(o.x, 2000)
        XCTAssertTrue(right.visible.contains(CGRect(origin: o, size: panel)))
    }

    func testCaretOnALeftDisplayAboveThePrimary() {
        let o = CandidatePanelController.panelOrigin(panelSize: panel, caretRect: CGRect(x: -1000, y: 1500, width: 2, height: 18),
                                                     displays: [primary, right, leftUp])
        XCTAssertEqual(o, CGPoint(x: -1000, y: 1500 - 90 - 6))
    }

    func testPanelNeverLeavesTheScreenVertically() {
        // Caret just under the top of the visible area: below fits.
        let top = CandidatePanelController.panelOrigin(panelSize: panel, caretRect: CGRect(x: 300, y: 1070, width: 2, height: 14),
                                                       displays: [primary])
        XCTAssertEqual(top.y, 1070 - 90 - 6)
        // A caret rect above the display (bad app answer) used to put the list above the screen.
        let above = CandidatePanelController.panelOrigin(panelSize: panel, caretRect: CGRect(x: 300, y: 3000, width: 2, height: 14),
                                                         displays: [primary])
        XCTAssertEqual(above.y, 1084 - 90 - 8)
    }

    func testCaretOffEveryDisplayUsesTheNearestOne() {
        let o = CandidatePanelController.panelOrigin(panelSize: panel, caretRect: CGRect(x: 4000, y: 500, width: 2, height: 18),
                                                     displays: [primary, right])
        XCTAssertEqual(o.x, 1728 + 1920 - 260 - 8)
        XCTAssertTrue(right.visible.contains(CGRect(origin: o, size: panel)))
    }

    // MARK: - Codex (Electron ProseMirror) losing its caret mid-text

    /// Codex's prompt box, 2026-11-29: the range answer is always (0,1117,0,0); the text-marker answer is the caret
    /// (1373,980,0,23) with text, the whole line (633,977,998,29) when empty, and about 1 read in 20 right after an
    /// edit nothing at all. Without a caret the list went to the box's left edge, while the caret was at the end.
    private let codexBox = CGRect(x: 633, y: 977, width: 998, height: 57)
    private let codexCaret = CGRect(x: 1373, y: 980, width: 0, height: 23)
    private let zeroRange = CGRect(x: 0, y: 1117, width: 0, height: 0)

    private func codex(marker: CGRect?, location: Int?, memory: CaretLocator.CaretMemory) -> CaretLocator.CaretAnchor? {
        CaretLocator.anchor(role: "AXTextArea", rangeBounds: zeroRange, markerBounds: { marker }, elementFrame: codexBox,
                            screens: screens, primaryScreenHeight: screenH, caretLocation: location, memory: memory)
    }

    func testCodexLostCaretMidTextUsesTheRecentCaret() {
        let memory = CaretLocator.CaretMemory(seenCaret: true, recent: codexCaret)
        for marker in [nil, CGRect(x: 633, y: 977, width: 998, height: 29)] {
            XCTAssertEqual(codex(marker: marker, location: 77, memory: memory),
                           CaretLocator.CaretAnchor(rect: cocoa(codexCaret), isFieldFallback: false))
        }
    }

    func testCodexLostCaretWithNoRecentCaretHidesTheList() {
        XCTAssertNil(codex(marker: nil, location: 77, memory: CaretLocator.CaretMemory(seenCaret: true, recent: nil)))
    }

    func testFieldThatNeverShowedACaretKeepsTheFieldFallback() {
        let a = codex(marker: nil, location: 77, memory: CaretLocator.CaretMemory())
        XCTAssertEqual(a?.isFieldFallback, true)
        XCTAssertEqual(a?.rect, cocoa(CGRect(x: 645, y: 1014, width: 2, height: 20)))
    }

    func testCaretAtTheStartKeepsTheFieldFallback() {
        // Empty box (whole-line marker) or caret at 0: the left edge is where the caret is.
        let memory = CaretLocator.CaretMemory(seenCaret: true, recent: codexCaret)
        for location in [0, nil] as [Int?] {
            XCTAssertEqual(codex(marker: CGRect(x: 633, y: 977, width: 998, height: 29), location: location,
                                 memory: memory)?.isFieldFallback, true)
        }
    }

    func testAReportedCaretWinsOverTheRecentOne() {
        let now = CGRect(x: 1400, y: 980, width: 0, height: 23)
        XCTAssertEqual(codex(marker: now, location: 78, memory: CaretLocator.CaretMemory(seenCaret: true, recent: codexCaret)),
                       CaretLocator.CaretAnchor(rect: cocoa(now), isFieldFallback: false))
    }

    func testRecentCaretOutsideTheFieldIsNotUsed() {
        // The box moved or another field took its place: an old caret that is not inside it is no anchor.
        let memory = CaretLocator.CaretMemory(seenCaret: true, recent: CGRect(x: 100, y: 200, width: 0, height: 23))
        XCTAssertNil(codex(marker: nil, location: 77, memory: memory))
    }

    func testCaretMemoryIsPerElementAndExpires() {
        let store = CaretLocator.CaretMemoryStore()
        let a = AXUIElementCreateApplication(1), b = AXUIElementCreateApplication(2)
        XCTAssertFalse(store.recall(element: a, now: 10).seenCaret)
        store.remember(element: a, quartz: codexCaret, now: 10)
        XCTAssertEqual(store.recall(element: a, now: 11).recent, codexCaret)
        XCTAssertFalse(store.recall(element: b, now: 11).seenCaret)
        let old = store.recall(element: a, now: 10 + CaretLocator.recentCaretLifetime + 0.1)
        XCTAssertTrue(old.seenCaret)
        XCTAssertNil(old.recent)
    }

    func testQuartzCocoaRoundTrip() {
        XCTAssertEqual(CaretLocator.quartzRect(fromCocoa: cocoa(codexCaret), primaryScreenHeight: screenH), codexCaret)
    }
}
