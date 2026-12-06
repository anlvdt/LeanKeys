import XCTest
@testable import LeanKeysKit

final class SystemConflictDetectorTests: XCTestCase {
    func testCleanSystemReportsNoConflicts() {
        let report = SystemConflictDetector.detect(
            globalDomain: [
                SystemConflictDetector.autoSpellingKey: false,
                SystemConflictDetector.textCompletionKey: false,
                SystemConflictDetector.webSpellingKey: false,
            ],
            enabledInputSourceIDs: ["com.apple.keylayout.ABC", "com.apple.keylayout.US"]
        )
        XCTAssertFalse(report.hasConflicts)
        XCTAssertTrue(report.conflicts.isEmpty)
    }

    func testEmptyGlobalDomainReportsNoConflicts() {
        let report = SystemConflictDetector.detect(globalDomain: nil, enabledInputSourceIDs: ["com.apple.keylayout.ABC"])
        XCTAssertFalse(report.hasConflicts)
    }

    func testDetectsAllFourConflictTypes() {
        let report = SystemConflictDetector.detect(
            globalDomain: [
                SystemConflictDetector.autoSpellingKey: NSNumber(value: true),
                SystemConflictDetector.textCompletionKey: true,
                SystemConflictDetector.webSpellingKey: 1 as NSNumber,
            ],
            enabledInputSourceIDs: [
                "com.apple.keylayout.ABC",
                "com.apple.inputmethod.VietnameseIM.VietnameseTelex",
            ]
        )
        XCTAssertTrue(report.hasConflicts)
        XCTAssertEqual(report.conflicts.map(\.kind), [
            .autoSpellingCorrection,
            .inlineTextCompletion,
            .webSpellingCorrection,
            .appleVietnameseInputSource,
        ])
    }

    func testAppleVietnameseInputSourceMatching() {
        XCTAssertTrue(SystemConflictDetector.isAppleVietnameseInputSource("com.apple.inputmethod.VietnameseIM.VietnameseTelex"))
        XCTAssertTrue(SystemConflictDetector.isAppleVietnameseInputSource("com.apple.inputmethod.VietnameseIM.VietnameseVNI"))
        XCTAssertTrue(SystemConflictDetector.isAppleVietnameseInputSource("com.apple.inputmethod.VietnameseIM.VietnameseSimpleTelex"))
        XCTAssertTrue(SystemConflictDetector.isAppleVietnameseInputSource("com.apple.keylayout.Vietnamese"))
        XCTAssertFalse(SystemConflictDetector.isAppleVietnameseInputSource("com.apple.keylayout.ABC"))
        XCTAssertFalse(SystemConflictDetector.isAppleVietnameseInputSource("io.github.anlvdt.leankeys"))
    }
}
