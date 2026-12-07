import XCTest
@testable import LeanKeysKit

/// A fake pasteboard: `count` is its changeCount, `content` what it holds.
private final class FakePasteboard {
    var count = 0
    var content = "O"
    func write(_ text: String) { content = text; count += 1 }
}

final class ClipboardRestoreChainTests: XCTestCase {
    private func paste(_ text: String, on pb: FakePasteboard, chain: ClipboardRestoreChain<String>) -> ClipboardRestoreChain<String>.Token {
        let snapshot = chain.needsSnapshot(currentChangeCount: pb.count) ? pb.content : nil
        pb.write(text)
        return chain.didWrite(snapshot: snapshot, changeCount: pb.count)
    }

    private func fire(_ token: ClipboardRestoreChain<String>.Token, on pb: FakePasteboard, chain: ClipboardRestoreChain<String>) {
        if let original = chain.restoreIfLatest(token, currentChangeCount: pb.count) { pb.write(original) }
    }

    func testOnePasteRestoresTheUsersClipboard() {
        let pb = FakePasteboard(), chain = ClipboardRestoreChain<String>()
        let a = paste("A", on: pb, chain: chain)
        fire(a, on: pb, chain: chain)
        XCTAssertEqual(pb.content, "O")
    }

    /// The audit's sequence: A then B inside 120 ms. Before the fix B's restore put back "A".
    func testTwoClosePastesStillRestoreTheUsersClipboard() {
        let pb = FakePasteboard(), chain = ClipboardRestoreChain<String>()
        let a = paste("A", on: pb, chain: chain)
        let b = paste("B", on: pb, chain: chain)
        fire(a, on: pb, chain: chain)
        XCTAssertEqual(pb.content, "B", "A's restore must not clobber B's paste")
        fire(b, on: pb, chain: chain)
        XCTAssertEqual(pb.content, "O")
    }

    func testThreeClosePastesRestoreOnceAtTheEnd() {
        let pb = FakePasteboard(), chain = ClipboardRestoreChain<String>()
        let tokens = ["A", "B", "C"].map { paste($0, on: pb, chain: chain) }
        tokens.forEach { fire($0, on: pb, chain: chain) }
        XCTAssertEqual(pb.content, "O")
    }

    func testAUserCopyBeforeTheRestoreIsKept() {
        let pb = FakePasteboard(), chain = ClipboardRestoreChain<String>()
        let a = paste("A", on: pb, chain: chain)
        pb.write("U")
        fire(a, on: pb, chain: chain)
        XCTAssertEqual(pb.content, "U")
    }

    func testAUserCopyBetweenPastesBecomesTheNewOriginal() {
        let pb = FakePasteboard(), chain = ClipboardRestoreChain<String>()
        let a = paste("A", on: pb, chain: chain)
        pb.write("U")
        let b = paste("B", on: pb, chain: chain)
        fire(a, on: pb, chain: chain)
        fire(b, on: pb, chain: chain)
        XCTAssertEqual(pb.content, "U")
    }

    func testAPasteAfterTheChainEndedSnapshotsAgain() {
        let pb = FakePasteboard(), chain = ClipboardRestoreChain<String>()
        fire(paste("A", on: pb, chain: chain), on: pb, chain: chain)
        pb.write("U2")
        fire(paste("B", on: pb, chain: chain), on: pb, chain: chain)
        XCTAssertEqual(pb.content, "U2")
    }

    func testAtomicPerformPasteAndPerformRestore() {
        let pb = FakePasteboard(), chain = ClipboardRestoreChain<String>()
        let a = chain.performPaste(
            currentChangeCount: { pb.count },
            snapshot: { pb.content },
            write: { pb.write("A"); return pb.count }
        )
        let b = chain.performPaste(
            currentChangeCount: { pb.count },
            snapshot: { pb.content },
            write: { pb.write("B"); return pb.count }
        )
        XCTAssertFalse(chain.performRestore(a, currentChangeCount: { pb.count }) { pb.write($0) })
        XCTAssertEqual(pb.content, "B")
        XCTAssertTrue(chain.performRestore(b, currentChangeCount: { pb.count }) { pb.write($0) })
        XCTAssertEqual(pb.content, "O")
    }
}
