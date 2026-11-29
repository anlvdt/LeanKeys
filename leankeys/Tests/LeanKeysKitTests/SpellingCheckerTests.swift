import XCTest
@testable import LeanKeysKit

private final class FakeOracle: SpellingOracle {
    var wrong: [String: Set<String>] = ["vi": [], "en": []]
    var table: [String: [String: [String]]] = ["vi": [:], "en": [:]]
    var hasVietnamese = true
    var calls = 0
    var gate: DispatchSemaphore?
    var entered: DispatchSemaphore?
    func isMisspelled(_ word: String, language: String) -> Bool {
        calls += 1
        entered?.signal()
        gate?.wait()
        return wrong[language]?.contains(word.lowercased()) == true
    }
    func guesses(_ word: String, language: String) -> [String] { table[language]?[word.lowercased()] ?? [] }
}

final class SpellingCheckerTests: XCTestCase {
    private func make(_ oracle: FakeOracle, keep: @escaping (String) -> Bool = { _ in false },
                      kept: SpellingKeptWords = SpellingKeptWords()) -> SpellingChecker {
        SpellingChecker(oracle: oracle, keepWord: keep, kept: kept)
    }
    private let vi = SpellingContext(preferVietnamese: true)
    private let en = SpellingContext(preferVietnamese: false)

    func testCachedLookupMissesWithoutAskingTheOracleThenHits() {
        let o = FakeOracle()
        o.wrong["vi"] = ["teh"]; o.wrong["en"] = ["teh"]
        o.table["vi"]!["teh"] = ["tế"]
        let c = make(o)
        XCTAssertEqual(c.cachedCorrections(for: "teh", context: vi), .miss)
        XCTAssertEqual(o.calls, 0)
        _ = c.corrections(for: "teh", context: vi)
        XCTAssertEqual(c.cachedCorrections(for: "teh", context: vi), .hit(["tế"]))
        XCTAssertEqual(c.cachedCorrections(for: "ok1", context: vi), .hit(nil), "not a candidate: nothing to wait for")
    }

    func testHeldLockCountsAsAMissAndReturnsAtOnce() {
        let o = FakeOracle()
        o.wrong["vi"] = ["teh"]; o.wrong["en"] = ["teh"]
        o.gate = DispatchSemaphore(value: 0)
        o.entered = DispatchSemaphore(value: 0)
        let c = make(o)
        let done = expectation(description: "lookup")
        DispatchQueue.global().async { _ = c.corrections(for: "teh", context: self.vi); done.fulfill() }
        o.entered!.wait()  // the lookup now holds the lock inside the oracle
        let start = Date()
        XCTAssertEqual(c.cachedCorrections(for: "teh", context: vi), .miss)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        o.gate!.signal(); o.gate!.signal()
        wait(for: [done], timeout: 5)
    }

    func testWithoutVietnameseDictionaryNothingIsWrong() {
        let o = FakeOracle()
        o.wrong["vi"] = ["teh"]; o.wrong["en"] = ["teh"]
        o.hasVietnamese = false
        let c = make(o)
        XCTAssertNil(c.corrections(for: "teh", context: vi))
        XCTAssertEqual(c.cachedCorrections(for: "teh", context: vi), .hit(nil))
        XCTAssertEqual(o.calls, 0)
    }

    func testDigitsUrlEmailAllCapsInnerCapitalAreSkipped() {
        for w in ["abc1", "NASA", "iPhone", "a", "vd.vn", "a@b", "a_b", "a/b", "LeanKeys"] {
            XCTAssertFalse(SpellingChecker.isCandidateToken(w), w)
        }
        for w in ["khogn", "Khogn", "trơif", "ab"] { XCTAssertTrue(SpellingChecker.isCandidateToken(w), w) }
    }

    func testWrongOnlyWhenBothLanguagesSayWrong() {
        let o = FakeOracle()
        o.wrong["vi"] = ["teh", "nay"]; o.wrong["en"] = ["teh"]
        let c = make(o)
        XCTAssertNotNil(c.corrections(for: "teh", context: vi))
        o.wrong["vi"] = ["teh"]; o.wrong["en"] = ["teh", "nay"]
        XCTAssertNil(c.corrections(for: "nay", context: vi))
    }

    func testKeepWordsLearnedNamesAndKeptAreNotWrong() {
        let o = FakeOracle()
        o.wrong["vi"] = ["ntn", "xyzq", "qwer", "zzzz"]; o.wrong["en"] = ["ntn", "xyzq", "qwer", "zzzz"]
        let kept = SpellingKeptWords()
        let c = make(o, keep: { $0 == "ntn" }, kept: kept)
        let ctx = SpellingContext(preferVietnamese: true, extraAllowed: { $0 == "xyzq" })
        kept.keep("Qwer")
        XCTAssertNil(c.corrections(for: "ntn", context: ctx))
        XCTAssertNil(c.corrections(for: "xyzq", context: ctx))
        XCTAssertNil(c.corrections(for: "qwer", context: ctx))
        XCTAssertNotNil(c.corrections(for: "zzzz", context: ctx))
    }

    func testVietnameseLettersTakeOnlyVietnameseGuesses() {
        let o = FakeOracle()
        o.wrong["vi"] = ["trơif"]; o.wrong["en"] = ["trơif"]
        o.table["vi"]!["trơif"] = ["trời"]; o.table["en"]!["trơif"] = ["trio"]
        XCTAssertEqual(make(o).corrections(for: "trơif", context: en), ["trời"])
    }

    func testPlainWordInterleavesByMode() {
        let o = FakeOracle()
        o.wrong["vi"] = ["teh"]; o.wrong["en"] = ["teh"]
        o.table["vi"]!["teh"] = ["tế", "TÊ", "tê"]; o.table["en"]!["teh"] = ["the", "Tế", "ten"]
        let c = make(o)
        XCTAssertEqual(c.corrections(for: "teh", context: vi), ["tế", "the", "tê"])
        c.clearCache()
        XCTAssertEqual(c.corrections(for: "teh", context: en), ["the", "tế", "tê"])
    }

    func testCaseFollowsTypedWord() {
        let o = FakeOracle()
        o.wrong["vi"] = ["khogn"]; o.wrong["en"] = ["khogn"]
        o.table["vi"]!["khogn"] = ["không"]
        XCTAssertEqual(make(o).corrections(for: "Khogn", context: vi), ["Không"])
        o.table["vi"]!["khogn"] = ["Không"]
        let c = make(o)
        XCTAssertEqual(c.corrections(for: "khogn", context: vi), ["không"])
    }

    func testKeptWordsCapacityAndCase() {
        let k = SpellingKeptWords()
        for i in 0..<201 { k.keep("w\(i)") }
        XCTAssertFalse(k.contains("w0"))
        XCTAssertTrue(k.contains("W200"))
        k.removeAll()
        XCTAssertFalse(k.contains("w200"))
    }

    func testProperNounIsAllowed() {
        let o = FakeOracle()
        o.wrong["vi"] = ["huế"]; o.wrong["en"] = ["huế"]
        XCTAssertNil(make(o).corrections(for: "Huế", context: vi))
    }

    // Real macOS dictionaries.
    func testSystemOracleRealWords() throws {
        try XCTSkipUnless(SystemSpellingOracle.hasVietnamese)
        let c = SpellingChecker(kept: SpellingKeptWords())
        XCTAssertTrue(c.corrections(for: "khogn", context: vi)?.contains("không") == true)
        // "nguoi" is in Vikey's KeepWords (people really type it unaccented), so spec rule 4 never flags it.
        XCTAssertNil(c.corrections(for: "nguoi", context: vi))
        let noKeep = SpellingChecker(keepWord: { _ in false }, kept: SpellingKeptWords())
        XCTAssertTrue(noKeep.corrections(for: "nguoi", context: vi)?.contains("người") == true)
        XCTAssertTrue(c.corrections(for: "tiêngd", context: vi)?.contains("tiếng") == true)
        XCTAssertTrue(c.corrections(for: "trơif", context: vi)?.contains("trời") == true)
        XCTAssertTrue(c.corrections(for: "teh", context: en)?.contains("the") == true)
    }

    func testSystemOracleCleanMixedSentence() throws {
        try XCTSkipUnless(SystemSpellingOracle.hasVietnamese)
        let c = SpellingChecker(kept: SpellingKeptWords())
        let sentence = "Hôm nay tôi đi làm bằng xe máy, sau đó gửi email cho Nam về meeting và deadline của project"
        var flagged: [String] = []
        sentence.enumerateSubstrings(in: sentence.startIndex..., options: .byWords) { w, _, _, _ in
            if let w, c.corrections(for: w, context: self.vi) != nil { flagged.append(w) }
        }
        XCTAssertEqual(flagged, [])
    }

    func testSystemOracleReviewFocusSentence() throws {
        try XCTSkipUnless(SystemSpellingOracle.hasVietnamese)
        let c = SpellingChecker(kept: SpellingKeptWords())
        let sentence = "Hôm nay team mình review PR của Nguyễn Văn An"
        var flagged: [String] = []
        sentence.enumerateSubstrings(in: sentence.startIndex..., options: .byWords) { w, _, _, _ in
            if let w, c.corrections(for: w, context: self.vi) != nil { flagged.append(w) }
        }
        XCTAssertEqual(flagged, [])
    }

    func testKeepWordFromVikey() throws {
        try XCTSkipUnless(SystemSpellingOracle.hasVietnamese)
        let c = SpellingChecker(kept: SpellingKeptWords())
        XCTAssertNil(c.corrections(for: "ntn", context: vi))
        XCTAssertNil(c.corrections(for: "cta", context: vi))
        XCTAssertTrue(SpellingChecker.vikeyKeepWord("ntn"))
    }
}
