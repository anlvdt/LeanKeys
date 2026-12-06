import XCTest
@testable import LeanKeysKit

/// The removed name learner's file and its key files are deleted at launch: the card that could erase them is gone.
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

        XCTAssertTrue(LeftoverLearnedData.removeNames(at: url))

        XCTAssertFalse(exists(url))
        XCTAssertFalse(exists(aes))
        XCTAssertFalse(exists(hmac))
    }

    func testNothingToRemoveIsFine() {
        XCTAssertTrue(LeftoverLearnedData.removeNames(at: dir.appendingPathComponent("LeanKeys/learned-names.bin")))
    }

    func testTheAppPathIsTheOldLearnersFile() {
        XCTAssertEqual(LeftoverLearnedData.namesURL.path,
                       FileManager.default.homeDirectoryForCurrentUser.path
                           + "/Library/Application Support/LeanKeys/learned-names.bin")
    }
}
