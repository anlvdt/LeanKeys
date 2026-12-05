@testable import LeanKeysKit
import XCTest

final class AXCircuitBreakerTests: XCTestCase {
    func testTripsAfterConsecutiveFailuresAndIsolatesPerBundle() {
        let now: TimeInterval = 1000
        let breaker = AXCircuitBreaker(failureThreshold: 3, cooldownSeconds: 60, clock: { now })

        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.slow.app"))
        XCTAssertFalse(breaker.recordFailure(bundleID: "com.slow.app"))
        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.slow.app"))
        XCTAssertFalse(breaker.recordFailure(bundleID: "com.slow.app"))
        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.slow.app"))

        // 3rd consecutive failure trips open for 60s.
        XCTAssertTrue(breaker.recordFailure(bundleID: "com.slow.app"))
        XCTAssertTrue(breaker.isOpen(bundleID: "com.slow.app"))
        XCTAssertFalse(breaker.shouldAllow(bundleID: "com.slow.app"))

        // Other apps stay completely unaffected.
        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.apple.Notes"))
        XCTAssertFalse(breaker.isOpen(bundleID: "com.apple.Notes"))
    }

    func testCooldownExpiryHalfOpenAndRecovery() {
        var now: TimeInterval = 2000
        let breaker = AXCircuitBreaker(failureThreshold: 3, cooldownSeconds: 60, clock: { now })

        for _ in 0 ..< 3 { breaker.recordFailure(bundleID: "com.slow.app") }
        XCTAssertFalse(breaker.shouldAllow(bundleID: "com.slow.app"))

        now += 59.9
        XCTAssertFalse(breaker.shouldAllow(bundleID: "com.slow.app"))

        // Cooldown expires: enters half-open and allows a single probe.
        now += 0.2
        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.slow.app"))

        // Failure on half-open probe immediately re-trips for another 60s.
        XCTAssertTrue(breaker.recordFailure(bundleID: "com.slow.app"))
        XCTAssertFalse(breaker.shouldAllow(bundleID: "com.slow.app"))

        // After next cooldown, a success closes the circuit completely.
        now += 61.0
        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.slow.app"))
        breaker.recordSuccess(bundleID: "com.slow.app")
        XCTAssertFalse(breaker.isOpen(bundleID: "com.slow.app"))
        // Needs full 3 failures again to re-trip.
        XCTAssertFalse(breaker.recordFailure(bundleID: "com.slow.app"))
        XCTAssertFalse(breaker.recordFailure(bundleID: "com.slow.app"))
        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.slow.app"))
    }

    func testSuccessBeforeThresholdResetsFailureCount() {
        let breaker = AXCircuitBreaker(failureThreshold: 3, cooldownSeconds: 60)
        breaker.recordFailure(bundleID: "com.app.a")
        breaker.recordFailure(bundleID: "com.app.a")
        breaker.recordSuccess(bundleID: "com.app.a")
        XCTAssertFalse(breaker.recordFailure(bundleID: "com.app.a"))
        XCTAssertFalse(breaker.recordFailure(bundleID: "com.app.a"))
        XCTAssertTrue(breaker.shouldAllow(bundleID: "com.app.a"))
    }

    func testResetClearsSingleOrAllBundles() {
        let breaker = AXCircuitBreaker(failureThreshold: 2, cooldownSeconds: 60)
        breaker.recordFailure(bundleID: "com.a")
        breaker.recordFailure(bundleID: "com.a")
        breaker.recordFailure(bundleID: "com.b")
        breaker.recordFailure(bundleID: "com.b")
        XCTAssertTrue(breaker.isOpen(bundleID: "com.a"))
        XCTAssertTrue(breaker.isOpen(bundleID: "com.b"))

        breaker.reset(bundleID: "com.a")
        XCTAssertFalse(breaker.isOpen(bundleID: "com.a"))
        XCTAssertTrue(breaker.isOpen(bundleID: "com.b"))

        breaker.reset()
        XCTAssertFalse(breaker.isOpen(bundleID: "com.b"))
    }

    func testConcurrentAccessIsThreadSafe() {
        let breaker = AXCircuitBreaker(failureThreshold: 3, cooldownSeconds: 10)
        let group = DispatchGroup()
        for i in 0 ..< 8 {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let id = "com.concurrent.app.\(i % 3)"
                for step in 0 ..< 200 {
                    _ = breaker.shouldAllow(bundleID: id)
                    if step % 4 == 0 {
                        breaker.recordFailure(bundleID: id)
                    } else if step % 7 == 0 {
                        breaker.recordSuccess(bundleID: id)
                    }
                }
                group.leave()
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
    }
}
