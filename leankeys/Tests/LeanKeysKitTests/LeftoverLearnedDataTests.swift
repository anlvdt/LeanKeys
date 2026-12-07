import XCTest
@testable import LeanKeysKit

/// Files and switches of removed features are deleted at launch: the cards that could erase them are gone.
final class LeftoverLearnedDataTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("leankeys-leftover-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    func testRemovesTheNamesFileAndBothKeyFiles() throws {
        let url = dir.appendingPathComponent("LeanKeys/learned-names.bin")
        let store = KeychainEncryptedFileStore(url: url)
        try store.save(Data("Nguyễn".utf8))
        _ = try store.hmacKey()
        let aes = KeychainEncryptedFileStore.keyURL(for: url, account: "aes-gcm")
        let hmac = KeychainEncryptedFileStore.keyURL(for: url, account: "hmac-sha256")
        XCTAssertTrue(exists(url) && exists(aes) && exists(hmac))

        XCTAssertTrue(LeftoverLearnedData.removeStore(at: url, keychainService: "io.github.anlvdt.leankeys.names"))

        XCTAssertFalse(exists(url))
        XCTAssertFalse(exists(aes))
        XCTAssertFalse(exists(hmac))
    }

    func testNothingToRemoveIsFine() {
        XCTAssertTrue(LeftoverLearnedData.removeStore(at: dir.appendingPathComponent("LeanKeys/undo-rules.bin"),
                                                         keychainService: "io.github.anlvdt.leankeys.undo"))
    }

    func testTheAppPathIsTheOldLearnersFile() {
        XCTAssertEqual(LeftoverLearnedData.namesURL.path,
                       FileManager.default.homeDirectoryForCurrentUser.path
                           + "/Library/Application Support/LeanKeys/learned-names.bin")
    }

    func testThePinnedWordsPathIsTheOldStore() {
        XCTAssertEqual(LeftoverLearnedData.pinnedWordsURL.path,
                       FileManager.default.homeDirectoryForCurrentUser.path
                           + "/Library/Application Support/LeanKeys/undo-rules.bin")
    }

    func testTheLearnPathIsTheOldPhraseStore() {
        XCTAssertEqual(LeftoverLearnedData.learnURL.path,
                       FileManager.default.homeDirectoryForCurrentUser.path
                           + "/Library/Application Support/LeanKeys/learn.bin")
    }

    func testEraseDeletesLegacyKeychainEntries() throws {
        final class RecordingLegacy: LegacyKeyStore {
            var deleted: [String] = []
            func read(_ account: String) throws -> Data? { nil }
            func delete(_ account: String) throws { deleted.append(account) }
        }
        let legacy = RecordingLegacy()
        let store = KeychainEncryptedFileStore(url: dir.appendingPathComponent("LeanKeys/learn.bin"), legacy: legacy)
        try store.erase()
        XCTAssertEqual(Set(legacy.deleted), ["aes-gcm", "hmac-sha256"])
    }

    func testRemovedSwitchesAreForgottenButSpellCheckIsKept() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "leftover-\(UUID().uuidString)"))
        for key in LeftoverLearnedData.removedSettingKeys { defaults.set(true, forKey: key) }
        defaults.set(false, forKey: LeanSettings.spellCheckKey)
        LeftoverLearnedData.forgetRemovedSettings(in: defaults)
        for key in LeftoverLearnedData.removedSettingKeys { XCTAssertNil(defaults.object(forKey: key), key) }
        XCTAssertFalse(LeanSettings(defaults: defaults).spellCheck)
    }
}
