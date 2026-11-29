import Foundation
import XCTest
@testable import LeanKeysKit

/// VS Code and its forks: code apps (no capitalising, suggestions, underlines or learning) that get VS Code's
/// measured `slow:code` timing, Cursor included (its real bundle ID was missing from the timing list).
final class CodeAppsTests: XCTestCase {
    private let forks = ["com.todesktop.230313mzl4w4u92", "dev.kiro.desktop", "com.qoder.app",
                         "com.google.antigravity-ide", "com.exafunction.windsurf", "com.microsoft.VSCode"]

    func testForksAreCodeApps() {
        for id in forks {
            XCTAssertTrue(CodeApps.isVSCodeFamily(id), id)
            XCTAssertTrue(CodeApps.contains(id), id)
            XCTAssertTrue(Exclusions.isExcludedByDefault(id), "\(id): never learned from")
        }
        for other in ["com.openai.codex", "com.anthropic.claudefordesktop", "com.google.antigravity", "com.apple.TextEdit"] {
            XCTAssertFalse(CodeApps.isVSCodeFamily(other), other)
        }
    }

    func testForksShareVSCodesTuning() {
        let vscode = InjectionTuning.tuning(for: "slow:code", bundleID: "com.microsoft.VSCode")
        XCTAssertNotNil(vscode)
        for id in forks {
            let t = InjectionTuning.tuning(for: "slow:code", bundleID: id)
            XCTAssertEqual(t?.settle, vscode?.settle, id)
            XCTAssertEqual(t.map { [$0.delays.0, $0.delays.1, $0.delays.2] }, [1000, 3000, 1000], id)
        }
        XCTAssertNil(InjectionTuning.tuning(for: "slow:code", bundleID: "com.mitchellh.ghostty"), "not measured")
        XCTAssertNil(InjectionTuning.tuning(for: "default", bundleID: "dev.kiro.desktop"))
    }

    func testWorkbenchMarker() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CodeAppsTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let fork = root.appendingPathComponent("Fork.app"), plain = root.appendingPathComponent("Chat.app")
        let app = fork.appendingPathComponent("Contents/Resources/app")
        try FileManager.default.createDirectory(at: app.appendingPathComponent("out/vs"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: app.appendingPathComponent("product.json").path, contents: Data("{}".utf8))
        try FileManager.default.createDirectory(at: plain.appendingPathComponent("Contents/Resources/app"),
                                                withIntermediateDirectories: true)
        XCTAssertTrue(CodeApps.hasVSCodeWorkbench(appURL: fork))
        XCTAssertFalse(CodeApps.hasVSCodeWorkbench(appURL: plain))
    }
}
