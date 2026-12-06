import AppKit
import XCTest
@testable import LeanKeysKit

final class MenuBarIconAnimatorTests: XCTestCase {
    func testNoTransitionWhenReduceMotion() {
        XCTAssertNil(MenuBarIconAnimator.transition(reduceMotion: true))
    }

    func testAlwaysReturnsNilForZeroLag() {
        XCTAssertNil(MenuBarIconAnimator.transition(reduceMotion: false))
    }
}
