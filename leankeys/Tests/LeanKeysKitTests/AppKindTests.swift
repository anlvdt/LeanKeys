import Foundation
import XCTest
@testable import LeanKeysKit

/// Electron apps and Chromium browsers told apart by their bundles, so renamed ones are not missed: Codex ships
/// Electron as `Codex Framework.framework`; a Chromium browser missing from the list (Cốc Cốc) typed its address bar
/// with the default method.
final class AppKindTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("AppKindTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    /// A fake bundle: `info` for Info.plist, `dirs` created under Contents/.
    private func app(_ name: String, info: [String: Any] = [:], dirs: [String] = []) throws -> URL {
        let url = root.appendingPathComponent("\(name).app")
        let contents = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        for d in dirs {
            try FileManager.default.createDirectory(at: contents.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        XCTAssertTrue((info as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"), atomically: true))
        return url
    }

    private let http: [String: Any] = ["CFBundleURLTypes": [["CFBundleURLSchemes": ["http", "https"]]]]

    func testRenamedElectronIsElectronAndNotABrowser() throws {
        // Codex as found on 2026-11-29: renamed framework, asar integrity key, renderer helper, opens http links.
        var info = http
        info["ElectronAsarIntegrity"] = ["Resources/app.asar": ["algorithm": "SHA256", "hash": "x"]]
        let codex = try app("ChatGPT", info: info, dirs: ["Frameworks/Codex Framework.framework",
                                                          "Frameworks/Codex (Renderer).app"])
        XCTAssertTrue(AppKind.isElectron(appURL: codex))
        XCTAssertFalse(AppKind.isChromiumBrowser(appURL: codex))
    }

    func testElectronFrameworkIsElectron() throws {
        XCTAssertTrue(AppKind.isElectron(appURL: try app("Slack", dirs: ["Frameworks/Electron Framework.framework"])))
    }

    func testChromiumBrowserWithAnyName() throws {
        let browser = try app("Coc Coc", info: http, dirs: [
            "Frameworks/CocCoc Framework.framework/Versions/140.0.0/Helpers/CocCoc Helper (Renderer).app",
        ])
        XCTAssertFalse(AppKind.isElectron(appURL: browser))
        XCTAssertTrue(AppKind.isChromiumBrowser(appURL: browser))
    }

    func testEmbeddedChromiumThatOpensNoLinksIsNoBrowser() throws {
        // A CEF app (a music player): a renderer helper, but no http handler.
        let player = try app("Player", info: ["CFBundleURLTypes": [["CFBundleURLSchemes": ["player"]]]],
                             dirs: ["Frameworks/Player Helper (Renderer).app"])
        XCTAssertFalse(AppKind.isChromiumBrowser(appURL: player))
    }

    func testNativeAppsAreNeither() throws {
        let native = try app("Notes", info: http)
        XCTAssertFalse(AppKind.isElectron(appURL: native))
        XCTAssertFalse(AppKind.isChromiumBrowser(appURL: native))
    }

    /// The real apps on a machine that has them.
    func testInstalledApps() {
        let check: [(String, electron: Bool, browser: Bool)] = [
            ("/Applications/Google Chrome.app", false, true), ("/Applications/ChatGPT.app", true, false),
            ("/Applications/Claude.app", true, false), ("/Applications/Safari.app", false, false),
            ("/Applications/Firefox.app", false, false),
        ]
        for c in check where FileManager.default.fileExists(atPath: c.0) {
            let url = URL(fileURLWithPath: c.0)
            XCTAssertEqual(AppKind.isElectron(appURL: url), c.electron, c.0)
            XCTAssertEqual(AppKind.isChromiumBrowser(appURL: url), c.browser, c.0)
        }
    }

    func testUnlistedChromiumBrowsersGetChromesAddressBarTiming() {
        // Chrome is listed; the rule for unlisted ones goes through the same tuning entry.
        XCTAssertNotNil(InjectionTuning.tuning(for: "emptyChar:browser", bundleID: "com.google.Chrome"))
        XCTAssertNil(InjectionTuning.tuning(for: "emptyChar:browser", bundleID: "com.apple.TextEdit"))
    }
}
