import XCTest
@testable import LeanKeysKit

/// Audit 2026-12-07: the breaker counted only the focus query, and AX injection retried with no time limit.
final class AXTimingTests: XCTestCase {
    private func breaker() -> AXCircuitBreaker { AXCircuitBreaker(failureThreshold: 2, cooldownSeconds: 60, clock: { 0 }) }

    func testAFailedStepCountsEvenWhenTheFirstQueryWasFast() {
        let b = breaker()
        b.record(bundleID: "app", succeeded: false, elapsedMs: 2)
        b.record(bundleID: "app", succeeded: false, elapsedMs: 2)
        XCTAssertTrue(b.isOpen(bundleID: "app"))
    }

    func testASlowAnswerCountsAsAFailure() {
        let b = breaker()
        b.record(bundleID: "app", succeeded: true, elapsedMs: 120)
        b.record(bundleID: "app", succeeded: true, elapsedMs: 81)
        XCTAssertTrue(b.isOpen(bundleID: "app"))
    }

    func testAFastSuccessClearsFailures() {
        let b = breaker()
        b.record(bundleID: "app", succeeded: false, elapsedMs: 2)
        b.record(bundleID: "app", succeeded: true, elapsedMs: 3)
        b.record(bundleID: "app", succeeded: false, elapsedMs: 2)
        XCTAssertFalse(b.isOpen(bundleID: "app"))
    }

    func testRetriesStopAtTheTimeBudget() {
        XCTAssertTrue(AXInjectRetry.mayTry(attempt: 0, elapsedMs: 0, allowed: true))
        XCTAssertTrue(AXInjectRetry.mayTry(attempt: 1, elapsedMs: 10, allowed: true))
        XCTAssertFalse(AXInjectRetry.mayTry(attempt: 1, elapsedMs: 36, allowed: true), "the pause would pass 40 ms")
        XCTAssertFalse(AXInjectRetry.mayTry(attempt: 3, elapsedMs: 0, allowed: true))
    }

    func testNoRetryOnceTheBreakerIsOpen() {
        XCTAssertFalse(AXInjectRetry.mayTry(attempt: 1, elapsedMs: 1, allowed: false))
        XCTAssertFalse(AXInjectRetry.mayTry(attempt: 0, elapsedMs: 0, allowed: false))
    }
}
