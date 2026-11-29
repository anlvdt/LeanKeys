import XCTest
@testable import LeanKeysKit

final class SpellingHoverTests: XCTestCase {
    private let a = SpellingMark(range: NSRange(location: 0, length: 5), word: "khogn",
                                 rect: CGRect(x: 100, y: 100, width: 40, height: 18))
    private let b = SpellingMark(range: NSRange(location: 10, length: 5), word: "trơif",
                                 rect: CGRect(x: 200, y: 100, width: 40, height: 18))
    private var marks: [SpellingMark] { [a, b] }
    private let onA = CGPoint(x: 110, y: 110)
    private let onB = CGPoint(x: 210, y: 110)
    private let away = CGPoint(x: 500, y: 500)

    func testDwellShowsAfter300ms() {
        var h = SpellingHover()
        XCTAssertEqual(h.mouse(at: onA, now: 10, marks: marks, overPanel: false), .none)
        XCTAssertEqual(h.tick(now: 10.2), .none)
        XCTAssertEqual(h.tick(now: 10.31), .show(index: 0))
        XCTAssertEqual(h.tick(now: 10.5), .none)
    }

    func testMoveOffHidesAfter300msUnlessOverPanel() {
        var h = SpellingHover()
        _ = h.mouse(at: onA, now: 10, marks: marks, overPanel: false)
        XCTAssertEqual(h.tick(now: 10.31), .show(index: 0))
        _ = h.mouse(at: away, now: 11, marks: marks, overPanel: false)
        XCTAssertEqual(h.tick(now: 11.2), .none)
        XCTAssertEqual(h.tick(now: 11.31), .hide)
        XCTAssertEqual(h.tick(now: 12), .none)

        var g = SpellingHover()
        _ = g.mouse(at: onA, now: 10, marks: marks, overPanel: false)
        XCTAssertEqual(g.tick(now: 10.31), .show(index: 0))
        _ = g.mouse(at: away, now: 11, marks: marks, overPanel: false)
        _ = g.mouse(at: away, now: 11.2, marks: marks, overPanel: true)  // reached the list in time
        XCTAssertEqual(g.tick(now: 11.6), .none)
        _ = g.mouse(at: away, now: 12, marks: marks, overPanel: false)
        XCTAssertEqual(g.tick(now: 12.31), .hide)
    }

    func testSwitchingWordRestartsDwell() {
        var h = SpellingHover()
        _ = h.mouse(at: onA, now: 10, marks: marks, overPanel: false)
        _ = h.mouse(at: onB, now: 10.2, marks: marks, overPanel: false)
        XCTAssertEqual(h.tick(now: 10.31), .none)  // dwell on B started at 10.2
        XCTAssertEqual(h.tick(now: 10.51), .show(index: 1))
    }

    func testSwitchingWhileShownShowsOtherWord() {
        var h = SpellingHover()
        _ = h.mouse(at: onA, now: 10, marks: marks, overPanel: false)
        XCTAssertEqual(h.tick(now: 10.31), .show(index: 0))
        _ = h.mouse(at: onB, now: 11, marks: marks, overPanel: false)
        XCTAssertEqual(h.tick(now: 11.2), .none)
        XCTAssertEqual(h.tick(now: 11.31), .show(index: 1))
        XCTAssertEqual(h.tick(now: 11.9), .none)
    }

    func testResetForgetsEverything() {
        var h = SpellingHover()
        _ = h.mouse(at: onA, now: 10, marks: marks, overPanel: false)
        h.reset()
        XCTAssertEqual(h.tick(now: 11), .none)
    }

    func testCaretAfterReplace() {
        let word = NSRange(location: 10, length: 5)
        XCTAssertEqual(SpellingReplacer.caretAfter(caret: 3, replaced: word, newLength: 8), 3)    // before
        XCTAssertEqual(SpellingReplacer.caretAfter(caret: 10, replaced: word, newLength: 8), 10)  // at the start
        XCTAssertEqual(SpellingReplacer.caretAfter(caret: 20, replaced: word, newLength: 8), 23)  // after, longer
        XCTAssertEqual(SpellingReplacer.caretAfter(caret: 20, replaced: word, newLength: 3), 18)  // after, shorter
        XCTAssertEqual(SpellingReplacer.caretAfter(caret: 15, replaced: word, newLength: 8), 18)  // right after
        XCTAssertEqual(SpellingReplacer.caretAfter(caret: 12, replaced: word, newLength: 8), 18)  // inside: end of new word
    }

    // MARK: - Replacer through a fake

    private final class FakeAX: AXTextAccess {
        var text: String
        var sel: NSRange
        var canSetSelection = true
        var canSetText = true
        var setTextCalls = 0
        var setSelections: [NSRange] = []
        var onRead: (() -> Void)?
        init(text: String, sel: NSRange) { self.text = text; self.sel = sel }
        func string(in range: NSRange) -> String? {
            onRead?()
            let ns = text as NSString
            guard range.location >= 0, NSMaxRange(range) <= ns.length else { return nil }
            return ns.substring(with: range)
        }
        func selection() -> NSRange? { sel }
        func setSelection(_ range: NSRange) -> Bool {
            setSelections.append(range)
            guard canSetSelection else { return false }
            sel = range
            return true
        }
        func setSelectedText(_ new: String) -> Bool {
            setTextCalls += 1
            guard canSetText else { return false }
            text = (text as NSString).replacingCharacters(in: sel, with: new)
            sel = NSRange(location: sel.location + (new as NSString).length, length: 0)
            return true
        }
    }

    private let wordMark = SpellingMark(range: NSRange(location: 4, length: 5), word: "khogn")

    func testReplaceWritesAndRestoresCaret() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        var typed: [String] = []
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0) { typed.append($0); return true }
        XCTAssertEqual(outcome, .written)
        XCTAssertEqual(ax.text, "Tôi không biết")
        XCTAssertEqual(ax.sel, NSRange(location: 14, length: 0))
        XCTAssertTrue(typed.isEmpty)
    }

    func testReplaceRefusesWhenTextChanged() {
        let ax = FakeAX(text: "Tôi khong biết", sel: NSRange(location: 14, length: 0))
        var typed: [String] = []
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0) { typed.append($0); return true }
        XCTAssertEqual(outcome, .stale)
        XCTAssertEqual(ax.setTextCalls, 0)
        XCTAssertTrue(ax.setSelections.isEmpty)
        XCTAssertTrue(typed.isEmpty)
    }

    func testReplaceFallsBackToTyping() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        ax.canSetText = false
        var typed: [String] = []
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0) { text in
            typed.append(text)
            ax.text = (ax.text as NSString).replacingCharacters(in: ax.sel, with: text)  // the app took the keys
            return true
        }
        XCTAssertEqual(outcome, .typed)
        XCTAssertEqual(typed, ["không"])
        XCTAssertEqual(ax.sel, NSRange(location: 14, length: 0))
    }

    func testTypedPathFailsWhenReadBackShowsNoChange() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        ax.canSetText = false
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0) { _ in true }  // typed, nothing happened
        XCTAssertEqual(outcome, .failed)
        XCTAssertEqual(ax.text, "Tôi khogn biết")
        XCTAssertEqual(ax.sel, NSRange(location: 14, length: 0))  // original selection given back
    }

    func testTypedPathRetriesForSlowApp() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        ax.canSetText = false
        var readsAfterTyping = -1
        ax.onRead = {
            guard readsAfterTyping >= 0 else { return }
            readsAfterTyping += 1
            if readsAfterTyping == 2 { ax.text = "Tôi không biết" }  // appears only on the retry
        }
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0) { _ in
            readsAfterTyping = 0
            return true
        }
        XCTAssertEqual(outcome, .typed)
    }

    func testFallbackReturningFalseFails() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        ax.canSetText = false
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0) { _ in false }
        XCTAssertEqual(outcome, .failed)
        XCTAssertEqual(ax.sel, NSRange(location: 14, length: 0))
    }

    func testReplaceFailsWhenSelectionCannotBeSet() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        ax.canSetSelection = false
        var typed: [String] = []
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0) { typed.append($0); return true }
        XCTAssertEqual(outcome, .failed)
        XCTAssertEqual(ax.setTextCalls, 0)
        XCTAssertTrue(typed.isEmpty)
    }

    func testReplaceAbortsWhenTheUserTypedBeforeTheWrite() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0, isStale: { true }) { _ in true }
        XCTAssertEqual(outcome, .stale)
        XCTAssertEqual(ax.setTextCalls, 0)
        XCTAssertEqual(ax.text, "Tôi khogn biết")
    }

    func testReplaceAbortsBeforeTheTypedFallbackWhenTheUserTypedDuringTheWrite() {
        let ax = FakeAX(text: "Tôi khogn biết", sel: NSRange(location: 14, length: 0))
        ax.canSetText = false
        var calls = 0
        var typed: [String] = []
        // Fresh for the first two looks (start, before the write), stale at the fallback.
        let outcome = SpellingReplacer.replace(wordMark, with: "không", access: ax, settle: 0,
                                               isStale: { calls += 1; return calls > 2 }) { typed.append($0); return true }
        XCTAssertEqual(outcome, .stale)
        XCTAssertTrue(typed.isEmpty)
        XCTAssertEqual(ax.sel, NSRange(location: 14, length: 0))
    }

    func testHoverIsShowingOnlyForTheShownWord() {
        var hover = SpellingHover()
        let marks = [SpellingMark(range: NSRange(location: 0, length: 2), word: "ab", rect: CGRect(x: 0, y: 0, width: 10, height: 10))]
        _ = hover.mouse(at: CGPoint(x: 5, y: 5), now: 0, marks: marks, overPanel: false)
        XCTAssertEqual(hover.tick(now: 1), .show(index: 0))
        XCTAssertTrue(hover.isShowing(0))
        hover.reset()
        XCTAssertFalse(hover.isShowing(0))
    }

    /// The hover list takes only clicks, so it shows no key hint; the caret list keeps its hint.
    func testHoverListHasNoKeyHint() {
        XCTAssertNil(CandidatePanelController(hint: nil).hintText)
        XCTAssertEqual(CandidatePanelController().hintText, CandidatePanelController.hint)
    }
}
