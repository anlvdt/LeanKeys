import XCTest
@testable import LeanKeysKit

/// "Từ giữ nguyên" after the learners were removed: pins only, older data in the file kept as it was.
final class PinnedWordBookTests: XCTestCase {
    private final class MemoryStore: LearnStore {
        var data: Data?
        var failLoad = false
        var saves = 0
        init(_ data: Data? = nil) { self.data = data }
        func load() throws -> Data? {
            if failLoad { throw CocoaError(.fileReadCorruptFile) }
            return data
        }
        func save(_ data: Data) throws { self.data = data; saves += 1 }
        func erase() throws { data = nil }
    }

    func testPinFiltersAndCountsLines() {
        let book = PinnedWordBook(store: nil)
        let result = book.pin(["Shopee", " shopee ", "a", "việt", "abc123", "", "Zalo"])
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(result.skipped, 5)
        XCTAssertEqual(book.words, ["Shopee", "Zalo"])
        XCTAssertTrue(book.contains("SHOPEE"))
        book.unpin("shopee")
        XCTAssertFalse(book.contains("shopee"))
    }

    func testOlderLearnedDataIsWrittenBackUnchanged() throws {
        let old = """
        {"v":2,"rules":[{"before":"cos","count":3}],"blocked":{"x":1},"convert":[{"k":"ddi"}],\
        "convertBlocked":{},"pinned":["Shopee"]}
        """
        let store = MemoryStore(Data(old.utf8))
        let book = PinnedWordBook(store: store)
        book.flush()
        XCTAssertEqual(book.words, ["Shopee"])

        book.pin(["Zalo"])
        book.flush()
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(store.data)) as? [String: Any])
        XCTAssertEqual(saved["pinned"] as? [String], ["Shopee", "Zalo"])
        let rules = try XCTUnwrap(saved["rules"] as? [[String: Any]])
        XCTAssertEqual(rules.first?["before"] as? String, "cos")
        XCTAssertEqual((saved["blocked"] as? [String: Any])?["x"] as? Double, 1)
        XCTAssertEqual((saved["convert"] as? [[String: Any]])?.first?["k"] as? String, "ddi")
    }

    func testUnreadableFileIsNeverOverwritten() {
        let store = MemoryStore(Data("not json".utf8))
        let book = PinnedWordBook(store: store)
        book.flush()
        book.pin(["Zalo"])
        book.flush()
        XCTAssertEqual(store.saves, 0)
        XCTAssertEqual(store.data, Data("not json".utf8))

        let failing = MemoryStore()
        failing.failLoad = true
        let other = PinnedWordBook(store: failing)
        other.flush()
        other.pin(["Zalo"])
        other.flush()
        XCTAssertEqual(failing.saves, 0)
    }

    func testFiltersAnswerOnlyForPinnedWords() {
        let fixes = VikeyFixes.inMemory(pinned: ["cos"])
        XCTAssertTrue(fixes.keepsAsTyped("cos"))
        XCTAssertFalse(fixes.keepsAsTyped("thi"))
        XCTAssertFalse(fixes.keepsAsTyped("có"), "non-ASCII before is never a pin")
        XCTAssertTrue(fixes.convertsToRaw(keys: "cos", shown: "có"))
        XCTAssertFalse(fixes.convertsToRaw(keys: "cos", shown: "cos"), "already raw")
        XCTAssertFalse(fixes.convertsToRaw(keys: "thi", shown: "thì"))
    }
}
