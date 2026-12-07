import Foundation
import XCTest
@testable import LeanKeysKit

final class InjectionTuningTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "InjectionTuningTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    // MARK: - Settle policy

    func testDefaults() {
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 1000)
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, defaults: defaults), 8000)
        XCTAssertEqual(InjectionTuning.settleMicros(.other, defaults: defaults), 5000, "other methods keep Gõ Nhanh's 5 ms")
    }

    func testUpstreamValues() {
        XCTAssertEqual(InjectionTuning.upstreamSettleMicros(.fast), 5000)
        XCTAssertEqual(InjectionTuning.upstreamSettleMicros(.slow), 20000)
        XCTAssertEqual(InjectionTuning.upstreamSettleMicros(.other), 5000)
    }

    func testOverrides() {
        defaults.set(2500, forKey: "LeanKeys.settleMicros.fast")
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 2500)
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, defaults: defaults), 8000, "the fast override leaves slow alone")

        defaults.set(12000, forKey: "LeanKeys.settleMicros.slow")
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, defaults: defaults), 12000)
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 2500)
        XCTAssertEqual(InjectionTuning.settleMicros(.other, defaults: defaults), 5000, "other ignores both overrides")
    }

    func testZeroOverrideIsHonoured() {
        defaults.set(0, forKey: "LeanKeys.settleMicros.fast")
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 0)
    }

    func testClamping() {
        defaults.set(-5, forKey: "LeanKeys.settleMicros.fast")
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 0)
        defaults.set(99999, forKey: "LeanKeys.settleMicros.slow")
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, defaults: defaults), 30000)
        defaults.set(30000, forKey: "LeanKeys.settleMicros.fast")
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 30000)
    }

    func testNonNumericOverrideIsIgnored() {
        defaults.set("fast please", forKey: "LeanKeys.settleMicros.fast")
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 1000)
        defaults.removeObject(forKey: "LeanKeys.settleMicros.fast")
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 1000)
    }

    func testOtherOverride() {
        defaults.set(1500, forKey: "LeanKeys.settleMicros.other")
        XCTAssertEqual(InjectionTuning.settleMicros(.other, defaults: defaults), 1500)
        XCTAssertEqual(InjectionTuning.settleMicros(.fast, defaults: defaults), 1000, "the other override leaves fast alone")
    }

    // MARK: - Per-method delay override

    func testDelaysWithoutOverrideAreTheDetectedOnes() {
        let d = InjectionTuning.delays(for: "slow:notion", bundleID: "com.microsoft.VSCode", (12000, 25000, 12000), defaults: defaults)
        XCTAssertEqual([d.0, d.1, d.2], [12000, 25000, 12000], "an untuned detection keeps Gõ Nhanh's delays")
    }

    func testTunedDelays() {
        let browser = InjectionTuning.delays(for: "emptyChar:browser", bundleID: "com.microsoft.edgemac", (3000, 8000, 3000), defaults: defaults)
        XCTAssertEqual([browser.0, browser.1, browser.2], [1000, 2000, 1000])
        let chrome = InjectionTuning.delays(for: "emptyChar:browser", bundleID: "com.google.Chrome", (3000, 8000, 3000), defaults: defaults)
        XCTAssertEqual([chrome.0, chrome.1, chrome.2], [0, 0, 0], "Chrome was measured with no waits")
        let code = InjectionTuning.delays(for: "slow:code", bundleID: "com.microsoft.VSCode", (8000, 25000, 8000), defaults: defaults)
        XCTAssertEqual([code.0, code.1, code.2], [1000, 3000, 1000])
    }

    func testTuningOnlyInListedApps() {
        let unlisted = InjectionTuning.delays(for: "slow:code", bundleID: "com.example.unlisted", (8000, 25000, 8000),
                                              defaults: defaults)
        XCTAssertEqual([unlisted.0, unlisted.1, unlisted.2], [8000, 25000, 8000], "an unlisted app keeps fallback delays")
        let ghostty = InjectionTuning.delays(for: "slow:terminal", bundleID: "com.mitchellh.ghostty", (8000, 25000, 8000),
                                             defaults: defaults)
        XCTAssertEqual([ghostty.0, ghostty.1, ghostty.2], [2000, 6000, 2000], "GPU terminal uses lower-latency profile")
        let cursor = InjectionTuning.delays(for: "slow:code", bundleID: "com.todesktop.230313mzl4w4u92", (8000, 25000, 8000),
                                            defaults: defaults)
        XCTAssertEqual([cursor.0, cursor.1, cursor.2], [1000, 3000, 1000], "Cursor uses tuned fast code delays")
        let firefox = InjectionTuning.delays(for: "emptyChar:browser", bundleID: "org.mozilla.firefox-unlisted",
                                             (3000, 8000, 3000), defaults: defaults)
        XCTAssertEqual([firefox.0, firefox.1, firefox.2], [3000, 8000, 3000])
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, name: "slow:code", bundleID: "com.example.unlisted",
                                                    defaults: defaults), 8000)
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, name: "slow:terminal", bundleID: "com.mitchellh.ghostty",
                                                    defaults: defaults), 2000)
        XCTAssertEqual(InjectionTuning.settleMicros(.other, name: "emptyChar:browser", bundleID: nil, defaults: defaults), 5000)
        defaults.set("2000,4000,2000", forKey: "LeanKeys.delays.slow:code")
        let overridden = InjectionTuning.delays(for: "slow:code", bundleID: "com.example.unlisted", (8000, 25000, 8000),
                                                defaults: defaults)
        XCTAssertEqual([overridden.0, overridden.1, overridden.2], [2000, 4000, 2000], "the user's override applies anywhere")
    }

    func testTunedSettle() {
        XCTAssertEqual(InjectionTuning.settleMicros(.other, name: "emptyChar:browser", bundleID: "com.microsoft.edgemac", defaults: defaults), 1000)
        XCTAssertEqual(InjectionTuning.settleMicros(.other, name: "emptyChar:browser", bundleID: "com.google.Chrome", defaults: defaults), 0)
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, name: "slow:code", bundleID: "com.microsoft.VSCode", defaults: defaults), 1000)
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, name: "slow:notion", bundleID: "com.microsoft.VSCode", defaults: defaults), 8000)
        XCTAssertEqual(InjectionTuning.settleMicros(.other, name: nil, bundleID: "com.microsoft.VSCode", defaults: defaults), 5000)
        defaults.set(4000, forKey: "LeanKeys.settleMicros.slow")
        XCTAssertEqual(InjectionTuning.settleMicros(.slow, name: "slow:code", bundleID: "com.microsoft.VSCode", defaults: defaults), 4000,
                       "the class override still wins")
    }

    func testDelaysOverrideByMethodName() {
        defaults.set("1000, 2000,500", forKey: "LeanKeys.delays.emptyChar:browser")
        let d = InjectionTuning.delays(for: "emptyChar:browser", bundleID: "com.google.Chrome", (3000, 8000, 3000), defaults: defaults)
        XCTAssertEqual([d.0, d.1, d.2], [1000, 2000, 500])
        let other = InjectionTuning.delays(for: "slow:notion", bundleID: "com.microsoft.VSCode", (12000, 25000, 12000), defaults: defaults)
        XCTAssertEqual([other.0, other.1, other.2], [12000, 25000, 12000], "only the named method changes")
    }

    func testDelaysOverrideIsClampedAndMalformedIsIgnored() {
        defaults.set("-1,99999,0", forKey: "LeanKeys.delays.slow:notion")
        let c = InjectionTuning.delays(for: "slow:notion", bundleID: "com.microsoft.VSCode", (12000, 25000, 12000), defaults: defaults)
        XCTAssertEqual([c.0, c.1, c.2], [0, 30000, 0])
        for bad in ["1,2", "a,b,c", "1,2,3,4", ""] {
            defaults.set(bad, forKey: "LeanKeys.delays.slow:notion")
            let d = InjectionTuning.delays(for: "slow:notion", bundleID: "com.microsoft.VSCode", (12000, 25000, 12000), defaults: defaults)
            XCTAssertEqual([d.0, d.1, d.2], [12000, 25000, 12000], "\(bad) is ignored")
            defaults.set(bad, forKey: "LeanKeys.delays.slow:code")
            let t = InjectionTuning.delays(for: "slow:code", bundleID: "com.microsoft.VSCode", (8000, 25000, 8000), defaults: defaults)
            XCTAssertEqual([t.0, t.1, t.2], [1000, 3000, 1000], "\(bad) falls back to the tuned delays")
        }
    }

    // MARK: - Latency harness

    func testBlockingModel() {
        let d: (UInt32, UInt32, UInt32) = (200, 800, 500)
        // 3 backspaces, one wait, one chunk, settle.
        XCTAssertEqual(InjectionTuning.blockingMicros(bs: 3, textUTF16: 5, delays: d, settle: 5000), 600 + 800 + 500 + 5000)
        // No backspaces: no wait.
        XCTAssertEqual(InjectionTuning.blockingMicros(bs: 0, textUTF16: 1, delays: d, settle: 1000), 500 + 1000)
        // 21 UTF-16 units: two chunks; charByChar: one chunk per unit.
        XCTAssertEqual(InjectionTuning.blockingMicros(bs: 0, textUTF16: 21, delays: d, settle: 0), 1000)
        XCTAssertEqual(InjectionTuning.blockingMicros(bs: 0, textUTF16: 3, delays: d, settle: 0, charByChar: true), 1500)
        // emptyCharPrefix: one prefix sleep and one extra backspace.
        XCTAssertEqual(InjectionTuning.blockingMicros(bs: 1, textUTF16: 3, delays: d, settle: 0, emptyCharPrefix: true),
                       200 + 2 * 200 + 800 + 500)
    }

    private struct Profile {
        let name: String
        let delays: (UInt32, UInt32, UInt32)
        let settleClass: InjectionTuning.SettleClass
        var emptyCharPrefix = false
        var method = "default"
        var bundleID: String? = nil
    }

    /// The delay tuples detectMethod() really returns for the common apps.
    private let profiles = [
        Profile(name: "fast, no bundle id (200,800,500)", delays: (200, 800, 500), settleClass: .fast),
        Profile(name: "fast, default app (1000,3000,1500)", delays: (1000, 3000, 1500), settleClass: .fast),
        Profile(name: "slow, Office (3000,8000,3000)", delays: (3000, 8000, 3000), settleClass: .slow),
        Profile(name: "slow, Terminal/VS Code (8000,25000,8000)", delays: (8000, 25000, 8000), settleClass: .slow, method: "slow:code", bundleID: "com.microsoft.VSCode"),
        Profile(name: "emptyChar, Chrome (3000,8000,3000)", delays: (3000, 8000, 3000), settleClass: .other, emptyCharPrefix: true, method: "emptyChar:browser", bundleID: "com.google.Chrome"),
    ]
    private let edits = [(bs: 1, chars: 3), (bs: 3, chars: 5)]

    /// Replays injectViaBackspace's sleep sequence with a no-op event sink and times it on the wall clock.
    private func replay(bs: Int, chars: Int, delays: (UInt32, UInt32, UInt32), settle: UInt32, emptyCharPrefix: Bool,
                        post: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        var bs = bs
        if emptyCharPrefix {
            post(); usleep(delays.0 > 0 ? delays.0 : 1000); bs += 1
        }
        for _ in 0 ..< bs { post(); usleep(delays.0) }
        if bs > 0 { usleep(delays.1) }
        var offset = 0
        while offset < chars { post(); if delays.2 > 0 { usleep(delays.2) }; offset += 20 }
        usleep(settle)
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1000
    }

    /// Prints the before/after table (Gõ Nhanh's settle vs LeanKeys' defaults). Asserts only what the clock can
    /// promise: a replay never takes less than the model says.
    func testLatencyTable() {
        var posts = 0
        let iterations = 5
        var lines = ["", "profile | edit | model before→after ms | measured before→after ms"]
        for p in profiles {
            for e in edits {
                let before = InjectionTuning.upstreamSettleMicros(p.settleClass)
                let after = InjectionTuning.settleMicros(p.settleClass, name: p.method, bundleID: p.bundleID, defaults: defaults)
                let delays = InjectionTuning.delays(for: p.method, bundleID: p.bundleID, p.delays, defaults: defaults)
                let mBefore = InjectionTuning.blockingMicros(bs: e.bs, textUTF16: e.chars, delays: p.delays, settle: before,
                                                             emptyCharPrefix: p.emptyCharPrefix)
                let mAfter = InjectionTuning.blockingMicros(bs: e.bs, textUTF16: e.chars, delays: delays, settle: after,
                                                            emptyCharPrefix: p.emptyCharPrefix)
                var tBefore = [Double](), tAfter = [Double]()
                for _ in 0 ..< iterations {
                    tBefore.append(replay(bs: e.bs, chars: e.chars, delays: p.delays, settle: before,
                                          emptyCharPrefix: p.emptyCharPrefix) { posts += 1 })
                    tAfter.append(replay(bs: e.bs, chars: e.chars, delays: delays, settle: after,
                                         emptyCharPrefix: p.emptyCharPrefix) { posts += 1 })
                }
                let medBefore = tBefore.sorted()[iterations / 2], medAfter = tAfter.sorted()[iterations / 2]
                XCTAssertGreaterThanOrEqual(medBefore, Double(mBefore))
                XCTAssertGreaterThanOrEqual(medAfter, Double(mAfter))
                lines.append(String(format: "%@ | bs=%d, %d chars | %.1f → %.1f | %.1f → %.1f",
                                    p.name, e.bs, e.chars, Double(mBefore) / 1000, Double(mAfter) / 1000,
                                    medBefore / 1000, medAfter / 1000))
            }
        }
        XCTAssertGreaterThan(posts, 0)
        print(lines.joined(separator: "\n"))
    }
}

/// Editors inside a browser page (ProseMirror, Lexical, Quill, contenteditable: AXTextArea or AXWebArea) do not get the
/// address-bar method: its leading U+202F made ProseMirror drop the Backspaces after it ("Hoom" gave "Ho\u{202F}ôm").
final class BrowserEditorInjectionTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let d = UserDefaults(suiteName: "BrowserEditorInjectionTests-\(UUID().uuidString)")!
        return d
    }

    /// Measured: only selecting and typing over is right in ProseMirror; every backspace method loses keys there.
    func testDefaultSelectsAndTypesOver() {
        XCTAssertEqual(BrowserEditorInjection.method(defaults: defaults()), .selection)
    }

    func testHiddenOverride() {
        let d = defaults()
        for (value, method) in [("fast", BrowserEditorInjection.Method.fast), ("slow", .slow),
                                ("charByChar", .charByChar), ("emptyCharPrefix", .emptyCharPrefix),
                                ("selection", .selection)] {
            d.set(value, forKey: BrowserEditorInjection.overrideKey)
            XCTAssertEqual(BrowserEditorInjection.method(defaults: d), method, value)
        }
        d.set("nonsense", forKey: BrowserEditorInjection.overrideKey)
        XCTAssertEqual(BrowserEditorInjection.method(defaults: d), BrowserEditorInjection.defaultMethod)
    }

    /// A ProseMirror editor outside a browser (the Claude desktop app's prompt box is tiptap/ProseMirror in Electron)
    /// also gets selection: recognised by its DOM class, read through Accessibility.
    func testElectronDetection() {
        XCTAssertFalse(BrowserEditorInjection.isElectronApp(bundleID: "com.apple.TextEdit"))
        XCTAssertFalse(BrowserEditorInjection.isElectronApp(bundleID: "com.example.not.installed"))
    }

    func testProseMirrorRecognisedByDOMClass() {
        XCTAssertTrue(BrowserEditorInjection.isProseMirror(role: "AXTextArea", domClasses: ["tiptap", "ProseMirror", "ProseMirror-focused"]))
        XCTAssertFalse(BrowserEditorInjection.isProseMirror(role: "AXTextField", domClasses: ["ProseMirror"]))
        XCTAssertFalse(BrowserEditorInjection.isProseMirror(role: "AXTextArea", domClasses: ["monaco-editor"]))
        XCTAssertFalse(BrowserEditorInjection.isProseMirror(role: "AXTextArea", domClasses: []))
    }

    func testSelectionWaitsAreZeroOnlyForProseMirror() {
        let pm = InjectionTuning.selectionWaits(name: "sel:prosemirror", (0, 0, 0))
        XCTAssertEqual([pm.0, pm.1, pm.2], [0, 0, 0])
        XCTAssertEqual(InjectionTuning.tuning(for: "sel:prosemirror", bundleID: "com.anthropic.claudefordesktop")?.settle, 0)
        for name in ["sel:combo", "sel:search", "sel:jb", nil] {
            let w = InjectionTuning.selectionWaits(name: name, (0, 0, 0))
            XCTAssertEqual([w.0, w.1, w.2], [1000, 3000, 2000], "\(name ?? "nil")")
        }
        let jb = InjectionTuning.selectionWaits(name: "sel:jb", (500, 0, 700))
        XCTAssertEqual([jb.0, jb.1, jb.2], [500, 3000, 700])
        XCTAssertEqual(InjectionTuning.tuning(for: "sel:jb", bundleID: "com.jetbrains.intellij")?.settle, 2000)
    }
}
