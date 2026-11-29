import AppKit
import XCTest
@testable import LeanKeysKit

private final class FakeOracle: SpellingOracle {
    var wrong: [String: Set<String>] = ["vi": [], "en": []]
    var table: [String: [String: [String]]] = ["vi": [:], "en": [:]]
    private(set) var askedOnMain = false
    func isMisspelled(_ word: String, language: String) -> Bool {
        if Thread.isMainThread { askedOnMain = true }
        return wrong[language]?.contains(word.lowercased()) == true
    }
    func guesses(_ word: String, language: String) -> [String] { table[language]?[word.lowercased()] ?? [] }
}

final class SpellingCaretTests: XCTestCase {
    private func row(_ text: String, kind: PredictionKind = .correction) -> PredictionCandidate {
        PredictionCandidate(id: "fix:\(text)", display: text, insertion: text + " ", deleteCount: 6, kind: kind, score: 0)
    }

    private func make(wrong: [String] = ["khogn"], guesses: [String: [String]] = ["khogn": ["không"]],
                      enabled: Bool = false, spelling: Bool? = true, oracle: FakeOracle = FakeOracle())
        -> (PredictionController, EngineRouter, () -> Void) {
        _ = NSApplication.shared
        let suite = "SpellingCaretTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        if let spelling { defaults.set(spelling, forKey: PredictionController.spellingEnabledKey) }
        oracle.wrong = ["vi": Set(wrong), "en": Set(wrong)]
        oracle.table = ["vi": guesses, "en": [:]]
        let checker = SpellingChecker(oracle: oracle, keepWord: { _ in false }, kept: SpellingKeptWords())
        let c = PredictionController(defaults: defaults, personal: PersonalPredictionModel(store: nil),
                                     corpus: BuiltInPredictionCorpus(data: .bundled), dictionary: nil,
                                     onLearnerQueue: { $0() }, onMain: { $0() }, spelling: checker,
                                     isLearnedName: { _ in false })
        c.setEnabled(enabled)
        c.caretAnchor = { CaretLocator.CaretAnchor(rect: CGRect(x: 300, y: 400, width: 2, height: 18), isFieldFallback: false) }
        let router = EngineRouter(defaults: defaults, makeVikey: { nil })
        return (c, router, { c.hide(); defaults.removePersistentDomain(forName: suite) })
    }

    private func refresh(_ c: PredictionController, _ router: EngineRouter, afterSpace: Bool) {
        c.refreshNow(router: router, bundleID: "com.apple.TextEdit", isVietnamese: true, atWordStartAfterSpace: afterSpace)
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    }

    func testFindMidWordAndAfterBreak() {
        XCTAssertEqual(SpellingCaretWord.find(currentWord: "khogn", typedTail: "đi khogn"),
                       SpellingCaretWord(word: "khogn", trailing: ""))
        XCTAssertEqual(SpellingCaretWord.find(currentWord: "", typedTail: "đi khogn "),
                       SpellingCaretWord(word: "khogn", trailing: " "))
        XCTAssertEqual(SpellingCaretWord.find(currentWord: "", typedTail: "khogn, "),
                       SpellingCaretWord(word: "khogn", trailing: ", "))
        XCTAssertNil(SpellingCaretWord.find(currentWord: "đi", typedTail: "đi"))
        XCTAssertNil(SpellingCaretWord.find(currentWord: "", typedTail: ""))
        XCTAssertNil(SpellingCaretWord.find(currentWord: "", typedTail: "a "), "a one-letter word is not checked")
        XCTAssertNil(SpellingCaretWord.find(currentWord: "", typedTail: "khogn    "), "more than three break characters")
    }

    func testUrlAndEmailTailsAreNotChecked() {
        XCTAssertNil(SpellingCaretWord.find(currentWord: "", typedTail: "gov.vn "))
        XCTAssertNil(SpellingCaretWord.find(currentWord: "", typedTail: "an@vidu.vn "))
        XCTAssertEqual(SpellingCaretWord.find(currentWord: "", typedTail: "đi khogn, "),
                       SpellingCaretWord(word: "khogn", trailing: ", "))
    }

    func testRowAfterCommaKeepsTheBreak() {
        let (c, router, done) = make()
        defer { done() }
        for ch in "khogn, " { router.mirror.typed(ch) }
        refresh(c, router, afterSpace: true)
        XCTAssertEqual(c.currentCandidates.first?.deleteCount, 7)
        XCTAssertEqual(c.currentCandidates.first?.insertion, "không, ")
    }

    func testWordAfterDotIsNotCheckedMidWord() {
        let (c, router, done) = make(wrong: ["vnn"], guesses: ["vnn": ["vân"]])
        defer { done() }
        for ch in "gov.vnn" { router.mirror.typed(ch) }
        refresh(c, router, afterSpace: false)
        XCTAssertFalse(c.isVisible)
    }

    func testCorrectionRowsReplaceCompletionsWhenWordIsWrong() {
        let (c, router, done) = make()
        defer { done() }
        for ch in "khogn " { router.mirror.typed(ch) }
        refresh(c, router, afterSpace: true)
        XCTAssertTrue(c.isVisible)
        XCTAssertFalse(c.currentCandidates.isEmpty)
        for row in c.currentCandidates {
            XCTAssertEqual(row.kind, .correction)
            XCTAssertEqual(row.deleteCount, 6)
        }
        XCTAssertEqual(c.currentCandidates.first?.insertion, "không ")
    }

    func testCacheMissDoesNotAskTheCheckerOnMainAndRowsAppearAfterTheLookup() {
        let oracle = FakeOracle()
        let (c, router, done) = make(oracle: oracle)
        defer { done() }
        for ch in "khogn " { router.mirror.typed(ch) }
        c.refreshNow(router: router, bundleID: "com.apple.TextEdit", isVietnamese: true, atWordStartAfterSpace: true)
        XCTAssertFalse(oracle.askedOnMain, "main only reads the cache")
        XCTAssertFalse(c.isVisible, "a pending lookup counts as not wrong")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertFalse(oracle.askedOnMain)
        XCTAssertEqual(c.currentCandidates.first?.insertion, "không ")
    }

    func testCorrectWordOnCacheMissDoesNotRefreshTwice() {
        let (c, router, done) = make()
        defer { done() }
        for ch in "không " { router.mirror.typed(ch) }
        c.refreshNow(router: router, bundleID: "com.apple.TextEdit", isVietnamese: true, atWordStartAfterSpace: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(c.refreshRunCount, 1)
        let (c2, router2, done2) = make()
        defer { done2() }
        for ch in "khogn " { router2.mirror.typed(ch) }
        c2.refreshNow(router: router2, bundleID: "com.apple.TextEdit", isVietnamese: true, atWordStartAfterSpace: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(c2.refreshRunCount, 2, "a wrong word reruns once with the answer")
    }

    func testLookupResultAfterAnotherKeyIsDropped() {
        let (c, router, done) = make()
        defer { done() }
        for ch in "khogn " { router.mirror.typed(ch) }
        c.refreshNow(router: router, bundleID: "com.apple.TextEdit", isVietnamese: true, atWordStartAfterSpace: true)
        c.hide()  // a hide (or key) between the miss and the answer
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertFalse(c.isVisible)
    }

    func testCorrectionListUsesA250msTabSettle() {
        let (c, _, done) = make()
        defer { done() }
        var t: CFAbsoluteTime = 100
        let anchor = CaretLocator.CaretAnchor(rect: CGRect(x: 300, y: 400, width: 2, height: 18), isFieldFallback: false)
        c.presentForTesting([row("không")], anchor: anchor, clock: { t })
        t = 100.2
        XCTAssertEqual(c.handleListKey(.tab), .passAndHide, "200 ms is too soon for a correction")
        t = 101  // the list hid; a new one shows at 101
        c.presentForTesting([row("không")], anchor: anchor, clock: { t })
        t = 101.3
        XCTAssertEqual(c.handleListKey(.tab), .accept(0))
        // Other rows keep the 120 ms settle.
        t = 102
        c.presentForTesting([row("khác", kind: .word)], anchor: anchor, clock: { t })
        t = 102.15
        XCTAssertEqual(c.handleListKey(.tab), .accept(0))
    }

    func testCorrectionsWorkWhilePredictionsAreOn() {
        let (c, router, done) = make(enabled: true)
        defer { done() }
        for ch in "khogn " { router.mirror.typed(ch) }
        refresh(c, router, afterSpace: true)
        XCTAssertEqual(c.currentCandidates.map(\.kind), [.correction], "rows are only corrections")
    }

    func testCorrectWordGivesNoRows() {
        let (c, router, done) = make()
        defer { done() }
        for ch in "không " { router.mirror.typed(ch) }
        refresh(c, router, afterSpace: true)
        XCTAssertFalse(c.isVisible)
    }

    func testWrongWordWithNoGuessesGivesNoRowsWhenPredictionsAreOff() {
        let (c, router, done) = make(guesses: [:])
        defer { done() }
        for ch in "khogn " { router.mirror.typed(ch) }
        refresh(c, router, afterSpace: true)
        XCTAssertFalse(c.isVisible)
    }

    func testSpellingOffGivesNoRows() {
        let (c, router, done) = make(spelling: false)
        defer { done() }
        for ch in "khogn " { router.mirror.typed(ch) }
        refresh(c, router, afterSpace: true)
        XCTAssertFalse(c.isVisible)
    }

    func testCorrectionRowsWaitForPause() {
        XCTAssertFalse(SuggestionPause.showsAtOnce([row("không")]))
    }

    func testGatePassesCorrectionsUpToThree() {
        let rows = ["a1", "a2", "a3", "a4"].map { row($0) }
        let query = PredictionQuery(previousWords: [], currentWord: "", followsNonSpaceBreak: false,
                                    atWordStartAfterSpace: true, isVietnamese: true, shortcuts: [])
        let out = SuggestionGate.apply(rows, phase: .next, query: query)
        XCTAssertEqual(out.map(\.display), ["a1", "a2", "a3"])
    }

    func testEnterWithoutSelectionPasses() {
        _ = NSApplication.shared
        let (c, _, done) = make()
        defer { done() }
        let anchor = CaretLocator.CaretAnchor(rect: CGRect(x: 300, y: 400, width: 2, height: 18), isFieldFallback: false)
        c.presentForTesting([row("không")], anchor: anchor, clock: { 100 })
        XCTAssertTrue(c.isVisible)
        XCTAssertNil(c.selectedIndex)
        let action = c.handleListKey(.enter)
        XCTAssertTrue(action == .passAndHide || action == .pass, "\(action)")
    }

    func testSpellingDefaultsOn() {
        let (c, _, done) = make(spelling: nil)
        defer { done() }
        XCTAssertTrue(c.spellingEnabled)
        XCTAssertTrue(c.wantsRefresh)
        c.setSpellingEnabled(false)
        XCTAssertFalse(c.spellingEnabled)
        XCTAssertFalse(c.wantsRefresh)
        c.setEnabled(true)
        XCTAssertTrue(c.wantsRefresh)
    }

    func testKeptAfterDoubleBackspace() {
        SpellingKeptWords.shared.removeAll()
        defer { SpellingKeptWords.shared.removeAll() }
        UndoLearning.noteKeptWord(kind: 1, reverse: false, before: "lopx")
        UndoLearning.noteKeptWord(kind: 0, reverse: true, before: "tuyx")
        XCTAssertFalse(SpellingKeptWords.shared.contains("lopx"))
        XCTAssertFalse(SpellingKeptWords.shared.contains("tuyx"))
        UndoLearning.noteKeptWord(kind: 0, reverse: false, before: "khogn")
        XCTAssertTrue(SpellingKeptWords.shared.contains("khogn"))
    }
}
