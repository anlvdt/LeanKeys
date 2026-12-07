import XCTest
@testable import LeanKeysKit

/// The release gate (spec 2026-11-28-privacy-opt-in §5): `sync/release.sh` refuses to publish unless these pass.
/// With nothing stored, nothing writes down what the user types.
final class PrivacyDefaultsTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "PrivacyDefaultsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    // MARK: Release gate

    /// Nothing on a fresh install learns from or stores what the user types: the learners went on 2026-12-06, every
    /// automatic fix and "Từ giữ nguyên" on 2026-12-07. The one option left on by default is spell check, which keeps
    /// nothing: it only decides, for the word being typed, whether it can be Vietnamese.
    func testFreshInstallLearnsNothing() {
        XCTAssertTrue(LeanSettings(defaults: defaults).spellCheck, "Kiểm tra chính tả is on by default")
        XCTAssertEqual(LeanSettings.spellCheckKey, "LeanKeys.autoFix")
    }

    func testDebugLogKeepFileIsNotShipped() {
        // The app never creates `debug.keep`; the build must not carry one either.
        let resources = Bundle(for: EngineRouter.self).bundleURL
        let found = FileManager.default.enumerator(at: resources, includingPropertiesForKeys: nil)?
            .contains { ($0 as? URL)?.lastPathComponent == "debug.keep" } ?? false
        XCTAssertFalse(found)
        XCTAssertFalse(DebugLog.settingsSubtitle.isEmpty)
        XCTAssertTrue(DebugLog.settingsSubtitle.contains("không gửi đi đâu"))
    }

    /// "Gõ tiếng Việt khi điều khiển từ xa" is off on a fresh install: every remote-control client and virtual machine
    /// passes keys straight through, so a password typed into the other computer is never turned into Vietnamese.
    func testFreshInstallTypesNoVietnameseInRemoteApps() {
        XCTAssertTrue(KeyPassthrough.vietnameseRemotes(defaults: defaults).isEmpty)
        for app in KeyPassthrough.remoteBundleIDs {
            XCTAssertEqual(KeyPassthrough.reason(bundleID: app, focused: nil, defaults: defaults), "remote",
                           "\(app) types Vietnamese on a fresh install")
        }
    }

    /// "Gõ tiếng Việt trong terminal" is off on a fresh install: every terminal passes keys straight through, so a
    /// `sudo` or `ssh` password typed there is never turned into Vietnamese (README, "Không đụng tới mật khẩu").
    func testFreshInstallTypesNoVietnameseInTerminals() {
        XCTAssertTrue(KeyPassthrough.vietnameseTerminals(defaults: defaults).isEmpty)
        for terminal in CodeApps.terminals {
            XCTAssertEqual(KeyPassthrough.reason(bundleID: terminal, focused: nil, defaults: defaults), "terminal",
                           "\(terminal) types Vietnamese on a fresh install")
        }
    }
}
