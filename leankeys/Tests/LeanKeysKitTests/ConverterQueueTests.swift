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
}
