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

    /// Nothing on a fresh install learns from typing (the learners were removed on 2026-12-06); the one Vikey fix on by
    /// default is the hand-set "Sửa lỗi bấm đúp phím dấu", and "Từ giữ nguyên" starts empty.
    func testFreshInstallLearnsNothing() {
        let fixes = VikeyFixes.inMemory(defaults: defaults)
        XCTAssertTrue(fixes.doubleKeyFix, "Sửa lỗi bấm đúp phím dấu stays on by default")
        XCTAssertTrue(fixes.pinnedWords.isEmpty, "fresh install has no pinned words")
        XCTAssertFalse(LeanSettings(defaults: defaults).advancedTelex, "Telex nâng cao is off on fresh install")
    }

    func testDebugLogKeepFileIsNotShipped() {
        // The app never creates `debug.keep`; the build must not carry one either.
        let resources = Bundle(for: VikeyFixes.self).bundleURL
        let found = FileManager.default.enumerator(at: resources, includingPropertiesForKeys: nil)?
            .contains { ($0 as? URL)?.lastPathComponent == "debug.keep" } ?? false
        XCTAssertFalse(found)
        XCTAssertFalse(DebugLog.settingsSubtitle.isEmpty)
        XCTAssertTrue(DebugLog.settingsSubtitle.contains("không gửi đi đâu"))
    }

    /// The pins file is written only when the user pins a word by hand: typing alone writes nothing.
    func testFreshInstallWritesNoStoreBeforeTheUserPinsAWord() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let book = PinnedWordBook(store: KeychainEncryptedFileStore(url: dir.appendingPathComponent("undo-rules.bin"),
                                                                    keychainService: "test.undo"))
        let fixes = VikeyFixes(pins: book, defaults: defaults)
        XCTAssertFalse(fixes.keepsAsTyped("cos"))
        XCTAssertFalse(fixes.convertsToRaw(keys: "cos", shown: "có"))
        fixes.flush()

        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(contents.isEmpty, "expected no files written before a pin, found \(contents)")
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
