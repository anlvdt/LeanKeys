import XCTest
@testable import LeanKeysKit

final class SafeInstallerTests: XCTestCase {
    private let mount = URL(fileURLWithPath: "/Volumes/LeanKeys")
    private let app = URL(fileURLWithPath: "/Volumes/LeanKeys/LeanKeys.app")
    private let bundleID = "io.github.anlvdt.leankeys"

    private func checks(exists: Bool = true, id: String? = "io.github.anlvdt.leankeys", codesign: Bool = true,
                        sameIdentity: Bool = true) -> SafeInstaller.Checks
    {
        SafeInstaller.Checks(
            appExists: { _ in exists },
            bundleIdentifier: { _ in id },
            codesignValid: { _ in codesign },
            sameIdentity: { _ in sameIdentity }
        )
    }

    private func verify(_ checks: SafeInstaller.Checks, expected: String? = "io.github.anlvdt.leankeys",
                        requireSameIdentity: Bool = false) -> SafeInstaller.Verdict
    {
        SafeInstaller.verify(mountPoint: mount, appName: "LeanKeys", expectedBundleID: expected, checks: checks,
                             requireSameIdentity: requireSameIdentity)
    }

    func testAcceptsValidUpdate() {
        XCTAssertEqual(verify(checks()), .valid(app))
    }

    func testRejectsMissingApp() {
        XCTAssertEqual(verify(checks(exists: false)), .missingApp)
    }

    func testRejectsWrongBundleID() {
        XCTAssertEqual(verify(checks(id: "org.gonhanh.GoNhanh")), .wrongBundleID(found: "org.gonhanh.GoNhanh"))
        XCTAssertEqual(verify(checks(id: nil)), .wrongBundleID(found: nil))
        XCTAssertEqual(verify(checks(), expected: nil), .wrongBundleID(found: bundleID),
                       "no running bundle ID to compare against is a rejection")
    }

    func testRejectsFailedCodesign() {
        XCTAssertEqual(verify(checks(codesign: false)), .codesignFailed)
    }

    func testChecksRunInOrderAndStopAtFirstFailure() {
        var codesignCalls = 0
        let c = SafeInstaller.Checks(appExists: { _ in true }, bundleIdentifier: { _ in "other" },
                                     codesignValid: { _ in codesignCalls += 1; return true },
                                     sameIdentity: { _ in true })
        XCTAssertEqual(verify(c), .wrongBundleID(found: "other"))
        XCTAssertEqual(codesignCalls, 0)
    }

    // Silent install only: the candidate must satisfy the running app's designated requirement.
    func testSilentInstallRejectsDifferentIdentity() {
        XCTAssertEqual(verify(checks(sameIdentity: false), requireSameIdentity: true), .differentIdentity)
    }

    func testSilentInstallAcceptsSameIdentity() {
        XCTAssertEqual(verify(checks(sameIdentity: true), requireSameIdentity: true), .valid(app))
    }

    // The one-click path (restartToUpdate) does not require the identity: the user chose to install.
    func testOneClickInstallDoesNotCheckIdentity() {
        XCTAssertEqual(verify(checks(sameIdentity: false)), .valid(app))
    }

    func testIdentityIsCheckedAfterCodesign() {
        XCTAssertEqual(verify(checks(codesign: false, sameIdentity: false), requireSameIdentity: true), .codesignFailed)
    }

    func testOnlySuccessfulHTTPDownloadsAreKept() {
        let url = URL(string: "https://example.com/LeanKeys.dmg")!
        func response(_ code: Int) -> URLResponse {
            HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
        }
        XCTAssertTrue(SafeInstaller.isSuccessfulDownload(response(200)))
        XCTAssertTrue(SafeInstaller.isSuccessfulDownload(response(204)))
        XCTAssertFalse(SafeInstaller.isSuccessfulDownload(response(404)))
        XCTAssertFalse(SafeInstaller.isSuccessfulDownload(response(500)))
        XCTAssertFalse(SafeInstaller.isSuccessfulDownload(response(302)))
        XCTAssertFalse(SafeInstaller.isSuccessfulDownload(nil))
        XCTAssertTrue(SafeInstaller.isSuccessfulDownload(URLResponse(url: url, mimeType: nil, expectedContentLength: 0,
                                                                     textEncodingName: nil)),
                      "a non-HTTP response (file URL) has no status to reject")
    }

    func testSwapScriptShipsWithTheKit() throws {
        let url = try XCTUnwrap(SafeInstaller.swapScriptURL)
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("trap"), "the relaunch must run on every exit")
        XCTAssertTrue(text.contains("ditto "), "bundle copy must use ditto to preserve symlinks/xattrs")
        XCTAssertFalse(text.contains("cp -R"), "cp -R must not be used for .app bundle swap")
        XCTAssertTrue(text.contains("RELAUNCH=0"), "TERM/HUP must suppress relaunch on logout/shutdown")
    }

    // Popover install (spec §16.3): an ad-hoc or unsigned candidate is always refused.
    private func checks(signature: UpdateInstallPolicy.SignatureKind, sameIdentity: Bool = true) -> SafeInstaller.Checks {
        SafeInstaller.Checks(appExists: { _ in true }, bundleIdentifier: { _ in self.bundleID },
                             codesignValid: { _ in true }, sameIdentity: { _ in sameIdentity }, signature: { _ in signature })
    }

    private func verifyStable(_ checks: SafeInstaller.Checks, requireSameIdentity: Bool) -> SafeInstaller.Verdict {
        SafeInstaller.verify(mountPoint: mount, appName: "LeanKeys", expectedBundleID: bundleID, checks: checks,
                             requireSameIdentity: requireSameIdentity, requireStableSignature: true)
    }

    func testPopoverInstallRejectsAdhocAndUnsigned() {
        XCTAssertEqual(verifyStable(checks(signature: .adhoc), requireSameIdentity: false), .unstableSignature)
        XCTAssertEqual(verifyStable(checks(signature: .unsigned), requireSameIdentity: false), .unstableSignature)
        XCTAssertEqual(verifyStable(checks(signature: .adhoc), requireSameIdentity: true), .unstableSignature)
    }

    func testPopoverInstallAcceptsCertificateFromAdhocApp() {
        // The running app is ad-hoc (no identity required): a certificate build is the §15.3 move to a stable signature.
        XCTAssertEqual(verifyStable(checks(signature: .certificate, sameIdentity: false), requireSameIdentity: false), .valid(app))
        XCTAssertEqual(verifyStable(checks(signature: .developerID(team: "ABC")), requireSameIdentity: false), .valid(app))
    }

    func testPopoverInstallFromStableAppRequiresSameIdentity() {
        XCTAssertEqual(verifyStable(checks(signature: .certificate, sameIdentity: false), requireSameIdentity: true), .differentIdentity)
        XCTAssertEqual(verifyStable(checks(signature: .certificate, sameIdentity: true), requireSameIdentity: true), .valid(app))
    }

    func testStableSignatureNotRequiredByDefault() {
        XCTAssertEqual(verify(checks(signature: .adhoc)), .valid(app), "the legacy one-click path is unchanged")
    }

    // MARK: Security audit MEDIUM-5

    func testRejectsAnUpdateThatIsNotNewer() {
        func verify(candidate: String?, current: String) -> SafeInstaller.Verdict {
            var c = checks()
            c.version = { _ in candidate }
            return SafeInstaller.verify(mountPoint: mount, appName: "LeanKeys", expectedBundleID: bundleID, checks: c,
                                        currentVersion: current)
        }
        XCTAssertEqual(verify(candidate: "1.3", current: "1.2"), .valid(app))
        XCTAssertEqual(verify(candidate: "1.10", current: "1.9"), .valid(app))
        XCTAssertEqual(verify(candidate: "1.2", current: "1.2"), .notNewer(found: "1.2"))
        XCTAssertEqual(verify(candidate: "1.1", current: "1.2"), .notNewer(found: "1.1"))
        XCTAssertEqual(verify(candidate: nil, current: "1.2"), .notNewer(found: nil))
        XCTAssertEqual(verify(candidate: "abc", current: "1.2"), .notNewer(found: "abc"))
    }

    func testVersionOrder() {
        XCTAssertTrue(SafeInstaller.isNewer("1.2.1", than: "1.2"))
        XCTAssertTrue(SafeInstaller.isNewer("v2.0", than: "1.9.9"))
        XCTAssertFalse(SafeInstaller.isNewer("1.2.0", than: "1.2"))
        XCTAssertFalse(SafeInstaller.isNewer("", than: "1.2"))
        XCTAssertFalse(SafeInstaller.isNewer("1.x", than: "1.2"))
        XCTAssertTrue(SafeInstaller.isNewer("1.3-beta", than: "1.2"), "the Rust checker offers pre-releases too")
        XCTAssertFalse(SafeInstaller.isNewer("1.2-beta", than: "1.2"))
        // Semver pre-release ordering
        XCTAssertTrue(SafeInstaller.isNewer("1.15.0-pre.2", than: "1.15.0-pre.1"))
        XCTAssertTrue(SafeInstaller.isNewer("1.15.0-pre.10", than: "1.15.0-pre.2"))
        XCTAssertFalse(SafeInstaller.isNewer("1.15.0-pre.1", than: "1.15.0-pre.2"))
        XCTAssertFalse(SafeInstaller.isNewer("1.15.0-pre.2", than: "1.15.0-pre.2"))
        XCTAssertTrue(SafeInstaller.isNewer("1.15.0", than: "1.15.0-pre.2"))
        XCTAssertFalse(SafeInstaller.isNewer("1.15.0-pre.2", than: "1.15.0"))
        XCTAssertTrue(SafeInstaller.isNewer("1.15.0-rc.1", than: "1.15.0-beta.9"))
    }

    func testPreferredDMGAssetSelection() {
        let arm = URL(string: "https://github.com/anlvdt/LeanKeys/releases/download/v1.18/LeanKeys-1.18-arm64.dmg")!
        let x86 = URL(string: "https://github.com/anlvdt/LeanKeys/releases/download/v1.18/LeanKeys-1.18-x86_64.dmg")!
        let universal = URL(string: "https://github.com/anlvdt/LeanKeys/releases/download/v1.18/LeanKeys-1.18-universal.dmg")!
        let generic = URL(string: "https://github.com/anlvdt/LeanKeys/releases/download/v1.18/LeanKeys-1.18.dmg")!
        let untrusted = URL(string: "https://evil.example/LeanKeys-1.18-arm64.dmg")!

        XCTAssertEqual(SafeInstaller.preferredDMGAsset(from: [
            ("LeanKeys-1.18-x86_64.dmg", x86),
            ("LeanKeys-1.18-arm64.dmg", arm),
            ("LeanKeys-1.18-universal.dmg", universal),
        ], arch: "arm64"), arm)
        XCTAssertEqual(SafeInstaller.preferredDMGAsset(from: [
            ("LeanKeys-1.18-x86_64.dmg", x86),
            ("LeanKeys-1.18-universal.dmg", universal),
        ], arch: "arm64"), universal)
        XCTAssertEqual(SafeInstaller.preferredDMGAsset(from: [
            ("LeanKeys-1.18-x86_64.dmg", x86),
            ("LeanKeys-1.18.dmg", generic),
        ], arch: "arm64"), generic)
        XCTAssertNil(SafeInstaller.preferredDMGAsset(from: [
            ("LeanKeys-1.18-x86_64.dmg", x86),
            ("LeanKeys-1.18-arm64.dmg", untrusted),
        ], arch: "arm64"))
    }

    func testParentDirectoryWritableCheck() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SafeInstallerWritable-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let appURL = dir.appendingPathComponent("LeanKeys.app")
        XCTAssertTrue(SafeInstaller.isParentDirectoryWritable(for: appURL))
        let nonExistent = dir.appendingPathComponent("no-such-dir/LeanKeys.app")
        XCTAssertFalse(SafeInstaller.isParentDirectoryWritable(for: nonExistent))
    }

    func testOnlyGitHubHTTPSDownloads() {
        for ok in ["https://github.com/anlvdt/LeanKeys/releases/download/v1.3/LeanKeys-1.3.dmg",
                   "https://objects.githubusercontent.com/x/LeanKeys.dmg",
                   "https://release-assets.githubusercontent.com/x/LeanKeys.dmg"] {
            XCTAssertTrue(SafeInstaller.isTrustedDownloadURL(URL(string: ok)!), ok)
        }
        for bad in ["http://github.com/a.dmg", "https://github.com.evil.io/a.dmg", "https://evil.io/github.com/a.dmg",
                    "file:///tmp/a.dmg", "https://user@evil.io/a.dmg"] {
            XCTAssertFalse(SafeInstaller.isTrustedDownloadURL(URL(string: bad)!), bad)
        }
    }

    func testRestoredUpdatePathMustBeTheCachesFile() {
        let caches = URL(fileURLWithPath: "/Users/u/Library/Caches")
        XCTAssertTrue(SafeInstaller.isExpectedUpdatePath("/Users/u/Library/Caches/io.github.anlvdt.leankeys/LeanKeys-update.dmg", caches: caches))
        XCTAssertFalse(SafeInstaller.isExpectedUpdatePath("/Users/u/Library/Caches/GoNhanh-update.dmg", caches: caches))
        XCTAssertFalse(SafeInstaller.isExpectedUpdatePath("/tmp/LeanKeys-update.dmg", caches: caches))
        XCTAssertFalse(SafeInstaller.isExpectedUpdatePath("/Users/u/Library/Caches/io.github.anlvdt.leankeys/x/../../LeanKeys-update.dmg",
                                                          caches: caches), "resolved, it is Caches/LeanKeys-update.dmg")
        XCTAssertFalse(SafeInstaller.isExpectedUpdatePath("/Users/u/Library/Caches/io.github.anlvdt.leankeys/evil.dmg", caches: caches))
    }
}
