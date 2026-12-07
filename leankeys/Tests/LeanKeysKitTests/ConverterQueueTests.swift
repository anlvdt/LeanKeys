import XCTest
@testable import LeanKeysKit

/// Audit 2026-12-07: every queued text conversion ran, even after a newer edit replaced it.
final class ConverterQueueTests: XCTestCase {
    func testOnlyTheNewestRequestIsLatest() {
        let requests = LatestRequest()
        let first = requests.next()
        let second = requests.next()
        XCTAssertFalse(requests.isLatest(first))
        XCTAssertTrue(requests.isLatest(second))
    }

    func testStaleRequestsAreSkippedOnTheQueue() {
        let requests = LatestRequest()
        let queue = DispatchQueue(label: "test.converter")
        let gate = DispatchSemaphore(value: 0)
        let counter = NSLock()
        var ran: [Int] = []
        queue.async { gate.wait() } // hold the queue, as a long conversion would
        for _ in 0 ..< 50 {
            let id = requests.next()
            queue.async {
                guard requests.isLatest(id) else { return }
                counter.withLock { ran.append(id) }
            }
        }
        gate.signal()
        queue.sync {}
        XCTAssertEqual(ran, [50])
    }

    func testTheModelShowsTheLastInput() {
        let model = ConverterModel()
        model.source = .unicode
        model.caseTool = .uppercase
        for text in ["tiếng", "tiếng việt"] { model.input = text }
        let done = expectation(description: "output")
        func poll() {
            if model.output == "TIẾNG VIỆT" { done.fulfill() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: poll) }
        }
        poll()
        wait(for: [done], timeout: 5)
    }

    func testApplyFileResultMatchesByIDAfterMutation() {
        let model = ConverterModel()
        let first = URL(fileURLWithPath: "/tmp/a.txt")
        let second = URL(fileURLWithPath: "/tmp/b.txt")
        model.add([first, second])
        let secondID = model.files[1].id
        model.files.removeFirst()
        model.applyFileResult(id: secondID, state: .failed("err"))
        guard case .failed("err") = model.files[0].state else {
            return XCTFail("expected second file to be updated by ID")
        }
    }

    func testClearTextBuffersSwapAfterAutoDetectResetAndFolderDrop() throws {
        let model = ConverterModel()
        model.input = "Céng hßa x· héi"
        let detected = expectation(description: "detected")
        func pollDetect() {
            if model.lastDetectedSource == .tcvn3, model.output == "Cộng hòa xã hội" {
                detected.fulfill()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: pollDetect)
            }
        }
        pollDetect()
        wait(for: [detected], timeout: 5)

        model.swap()
        XCTAssertEqual(model.source, .unicode)
        XCTAssertEqual(model.target, .tcvn3)

        model.clearTextBuffers()
        XCTAssertEqual(model.input, "")
        XCTAssertEqual(model.output, "")
        XCTAssertNil(model.lastDetectedSource)

        // Changing options resets finished files back to waiting for re-conversion.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ConverterFolder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let txt = dir.appendingPathComponent("a.txt")
        let ignored = dir.appendingPathComponent("b.png")
        try Data("hi".utf8).write(to: txt)
        try Data("png".utf8).write(to: ignored)
        model.add([dir])
        XCTAssertEqual(model.files.map { $0.url.resolvingSymlinksInPath() }, [txt.resolvingSymlinksInPath()])

        model.files[0].state = .done(DocumentConverter.Output(url: txt, decodedFrom: .tcvn3, notes: []))
        model.caseTool = .uppercase
        guard case .waiting = model.files[0].state else {
            return XCTFail("expected done file to reset to waiting when option changes")
        }
    }
}
