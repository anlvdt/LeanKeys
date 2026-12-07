@testable import LeanKeysKit
import XCTest

final class AppCompatibilityRegistryTests: XCTestCase {
    /// TextEdit's AppKit text view takes an edit with no waits; other unknown apps keep the default.
    func testZeroWaitAppsUseFastWithNoWaits() {
        let textEdit = AppCompatibilityRegistry.profile(bundleID: "com.apple.TextEdit", role: "AXTextArea")
        XCTAssertEqual(textEdit, AppInjectionProfile(strategy: .fast, delays: (0, 0, 0), settle: 0, name: "fast:appkit"))
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, name: "fast:appkit", bundleID: "com.apple.TextEdit",
                                                    defaults: UserDefaults(suiteName: "zero-wait-\(UUID().uuidString)")!), 0)
        XCTAssertEqual(AppCompatibilityRegistry.profile(bundleID: "com.example.unknown").name, "default")
        // A search field in TextEdit's find bar still uses selection.
        XCTAssertEqual(AppCompatibilityRegistry.profile(bundleID: "com.apple.TextEdit", role: "AXSearchField").name, "sel:search")
    }

    /// Safari content areas wait 1 + 3 + 1 ms and settle 1 ms; its address bar keeps the longer emptyChar waits.
    func testSafariContentUsesShorterWaits() {
        let content = AppCompatibilityRegistry.profile(bundleID: "com.apple.Safari", role: "AXTextArea")
        XCTAssertEqual(content, AppInjectionProfile(strategy: .charByChar, delays: (1000, 3000, 1000), settle: 1000, name: "char:safari"))
        let fresh = UserDefaults(suiteName: "safari-\(UUID().uuidString)")!
        let d = InjectionTuning.delays(for: "char:safari", bundleID: "com.apple.Safari", (3000, 8000, 3000), defaults: fresh)
        XCTAssertEqual([d.0, d.1, d.2], [1000, 3000, 1000])
        XCTAssertEqual(InjectionTuning.settleMicros(.other, name: "char:safari", bundleID: "com.apple.Safari", defaults: fresh), 1000)
        XCTAssertEqual(AppCompatibilityRegistry.profile(bundleID: "com.apple.Safari", role: "AXTextField").name, "emptyChar:safari")
    }

    /// Xcode's editor takes an edit with no waits; the other native code editors keep fast:code.
    func testXcodeUsesNoWaits() {
        XCTAssertEqual(AppCompatibilityRegistry.profile(bundleID: "com.apple.dt.Xcode"),
                       AppInjectionProfile(strategy: .fast, delays: (0, 0, 0), settle: 0, name: "fast:xcode"))
        let fresh = UserDefaults(suiteName: "xcode-\(UUID().uuidString)")!
        let d = InjectionTuning.delays(for: "fast:xcode", bundleID: "com.apple.dt.Xcode", (1000, 3000, 1500), defaults: fresh)
        XCTAssertEqual([d.0, d.1, d.2], [0, 0, 0])
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, name: "fast:xcode", bundleID: "com.apple.dt.Xcode", defaults: fresh), 0)
        XCTAssertEqual(AppCompatibilityRegistry.profile(bundleID: "com.sublimetext.4").name, "fast:code")
        XCTAssertTrue(CodeApps.contains("com.apple.dt.Xcode"))
    }

    func testWordAndExcelUseNoWaitsRestOfOfficeKeepsThem() {
        XCTAssertEqual(AppCompatibilityRegistry.profile(bundleID: "com.microsoft.Word"),
                       AppInjectionProfile(strategy: .slow, delays: (0, 0, 0), settle: 0, name: "slow:word"))
        let fresh = UserDefaults(suiteName: "word-\(UUID().uuidString)")!
        let d = InjectionTuning.delays(for: "slow:word", bundleID: "com.microsoft.Word", (8000, 25000, 8000), defaults: fresh)
        XCTAssertEqual([d.0, d.1, d.2], [0, 0, 0])
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, name: "slow:word", bundleID: "com.microsoft.Word", defaults: fresh), 0)
        let excel = InjectionTuning.delays(for: "slow:excel", bundleID: "com.microsoft.Excel", (8000, 25000, 8000), defaults: fresh)
        XCTAssertEqual([excel.0, excel.1, excel.2], [0, 0, 0])
        XCTAssertEqual(AppCompatibilityRegistry.profile(bundleID: "com.microsoft.Excel").settle, 0)
        let ppt = InjectionTuning.delays(for: "slow:powerpoint", bundleID: "com.microsoft.Powerpoint", (8000, 25000, 8000), defaults: fresh)
        XCTAssertEqual([ppt.0, ppt.1, ppt.2], [3000, 8000, 3000])
    }

    func testKiroIsAVSCodeEditor() {
        let profile = AppCompatibilityRegistry.profile(bundleID: "dev.kiro.desktop")
        XCTAssertEqual(profile, AppInjectionProfile(strategy: .slow, delays: (0, 0, 0), settle: 0, name: "slow:monaco"))
        XCTAssertTrue(CodeApps.contains("dev.kiro.desktop"))
    }

    func testCursorMapsToTunedCodeProfileNotClaude() {
        let profile = AppCompatibilityRegistry.profile(bundleID: "com.todesktop.230313mzl4w4u92")
        XCTAssertEqual(profile.strategy, .slow)
        XCTAssertEqual(profile.name, "slow:monaco")
        XCTAssertEqual([profile.delays.0, profile.delays.1, profile.delays.2], [0, 0, 0])
        XCTAssertEqual(profile.settle, 0)
        XCTAssertTrue(CodeApps.contains("com.todesktop.230313mzl4w4u92"))
    }

    func testClaudeDesktopProfileAndProseMirrorHandling() {
        let base = AppCompatibilityRegistry.profile(bundleID: "com.anthropic.claudefordesktop")
        XCTAssertEqual(base.strategy, .slow)
        XCTAssertEqual(base.name, "slow:claude")
        XCTAssertEqual([base.delays.0, base.delays.1, base.delays.2], [3000, 8000, 3000])
        XCTAssertEqual(base.settle, 3000)

        let pm = AppCompatibilityRegistry.profile(
            bundleID: "com.anthropic.claudefordesktop",
            role: "AXTextArea",
            isProseMirror: true,
            browserEditorMethod: .selection
        )
        XCTAssertEqual(pm.strategy, .selection)
        XCTAssertEqual(pm.name, "sel:prosemirror")

        let pmOverride = AppCompatibilityRegistry.profile(
            bundleID: "com.anthropic.claudefordesktop",
            role: "AXTextArea",
            isProseMirror: true,
            browserEditorMethod: .fast
        )
        XCTAssertEqual(pmOverride.strategy, .fast)
        XCTAssertEqual(pmOverride.name, "fast:prosemirror")
    }

    func testAntigravityAndVSCodeFamilyProfiles() {
        for id in [
            "com.google.antigravity",
            "com.google.antigravity-ide",
            "com.microsoft.VSCode",
            "com.microsoft.VSCodeInsiders",
            "com.exafunction.windsurf",
            "com.vscodium",
        ] {
            let p = AppCompatibilityRegistry.profile(bundleID: id)
            XCTAssertEqual(p.strategy, .slow, id)
            XCTAssertEqual(p.name, "slow:monaco", id)
            XCTAssertEqual([p.delays.0, p.delays.1, p.delays.2], [0, 0, 0], id)
            XCTAssertEqual(p.settle, 0, id)
            XCTAssertEqual(InjectionTuning.settleMicros(.slow, name: p.name, bundleID: id,
                                                        defaults: UserDefaults(suiteName: "monaco-\(UUID().uuidString)")!), 0, id)
            XCTAssertTrue(CodeApps.contains(id), id)
        }
        let terminal = AppCompatibilityRegistry.profile(bundleID: "com.apple.Terminal")
        XCTAssertEqual(terminal, AppInjectionProfile(strategy: .slow, delays: (1000, 3000, 1000), settle: 1000, name: "slow:code"))
    }

    func testGPUTerminalsAndModernIDEsHaveLowerLatencyProfiles() {
        for term in [
            "com.mitchellh.ghostty",
            "com.googlecode.iterm2",
            "dev.warp.Warp-Stable",
            "net.kovidgoyal.kitty",
            "com.github.wez.wezterm",
            "org.alacritty",
            "io.alacritty",
        ] {
            let p = AppCompatibilityRegistry.profile(bundleID: term)
            XCTAssertEqual(p.strategy, .slow, term)
            XCTAssertEqual(p.name, "slow:terminal", term)
            XCTAssertLessThan(p.delays.1, 25000, "\(term) should be faster than legacy 25ms")
            XCTAssertEqual([p.delays.0, p.delays.1, p.delays.2], [2000, 6000, 2000], term)
        }

        for zed in ["dev.zed.Zed", "dev.zed.Zed-Preview"] {
            let p = AppCompatibilityRegistry.profile(bundleID: zed)
            XCTAssertEqual([p.delays.0, p.delays.1, p.delays.2], [1500, 4000, 1500], zed)
            XCTAssertTrue(CodeApps.contains(zed), zed)
        }

        for jb in ["com.jetbrains.intellij", "com.google.android.studio"] {
            let editor = AppCompatibilityRegistry.profile(bundleID: jb, role: "AXTextArea")
            XCTAssertEqual(editor.name, "slow:jb", jb)
            XCTAssertEqual([editor.delays.0, editor.delays.1, editor.delays.2], [3000, 8000, 3000], jb)
            let field = AppCompatibilityRegistry.profile(bundleID: jb, role: "AXTextField")
            XCTAssertEqual(field.strategy, .selection, jb)
            XCTAssertEqual(field.name, "sel:jb", jb)
        }

        let notion = AppCompatibilityRegistry.profile(bundleID: "notion.id")
        XCTAssertEqual(notion.name, "slow:notion")
        XCTAssertEqual([notion.delays.0, notion.delays.1, notion.delays.2], [4000, 10000, 4000])
        XCTAssertEqual(notion.settle, 3000)
    }

    func testAddedProductivityChatOfficeAndRemoteApps() {
        let expected: [(String, String)] = [
            ("com.tinyspeck.slackmacgap", "slow:slack"),
            ("com.hnc.Discord", "slow:discord"),
            ("com.hnc.DiscordPTB", "slow:discord"),
            ("com.hnc.DiscordCanary", "slow:discord"),
            ("com.figma.Desktop", "slow:figma"),
            ("md.obsidian", "slow:obsidian"),
            ("com.linear", "slow:linear"),
            ("com.microsoft.teams2", "slow:teams"),
            ("com.microsoft.Powerpoint", "slow:powerpoint"),
            ("com.microsoft.onenote.mac", "slow:onenote"),
            ("com.vng.zalo", "slow:zalo"),
        ]
        for (bundleID, name) in expected {
            let p = AppCompatibilityRegistry.profile(bundleID: bundleID)
            XCTAssertEqual(p.name, name, bundleID)
            XCTAssertEqual(p.strategy, .slow, bundleID)
        }

        for remote in [
            "dev.macviewer.app",
            "com.deskin.client",
            "com.omnissa.horizon.client.mac",
            "com.moonlight-stream.Moonlight",
            "org.tigervnc.tigervnc",
            "com.amazon.workspaces",
        ] {
            XCTAssertTrue(AppCompatibilityRegistry.remoteBundleIDs.contains(remote), remote)
            XCTAssertTrue(KeyPassthrough.remoteBundleIDs.contains(remote), remote)
            let optIn = AppCompatibilityRegistry.profile(bundleID: remote, isOptInRemote: true)
            XCTAssertEqual(optIn.strategy, .slow, remote)
            XCTAssertEqual(optIn.name, "slow:remote", remote)
            XCTAssertEqual([optIn.delays.0, optIn.delays.1, optIn.delays.2], [5000, 15000, 5000], remote)
        }
    }

    func testChromeTextAreasDropTheEmptyCharPrefix() {
        let area = AppCompatibilityRegistry.profile(bundleID: "com.google.Chrome", role: "AXTextArea")
        XCTAssertEqual(area.strategy, .fast)
        XCTAssertEqual(area.name, "fast:chrome-area")
        XCTAssertEqual([area.delays.0, area.delays.1, area.delays.2], [0, 0, 0])
        XCTAssertEqual(area.settle, 0)
        let t = InjectionTuning.tuning(for: "fast:chrome-area", bundleID: "com.google.Chrome")
        XCTAssertEqual(t?.settle, 0)
        // Other Chromium browsers are not measured: they keep emptyCharPrefix in text areas too.
        let edge = AppCompatibilityRegistry.profile(bundleID: "com.microsoft.edgemac", role: "AXTextArea")
        XCTAssertEqual(edge.strategy, .emptyCharPrefix)
    }

    func testChromePreservesEmptyCharPrefixWithTunedDelays() {
        let chrome = AppCompatibilityRegistry.profile(bundleID: "com.google.Chrome", role: "AXTextField")
        XCTAssertEqual(chrome.strategy, .emptyCharPrefix)
        XCTAssertEqual(chrome.name, "emptyChar:browser")
        XCTAssertEqual([chrome.delays.0, chrome.delays.1, chrome.delays.2], [0, 0, 0])
        XCTAssertEqual(chrome.settle, 0)
        let edge = AppCompatibilityRegistry.profile(bundleID: "com.microsoft.edgemac", role: "AXTextArea")
        XCTAssertEqual(edge.name, "emptyChar:browser")
        XCTAssertEqual([edge.delays.0, edge.delays.1, edge.delays.2], [1000, 2000, 1000], "other Chromium browsers keep their waits")
        XCTAssertEqual(edge.settle, 1000)
    }

    func testIsDiscordCachedBundleIDCheck() {
        XCTAssertTrue(AppCompatibilityRegistry.isDiscord(bundleID: "com.hnc.Discord"))
        XCTAssertTrue(AppCompatibilityRegistry.isDiscord(bundleID: "com.hnc.DiscordPTB"))
        XCTAssertTrue(AppCompatibilityRegistry.isDiscord(bundleID: "com.hnc.DiscordCanary"))
        XCTAssertFalse(AppCompatibilityRegistry.isDiscord(bundleID: "com.google.Chrome"))
        XCTAssertFalse(AppCompatibilityRegistry.isDiscord(bundleID: nil))
    }

    // MARK: - AXTextReplacement (Mid-text & NFD cursor correctness)

    func testAXTextReplacementMidTextDoesNotDuplicateSuffix() {
        // Cursor after "hello " in "hello world", deleting 1 char (" ") or editing "helo| world"
        let r = AXTextReplacement.apply(
            fullText: "helo world",
            cursorUTF16: 4,
            selectionUTF16: 0,
            backspace: 1,
            insert: "lo"
        )
        XCTAssertEqual(r.newText, "hello world")
        XCTAssertEqual(r.newCursorUTF16, 5)
    }

    func testAXTextReplacementHandlesEmojiAndNFDCombiningMarks() {
        // Leading emoji (2 UTF-16 code units) + NFD "tieng" with combining mark
        let nfdPrefix = "😀 " + "tie\u{0302}" // "😀 tiê" in NFD: 2 + 1 + 4 = 7 UTF-16 units
        let full = nfdPrefix + "ng viet"
        let cursor = nfdPrefix.utf16.count
        let r = AXTextReplacement.apply(
            fullText: full,
            cursorUTF16: cursor,
            selectionUTF16: 0,
            backspace: 1, // deletes "ê" grapheme cluster
            insert: "ế"
        )
        XCTAssertEqual(r.newText, "😀 tiếng viet")
        // Post-NFC prefix + insert = "😀 tiế": 2 (emoji) + 1 (space) + 3 ("tiế") = 6 UTF-16 units
        XCTAssertEqual(r.newCursorUTF16, ("😀 tiế" as String).utf16.count)
    }

    func testAXTextReplacementDropsTrailingAutocompleteSuggestion() {
        let r = AXTextReplacement.apply(
            fullText: "arc://chrome-urls",
            cursorUTF16: 1,
            selectionUTF16: 16,
            backspace: 1,
            insert: "á"
        )
        XCTAssertEqual(r.newText, "á")
        XCTAssertEqual(r.newCursorUTF16, 1)
    }

    func testAXTextReplacementPreservesSuffixAfterMidTextSelection() {
        let r = AXTextReplacement.apply(
            fullText: "foo bar baz",
            cursorUTF16: 4,
            selectionUTF16: 3,
            backspace: 0,
            insert: "qux"
        )
        XCTAssertEqual(r.newText, "foo qux baz")
        XCTAssertEqual(r.newCursorUTF16, 7)
    }

    // MARK: - WordRestoreWindow (Bounded UTF-16 window)

    func testWordRestoreWindowQueryRangeBoundedAt32UTF16() {
        XCTAssertNil(WordRestoreWindow.queryRange(cursorUTF16: 0))
        let short = WordRestoreWindow.queryRange(cursorUTF16: 10)
        XCTAssertEqual(short?.location, 0)
        XCTAssertEqual(short?.length, 10)

        let long = WordRestoreWindow.queryRange(cursorUTF16: 5000)
        XCTAssertEqual(long?.location, 5000 - 32)
        XCTAssertEqual(long?.length, 32)
    }

    func testWordRestoreWindowExtractsWordAfterSingleSpaceOnly() {
        XCTAssertEqual(WordRestoreWindow.extractWord(fromWindow: "xin chào "), "chào")
        XCTAssertEqual(WordRestoreWindow.extractWord(fromWindow: "😀 tiếng "), "tiếng")
        XCTAssertEqual(WordRestoreWindow.extractWord(fromWindow: "hello."), "hello")
        XCTAssertNil(WordRestoreWindow.extractWord(fromWindow: "chào  "), "two spaces: do not restore yet")
        XCTAssertNil(WordRestoreWindow.extractWord(fromWindow: "chào"), "not at space/punctuation")
        XCTAssertNil(WordRestoreWindow.extractWord(fromWindow: "12345 "), "digits are not Vietnamese/ASCII letters")
        XCTAssertNil(WordRestoreWindow.extractWord(fromWindow: ""))
    }
}
