import XCTest
@testable import LeanKeysKit

final class TCCResetTests: XCTestCase {
    private let bundleID = "io.github.anlvdt.leankeys"

    func testArguments() {
        XCTAssertEqual(TCCReset.arguments(bundleID: bundleID),
                       ["reset", "Accessibility", "io.github.anlvdt.leankeys"])
    }

    /// The stub runner only: the real /usr/bin/tccutil is never executed by tests.
    func testRunReportsExitStatus() {
        var calls: [(URL, [String])] = []
        let success = TCCReset.run(bundleID: bundleID) { url, args in
            calls.append((url, args))
            return 0
        }
        XCTAssertTrue(success)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.0, URL(fileURLWithPath: "/usr/bin/tccutil"))
        XCTAssertEqual(calls.first?.1, TCCReset.arguments(bundleID: bundleID))

        let failure = TCCReset.run(bundleID: bundleID) { _, _ in 1 }
        XCTAssertFalse(failure)
    }
}

extension TCCResetTests {
    /// I5: an empty bundle ID would reset every app's entry (`tccutil reset Accessibility` with no ID), so it is refused.
    func testEmptyBundleIDNeverRunsTCCUtil() {
        var calls = 0
        XCTAssertFalse(TCCReset.run(bundleID: "") { _, _ in calls += 1; return 0 })
        XCTAssertEqual(calls, 0)
    }

    func testRunAsyncExecutesOffMainAndCallsBackOnMain() {
        let done = expectation(description: "async tcc reset")
        var ranOffMain = false
        TCCReset.runAsync(bundleID: bundleID, runner: { _, _ in
            ranOffMain = !Thread.isMainThread
            return 0
        }) { ok in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertTrue(ranOffMain)
            XCTAssertTrue(ok)
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
    }
}
