import XCTest
@testable import LeanKeysKit

final class KeyLatencyTests: XCTestCase {
    func testNothingMeasuredYet() {
        let latency = KeyLatency()
        XCTAssertNil(latency.summary())
        XCTAssertEqual(KeyLatency.aboutLine(nil), "Gõ vài phím để đo tốc độ xử lý trên máy này")
    }

    func testMedianAndP95() {
        let latency = KeyLatency()
        for ms in 1...100 { latency.record(seconds: Double(ms) / 10_000) } // 0,1 … 10,0 ms
        let summary = latency.summary()
        XCTAssertEqual(summary?.count, 100)
        XCTAssertEqual(summary?.median ?? 0, 5.1, accuracy: 0.01)
        XCTAssertEqual(summary?.p95 ?? 0, 9.5, accuracy: 0.01)
    }

    /// Only the last `capacity` keys count: an old slow key ages out.
    func testKeepsOnlyTheLastKeys() {
        let latency = KeyLatency()
        latency.record(seconds: 0.5)
        for _ in 0..<KeyLatency.capacity { latency.record(seconds: 0.0002) }
        let summary = latency.summary()
        XCTAssertEqual(summary?.count, KeyLatency.capacity)
        XCTAssertEqual(summary?.p95 ?? 0, 0.2, accuracy: 0.001)
    }

    func testDropsClockJumps() {
        let latency = KeyLatency()
        latency.record(seconds: -0.001)
        latency.record(seconds: 3)
        XCTAssertNil(latency.summary())
    }

    func testAboutLineUsesVietnameseDecimals() {
        let line = KeyLatency.aboutLine(KeyLatency.Summary(count: 500, median: 0.27, p95: 1.234))
        XCTAssertEqual(line, "Xử lý mỗi phím: 0,27 ms (trung vị), 1,23 ms (95 %) · 500 phím gần nhất trên máy này")
        XCTAssertEqual(KeyLatency.format(milliseconds: 12.6), "13 ms")
    }

    func testRecordingFromManyThreadsIsSafe() {
        let latency = KeyLatency()
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            for _ in 0..<1_000 { latency.record(seconds: 0.0003) }
        }
        XCTAssertEqual(latency.summary()?.count, KeyLatency.capacity)
    }
}
