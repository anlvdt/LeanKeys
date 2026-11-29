import AppKit
import XCTest
@testable import LeanKeysKit

/// Spreadsheets keep Tab and ↓ for moving between cells, so the suggestion list never shows there.
final class SpreadsheetsTests: XCTestCase {
    func testSpreadsheetAppsHideTheList() {
        XCTAssertTrue(Spreadsheets.hidesList(bundleID: "com.microsoft.Excel"))
        XCTAssertTrue(Spreadsheets.hidesList(bundleID: "com.apple.iWork.Numbers"))
        for other in ["com.microsoft.Word", "com.apple.iWork.Pages", "com.apple.TextEdit", "com.google.Chrome"] {
            XCTAssertFalse(Spreadsheets.hidesList(bundleID: other), other)
        }
        XCTAssertFalse(Spreadsheets.hidesList(bundleID: nil))
    }

    func testGoogleSheetsCellEditorIsACell() {
        XCTAssertTrue(Spreadsheets.isWebCellEditor(domClasses: ["cell-input", "editable"]))
        XCTAssertFalse(Spreadsheets.isWebCellEditor(domClasses: ["ProseMirror"]))
        XCTAssertFalse(Spreadsheets.isWebCellEditor(domClasses: []))
    }

    // MARK: Controller

    private final class SilentSource: AsyncPredictionSource {
        var requests = 0
        func request(text: String, vietnamese: Bool, completion: @escaping ([String]) -> Void) {
            requests += 1
            completion(["được", "đứng"])
        }
    }

    private func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func visibleAfterTyping(in bundleID: String) -> Bool {
        _ = NSApplication.shared
        let suite = "SpreadsheetsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let c = PredictionController(defaults: defaults, personal: PersonalPredictionModel(store: nil),
                                     corpus: BuiltInPredictionCorpus(data: .bundled), dictionary: nil,
                                     onLearnerQueue: { $0() }, onMain: { $0() }, quickType: SilentSource())
        c.setEnabled(true)
        c.caretAnchor = { CaretLocator.CaretAnchor(rect: CGRect(x: 300, y: 400, width: 2, height: 18), isFieldFallback: false) }
        let router = EngineRouter(defaults: defaults, makeVikey: { nil })
        for ch in "anh đư" { router.mirror.typed(ch) }
        c.refreshNow(router: router, bundleID: bundleID, isVietnamese: true, atWordStartAfterSpace: false)
        spin(PredictionController.quickTypeWait + 0.03)
        defer { c.hide() }
        return c.isVisible
    }

    func testListShowsInTextEditButNotInExcelOrNumbers() {
        XCTAssertTrue(visibleAfterTyping(in: "com.apple.TextEdit"), "control: the same typing shows the list")
        XCTAssertFalse(visibleAfterTyping(in: "com.microsoft.Excel"))
        XCTAssertFalse(visibleAfterTyping(in: "com.apple.iWork.Numbers"))
    }
}
