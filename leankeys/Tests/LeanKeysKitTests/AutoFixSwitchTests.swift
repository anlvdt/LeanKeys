import XCTest
import VikeyShim
@testable import LeanKeysKit

private let keys: [Character: UInt16] = [
    "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5, "h": 4, "i": 34, "j": 38, "k": 40, "l": 37, "m": 46,
    "n": 45, "o": 31, "p": 35, "q": 12, "r": 15, "s": 1, "t": 17, "u": 32, "v": 9, "w": 13, "x": 7, "y": 16, "z": 6,
    " ": 49, ".": 47, "\n": 36, "\\": 42, "⌫": 51,
]

/// The master switch for automatic fixes (spec 2026-11-24), through a router over the real engine.
final class AutoFixSwitchTests: XCTestCase {
    private var engine: VikeyEngine!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var fixes: VikeyFixes?

    override func setUp() {
        super.setUp()
        engine = VikeyEngine()
        XCTAssertNotNil(engine, "lk_vikey_init failed")
        suiteName = "AutoFixSwitchTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        cleanEngine()
    }

    override func tearDown() {
        fixes?.uninstall()
        fixes = nil
        cleanEngine()
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// The engine is process-wide: leave it with every automatic fix on.
    private func cleanEngine() {
        engine.setPureTelex(false)
        lk_vikey_set_fix_filter(nil)
        while engine.takeUndo() != nil {}
        VikeyEngine.setDoubleKeyFix(true)
        engine.setVietnamese(true)
        engine.setAutoSwitch(true)
        engine.resetContext()
    }

    private func makeRouter() -> EngineRouter {
        let made = VikeyFixes.inMemory(defaults: defaults)
        fixes = made
        let engine = self.engine!
        return EngineRouter(defaults: defaults, makeVikey: { engine }, fixes: { made },
                            frontmostBundleID: { "com.apple.TextEdit" })
    }

    /// Types `text` on a fresh line, applying results as the macOS key handler does.
    /// `vietnamese` nil leaves the router's language alone; `clear` false continues the word being typed.
    private func type(_ router: EngineRouter, _ text: String, vietnamese: Bool? = true, clear: Bool = true) -> String {
        if let vietnamese { router.setEnabled(vietnamese) }
        if clear { router.clear() }
        var out: [Character] = []
        for ch in text {
            guard let code = keys[Character(ch.lowercased())] ?? keys[ch] else { XCTFail("no key for \(ch)"); continue }
            guard case .handled(let result) = router.intercept(keyCode: code, caps: false, ctrl: false, shift: false)
            else { XCTFail("Vikey is the active engine"); continue }
            if let (deleteCount, inserted, consumed) = result {
                out.removeLast(min(deleteCount, out.count))
                out += inserted
                if consumed { continue }
            }
            if ch == "⌫" { if !out.isEmpty { out.removeLast() } } else { out.append(ch) }
        }
        return String(out)
    }

    func testAutoFixDefaultsOn() {
        XCTAssertTrue(LeanSettings(defaults: defaults).autoFix)
        XCTAssertTrue(makeRouter().autoFix)
    }

    func testAutoFixPersistsAndAppliesAtLaunch() {
        let router = makeRouter()
        router.autoSwitchEnabled = true
        router.autoFix = false
        XCTAssertFalse(defaults.bool(forKey: "LeanKeys.autoFix"))
        XCTAssertNotNil(defaults.object(forKey: "LeanKeys.autoFix"))
        // A relaunch (a new router over the same store) starts pure: English typed with Vietnamese keys stays put.
        cleanEngine()
        let relaunched = makeRouter()
        XCTAssertFalse(relaunched.autoFix)
        XCTAssertEqual(type(relaunched, "treen ", vietnamese: false), "treen ", "no auto switch")
        relaunched.autoFix = true
        XCTAssertEqual(type(relaunched, "treen ", vietnamese: false), "trên ", "auto switch is back")
    }

    func testAutoFixOffKeepsShortcuts() {
        let router = makeRouter()
        router.setShortcuts([("vn", "Việt Nam")])
        router.autoFix = false
        XCTAssertEqual(type(router, "vn "), "Việt Nam ")
    }

    func testAutoFixBackOnKeepsSubSwitches() {
        let router = makeRouter()
        let fixes = self.fixes!
        fixes.doubleKeyFix = false
        router.autoFix = false
        router.autoFix = true
        XCTAssertFalse(fixes.doubleKeyFix)
        XCTAssertTrue(router.autoFix)
        XCTAssertFalse(router.autoSwitchOn, "autoSwitch defaults OFF unless opted in")
    }

    /// The doubled-key ⌫ repair lives in VikeyEngine, not VikeyFixes: it comes back with the master switch.
    func testAutoFixBackOnRestoresDoubleKeyRepair() {
        let router = makeRouter()
        router.autoSwitchEnabled = true
        router.autoFix = false
        router.autoFix = true
        XCTAssertEqual(type(router, "hocjj⌫"), "học")
    }

    /// An explicit English choice made while the switch is off is not undone by turning it back on.
    func testExplicitEnglishWhileOffStaysAfterBackOn() {
        let router = makeRouter()
        router.autoFix = false
        router.setEnabled(false, explicit: true)
        router.autoFix = true
        XCTAssertFalse(router.autoSwitchOn)
        XCTAssertEqual(type(router, "treen ", vietnamese: nil), "treen ", "auto switch does not resume")
    }

    /// Turning the switch off after Vikey switched language by itself puts the user's own language back.
    func testAutoFixOffAfterAutomaticSwitchRestoresUsersLanguage() {
        let router = makeRouter()
        router.autoSwitchEnabled = true
        router.setEnabled(true)
        _ = type(router, "push ", vietnamese: nil)
        XCTAssertFalse(engine.isVietnamese, "precondition: Vikey switched to English by itself")
        XCTAssertEqual(router.languageBeforeAutoSwitch, true)
        let posted = expectation(forNotification: .leanKeysLanguageChanged, object: nil) {
            ($0.userInfo?["vietnamese"] as? Bool) == true
        }
        router.autoFix = false
        wait(for: [posted], timeout: 2)
        XCTAssertTrue(engine.isVietnamese)
        XCTAssertNil(router.languageBeforeAutoSwitch)
        XCTAssertEqual(type(router, "treen ", vietnamese: nil), "trên ", "pure Telex in Vietnamese")
    }

    /// Control: the user chose English explicitly, so turning the switch off leaves it.
    func testAutoFixOffKeepsExplicitEnglish() {
        let router = makeRouter()
        router.setEnabled(false, explicit: true)
        router.autoFix = false
        XCTAssertFalse(engine.isVietnamese)
        XCTAssertNil(router.languageBeforeAutoSwitch)
    }

    func testTogglingMidWordStartsFreshWord() {
        let router = makeRouter()
        XCTAssertEqual(type(router, "vie"), "vie")
        XCTAssertEqual(router.mirror.currentWord, "vie")
        router.autoFix = false
        XCTAssertEqual(router.mirror.currentWord, "", "the word is forgotten, nothing was edited")
        XCTAssertEqual(type(router, "t ", vietnamese: nil, clear: false), "t ", "a fresh word")
        XCTAssertEqual(type(router, "vie", vietnamese: nil), "vie")
        router.autoFix = true
        XCTAssertEqual(router.mirror.currentWord, "")
        XCTAssertEqual(type(router, "t ", vietnamese: nil, clear: false), "t ")
    }
}
