import XCTest
@testable import LeanKeysKit

private final class ScanOracle: SpellingOracle {
    let wrong: Set<String>
    init(wrong: Set<String>) { self.wrong = wrong }
    func isMisspelled(_ word: String, language: String) -> Bool { wrong.contains(word.lowercased()) }
    func guesses(_ word: String, language: String) -> [String] { [] }
}

final class SpellingScanTests: XCTestCase {
    private func checker(_ wrong: [String]) -> SpellingChecker {
        SpellingChecker(oracle: ScanOracle(wrong: Set(wrong)), keepWord: { _ in false }, kept: SpellingKeptWords())
    }
    private let context = SpellingContext(preferVietnamese: true)

    func testWrongWordsRangesUTF16() {
        let text = "Tôi khogn biết 😀 trơif"
        let marks = SpellingScan.wrongWords(in: text, offset: 10, caret: nil,
                                            checker: checker(["khogn", "trơif"]), context: context)
        XCTAssertEqual(marks.map(\.word), ["khogn", "trơif"])
        let ns = text as NSString
        for m in marks {
            XCTAssertEqual(ns.substring(with: NSRange(location: m.range.location - 10, length: m.range.length)), m.word)
            XCTAssertEqual(m.rect, .zero)
        }
        // "Tôi " is 4 UTF-16 units; the emoji is 2 units, so "trơif" starts after "Tôi khogn biết 😀 ".
        XCTAssertEqual(marks[0].range, NSRange(location: 14, length: 5))
        XCTAssertEqual(marks[1].range, NSRange(location: 10 + 4 + 5 + 1 + 4 + 1 + 2 + 1, length: 5))
    }

    func testSkipsWordAtCaret() {
        let text = "Tôi khogn biết"
        let caret = ("Tôi khogn" as NSString).length
        let marks = SpellingScan.wrongWords(in: text, offset: 0, caret: caret,
                                            checker: checker(["khogn"]), context: context)
        XCTAssertTrue(marks.isEmpty)
        let other = SpellingScan.wrongWords(in: text, offset: 0, caret: caret + 5,
                                            checker: checker(["khogn"]), context: context)
        XCTAssertEqual(other.map(\.word), ["khogn"])
    }

    func testLimit50() {
        let text = (0..<80).map { _ in "xxxx" }.joined(separator: " ")
        let marks = SpellingScan.wrongWords(in: text, offset: 0, caret: nil, checker: checker(["xxxx"]), context: context)
        XCTAssertEqual(marks.count, 50)
        let few = SpellingScan.wrongWords(in: text, offset: 0, caret: nil, checker: checker(["xxxx"]),
                                          context: context, limit: 3)
        XCTAssertEqual(few.count, 3)
    }

    private func mark(_ rect: CGRect) -> SpellingMark { SpellingMark(range: NSRange(location: 0, length: 3), word: "abc", rect: rect) }
    private let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    private let field = CGRect(x: 100, y: 200, width: 600, height: 300)

    func testPlausibleDropsZeroAndHuge() {
        let good = mark(CGRect(x: 120, y: 230, width: 40, height: 18))
        let bottomLeft = mark(CGRect(x: 0, y: 1117, width: 0, height: 0))
        let wholeField = mark(CGRect(x: 0, y: 1054, width: 1193, height: 63))
        let kept = SpellingScan.plausible([good, good, good, bottomLeft], elementFrame: field, screens: [screen])
        XCTAssertEqual(kept, [good, good, good])
        // A field that is itself the whole-field answer: the 63 pt high rect is dropped, words inside stay.
        let tallField = CGRect(x: 0, y: 1054, width: 1193, height: 63)
        let inside = mark(CGRect(x: 20, y: 1060, width: 40, height: 18))
        XCTAssertEqual(SpellingScan.plausible([inside, inside, inside, wholeField], elementFrame: tallField, screens: [screen]),
                       [inside, inside, inside])
        XCTAssertEqual(SpellingScan.plausible([wholeField, wholeField, inside], elementFrame: tallField, screens: [screen]), [])
    }

    func testPlausibleKeepsOnlyGoodInsideField() {
        let good = mark(CGRect(x: 120, y: 230, width: 40, height: 18))
        let tall = mark(CGRect(x: 120, y: 230, width: 40, height: 63))
        let outside = mark(CGRect(x: 900, y: 230, width: 40, height: 18))
        XCTAssertEqual(SpellingScan.plausible([good, good, good, tall], elementFrame: field, screens: [screen]),
                       [good, good, good])
        XCTAssertEqual(SpellingScan.plausible([good, good, good, outside], elementFrame: field, screens: [screen]),
                       [good, good, good])
        XCTAssertEqual(SpellingScan.plausible([good], elementFrame: field, screens: [CGRect(x: 5000, y: 0, width: 100, height: 100)]), [])
    }

    func testPlausibleDropsAllWhenMostAreBad() {
        let good = mark(CGRect(x: 120, y: 230, width: 40, height: 18))
        let bad = mark(CGRect(x: 0, y: 1117, width: 0, height: 0))
        XCTAssertEqual(SpellingScan.plausible([bad, bad, bad, good], elementFrame: field, screens: [screen]), [])
        // Exactly half bad is allowed.
        XCTAssertEqual(SpellingScan.plausible([bad, good], elementFrame: field, screens: [screen]), [good])
    }

    func testWindowAroundCaret() {
        XCTAssertEqual(SpellingScan.window(textLength: 100, visible: nil, caret: 50), NSRange(location: 0, length: 100))
        XCTAssertEqual(SpellingScan.window(textLength: 20000, visible: nil, caret: 10000, cap: 5000),
                       NSRange(location: 7500, length: 5000))
        XCTAssertEqual(SpellingScan.window(textLength: 20000, visible: nil, caret: 100, cap: 5000),
                       NSRange(location: 0, length: 5000))
        XCTAssertEqual(SpellingScan.window(textLength: 20000, visible: nil, caret: 19990, cap: 5000),
                       NSRange(location: 15000, length: 5000))
        XCTAssertEqual(SpellingScan.window(textLength: 20000, visible: nil, caret: nil, cap: 5000),
                       NSRange(location: 0, length: 5000))
        XCTAssertEqual(SpellingScan.window(textLength: 20000, visible: NSRange(location: 3000, length: 800), caret: 10),
                       NSRange(location: 3000, length: 800))
        XCTAssertEqual(SpellingScan.window(textLength: 20000, visible: NSRange(location: 3000, length: 9000), caret: 10, cap: 5000),
                       NSRange(location: 3000, length: 5000))
        XCTAssertEqual(SpellingScan.window(textLength: 100, visible: NSRange(location: 90, length: 50), caret: nil),
                       NSRange(location: 90, length: 10))
    }

    func testWordCountAndLogLine() {
        XCTAssertEqual(SpellingScan.wordCount(in: "Tôi khogn biết 😀 trơif"), 4)
        XCTAssertEqual(SpellingOverlayController.logLine(words: 120, wrong: 3, ms: 6.2, role: "AXTextArea"),
                       "[spell] scan words=120 wrong=3 ms=6.2 role=AXTextArea")
    }

    func testIsWrapped() {
        let first = CGRect(x: 120, y: 230, width: 40, height: 18)
        XCTAssertFalse(SpellingScan.isWrapped(first: first, last: CGRect(x: 150, y: 231, width: 8, height: 18)))
        XCTAssertTrue(SpellingScan.isWrapped(first: first, last: CGRect(x: 20, y: 250, width: 8, height: 18)))
        XCTAssertFalse(SpellingScan.isWrapped(first: first, last: .zero))
        XCTAssertFalse(SpellingScan.isWrapped(first: .zero, last: first))
        // A zero rect is implausible (counted as bad by `plausible`), never "wrapped".
        let line = mark(first.offsetBy(dx: 0, dy: 0))
        XCTAssertEqual(SpellingScan.plausible([line, mark(.zero), mark(.zero)], elementFrame: field, screens: [screen]), [])
    }
}
