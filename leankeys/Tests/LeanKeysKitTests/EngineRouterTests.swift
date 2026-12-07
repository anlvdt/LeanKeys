import XCTest
@testable import LeanKeysKit

/// Records every call. Models a word buffer: once a key went in since the last reset, the next edit deletes one
/// character (a stale buffer shows up as deleteCount > 0).
private final class FakeEngine: TypingEngine {
    var processCalls = 0
    var resetCalls = 0
    var setVietnameseCalls: [Bool] = []
    var setSpellCheckCalls: [Bool] = []
    var setModernToneCalls: [Bool] = []
    var isVietnamese = true
    var buffered = 0
    /// When set, returned as is instead of the buffer model.
    var scripted: EngineEdit??

    func process(keyCode: UInt16, caps: Bool, shift: Bool) -> EngineEdit? {
        processCalls += 1
        if let scripted { return scripted }
        let edit = EngineEdit(deleteCount: buffered > 0 ? 1 : 0, text: ["x"], languageChanged: false)
        buffered += 1
        return edit
    }

    func resetContext() {
        resetCalls += 1
        buffered = 0
    }

    func setVietnamese(_ on: Bool) {
        setVietnameseCalls.append(on)
        isVietnamese = on
    }

    func setSpellCheck(_ on: Bool) {
        setSpellCheckCalls.append(on)
    }

    func setModernTone(_ on: Bool) {
        setModernToneCalls.append(on)
    }
}

private func isPass(_ result: InterceptResult) -> Bool {
    if case .passToGoNhanh = result { return true }
    return false
}

private func handled(_ result: InterceptResult) -> (Int, [Character], Bool)?? {
    if case .handled(let r) = result { return .some(r) }
    return .none
}

final class EngineRouterTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var fake: FakeEngine!
    private var factoryCalls = 0

    override func setUp() {
        super.setUp()
        suiteName = "EngineRouterTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        fake = FakeEngine()
        factoryCalls = 0
    }

    override func tearDown() {
        // Restore process-wide Vikey C++ globals so standalone Vikey/UndoShim test suites start clean.
        if let engine = VikeyEngine() {
            engine.setSpellCheck(true)
            engine.setVietnamese(true)
            engine.resetContext()
        }
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeRouter(failingVikey: Bool = false) -> EngineRouter {
        return EngineRouter(defaults: defaults, makeVikey: { [unowned self] in
            self.factoryCalls += 1
            return failingVikey ? nil : self.fake
        })
    }

    private func press(_ router: EngineRouter, ctrl: Bool = false) -> InterceptResult {
        router.intercept(keyCode: 0, caps: false, ctrl: ctrl, shift: false)
    }

    func testDefaultIsVikey() {
        let router = makeRouter()
        XCTAssertEqual(router.active, .vikey)
        XCTAssertNil(router.fallbackReason)
        XCTAssertEqual(factoryCalls, 1, "the default engine is built at start")
        XCTAssertNil(defaults.string(forKey: "LeanKeys.engine"), "the default is not written back")

        router.setMethod(1)
        XCTAssertEqual(router.active, .gonhanh, "VNI still falls back to Gõ Nhanh")
        XCTAssertEqual(router.fallbackReason, "vni")
        XCTAssertTrue(isPass(press(router)))
    }

    /// The engine picker is gone: a user who had picked Gõ Nhanh gets Vikey under Telex after the update.
    func testStoredGoNhanhEngineIsIgnored() {
        defaults.set("gonhanh", forKey: "LeanKeys.engine")
        let router = makeRouter()
        XCTAssertEqual(router.active, .vikey)
        XCTAssertNil(router.fallbackReason)
    }

    /// Automatic language switching is gone: a stored opt-in does not bring it back. With the real engine, an English
    /// word typed in Vietnamese mode gets its keys back (spell check) and the language stays Vietnamese.
    func testStoredAutoSwitchIsIgnored() {
        defaults.set(true, forKey: "LeanKeys.autoSwitch")
        let (router, engine) = convertRouter()
        router.setEnabled(true, explicit: true)
        typeKeys(router, [8, 37, 0, 1, 1, 49]) // c l a s s Space
        XCTAssertTrue(router.currentVietnamese)
        XCTAssertTrue(engine.isVietnamese, "Vikey did not switch to English by itself")
        XCTAssertNil(router.languageBeforeAutoSwitch)
    }

    /// Spell check is on by default, reads the old "Tự sửa khi gõ" value, and reaches Vikey without a restart.
    func testSpellCheckSetterReachesVikey() {
        let router = makeRouter()
        XCTAssertTrue(router.spellCheck)
        XCTAssertEqual(fake.setSpellCheckCalls.last, true, "applied when Vikey is built")
        router.spellCheck = false
        XCTAssertEqual(fake.setSpellCheckCalls.last, false)
        XCTAssertEqual(defaults.object(forKey: "LeanKeys.autoFix") as? Bool, false)
        XCTAssertFalse(makeRouter().spellCheck)

        defaults.set(false, forKey: "LeanKeys.autoFix")
        fake.setSpellCheckCalls.removeAll()
        _ = makeRouter()
        XCTAssertEqual(fake.setSpellCheckCalls.last, false, "a user who had turned Tự sửa khi gõ off starts with it off")
    }

    func testVikeySelectedHandles() {
        let router = makeRouter()
        XCTAssertEqual(router.active, .vikey)

        fake.scripted = .some(EngineEdit(deleteCount: 2, text: ["á", "b"], languageChanged: false))
        guard let some = handled(press(router)), let r = some else { return XCTFail("expected .handled(edit)") }
        XCTAssertEqual(r.0, 2)
        XCTAssertEqual(r.1, ["á", "b"])
        XCTAssertTrue(r.2)

        fake.scripted = .some(nil)
        guard let none = handled(press(router)) else { return XCTFail("expected .handled(nil)") }
        XCTAssertNil(none)
    }

    func testVNIForcesGoNhanh() {
        let router = makeRouter()
        router.setMethod(1)
        XCTAssertEqual(router.active, .gonhanh)
        XCTAssertEqual(router.fallbackReason, "vni")
        XCTAssertTrue(isPass(press(router)))

        router.setMethod(0)
        XCTAssertEqual(router.active, .vikey)
        XCTAssertNil(router.fallbackReason)
    }

    func testVikeyInitFailureFallsBack() {
        let router = makeRouter(failingVikey: true)
        XCTAssertEqual(router.active, .gonhanh)
        XCTAssertEqual(router.fallbackReason, "vikey-init-failed")
        XCTAssertTrue(isPass(press(router)))
        router.setMethod(1)
        router.setMethod(0)
        _ = press(router)
        XCTAssertEqual(router.fallbackReason, "vikey-init-failed")
        XCTAssertEqual(factoryCalls, 1, "a failed init is not retried")
    }

    func testBypassResetsAndPassesThrough() {
        let router = makeRouter()
        let resets = fake.resetCalls
        let result = press(router, ctrl: true)
        guard let r = handled(result) else { return XCTFail("expected .handled(nil)") }
        XCTAssertNil(r)
        XCTAssertEqual(fake.resetCalls, resets + 1)
        XCTAssertEqual(fake.processCalls, 0, "a Ctrl chord never reaches Vikey")
    }

    func testLeavingVikeyForVNIClearsState() {
        let router = makeRouter()
        _ = press(router)
        let resets = fake.resetCalls
        router.setMethod(1)
        XCTAssertGreaterThan(fake.resetCalls, resets)
    }

    func testLanguageChangeNotification() {
        let router = makeRouter()
        fake.isVietnamese = false
        fake.scripted = .some(EngineEdit(deleteCount: 0, text: [], languageChanged: true))
        let expected = fake.isVietnamese
        let posted = expectation(forNotification: .leanKeysLanguageChanged, object: nil) { note in
            note.userInfo?["vietnamese"] as? Bool == expected
        }
        guard let some = handled(press(router)), let r = some else { return XCTFail("expected .handled(edit)") }
        XCTAssertEqual(r.0, 0)
        XCTAssertTrue(r.1.isEmpty)
        wait(for: [posted], timeout: 2)
    }

    func testSetEnabledForwardsToVikey() {
        let router = makeRouter()
        router.setEnabled(false)
        XCTAssertEqual(fake.setVietnameseCalls.last, false)
    }

    func testClearResetsVikey() {
        let router = makeRouter()
        _ = press(router)
        let resets = fake.resetCalls
        router.clear()
        XCTAssertEqual(fake.resetCalls, resets + 1)
    }

    func testKeyPassesThroughIsNotConsumed() {
        // Ruling R12: an edit whose key must still be typed reports keyConsumed == false.
        let router = makeRouter()
        fake.scripted = .some(EngineEdit(deleteCount: 4, text: Array("test"), languageChanged: false, keyPassesThrough: true))
        let r = handled(press(router))
        XCTAssertEqual(r??.0, 4)
        XCTAssertEqual(r??.1, Array("test"))
        XCTAssertEqual(r??.2, false)

        fake.scripted = .some(EngineEdit(deleteCount: 1, text: ["x"], languageChanged: false))
        XCTAssertEqual(handled(press(router))??.2, true, "an ordinary edit stays consumed")
    }

    // MARK: - Ruling R25: only the user's own off pauses auto switch; on always restores it

    /// Vikey switches to English by itself; the router announces it.
    private func selfSwitchToEnglish(_ router: EngineRouter) {
        fake.isVietnamese = false
        fake.scripted = .some(EngineEdit(deleteCount: 0, text: [], languageChanged: true))
        _ = press(router)
        fake.scripted = nil
    }

    func testLanguageBeforeAutoSwitchIsTheUsersUntilTheNextExplicitChoice() {
        let router = makeRouter()
        router.setEnabled(true, explicit: true)
        XCTAssertNil(router.languageBeforeAutoSwitch)
        selfSwitchToEnglish(router)
        XCTAssertEqual(router.languageBeforeAutoSwitch, true)
        router.setEnabled(false) // echo: not the user's choice
        fake.isVietnamese = true
        fake.scripted = .some(EngineEdit(deleteCount: 0, text: [], languageChanged: true))
        _ = press(router) // back to Vietnamese, then English again
        selfSwitchToEnglish(router)
        XCTAssertEqual(router.languageBeforeAutoSwitch, true, "the first automatic switch keeps the user's value")
        router.setEnabled(false, explicit: true)
        XCTAssertNil(router.languageBeforeAutoSwitch)
    }

    func testModernToneForwardsToVikey() {
        let router = makeRouter()
        router.setModernTone(false)
        XCTAssertEqual(fake.setModernToneCalls.last, false)
        router.setModernTone(true)
        XCTAssertEqual(fake.setModernToneCalls.last, true)
    }

    // MARK: ⌃⌫ convert (design 5.1), real engine

    private func convertRouter(bundle: String = "com.apple.Notes") -> (EngineRouter, VikeyEngine) {
        let engine = VikeyEngine()!
        engine.resetContext()
        let router = EngineRouter(defaults: defaults, makeVikey: { engine }, frontmostBundleID: { bundle })
        return (router, engine)
    }

    private func typeKeys(_ router: EngineRouter, _ keys: [UInt16]) {
        for k in keys { _ = router.intercept(keyCode: k, caps: false, ctrl: false, shift: false) }
    }

    // c o s space
    private let cosKeys: [UInt16] = [8, 31, 1, 49]

    func testConvertLastWord() {
        let (router, _) = convertRouter()
        typeKeys(router, cosKeys)
        let result = router.convertLastWord()
        XCTAssertEqual(result?.0, 3)
        XCTAssertEqual(result.map { String($0.1) }, "cos ")
        XCTAssertEqual(result?.2, true)
        XCTAssertEqual(router.mirror.typedTail, "cos ")
    }

    /// ⌃⌫ changes the word, not the language. Nothing is announced (the menu
    /// bar stays VI) and the next word is Vietnamese; before, "cos " ⌃⌫ put the app in English for good.
    func testConvertLastWordWithAutoSwitchOffKeepsTheLanguage() {
        let (router, engine) = convertRouter()
        router.setEnabled(true, explicit: true)
        // Earlier tests post their announcements to main asynchronously: let them land first.
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)
        let announced = expectation(forNotification: .leanKeysLanguageChanged, object: nil)
        announced.isInverted = true
        typeKeys(router, cosKeys)
        XCTAssertEqual(router.convertLastWord().map { String($0.1) }, "cos ")
        wait(for: [announced], timeout: 0.3)
        XCTAssertTrue(router.currentVietnamese)
        XCTAssertTrue(engine.isVietnamese)
        XCTAssertNil(router.languageBeforeAutoSwitch)
    }

    /// ⌃⌫ is the user's own key, not an automatic fix: it works with spell check off.
    func testConvertLastWordWorksWithSpellCheckOff() {
        let (router, _) = convertRouter()
        router.spellCheck = false
        typeKeys(router, cosKeys)
        XCTAssertEqual(router.convertLastWord().map { String($0.1) }, "cos ")
    }

    func testConvertLastWordIsNilInCodeApps() {
        let (router, _) = convertRouter(bundle: "com.apple.Terminal")
        typeKeys(router, cosKeys)
        XCTAssertNil(router.convertLastWord())
    }

    /// Final review F1: the key then reaches the app, which edits the text itself; the router and the shim start over.
    func testConvertLastWordGuardResetsRouterAndShimInCodeApps() {
        let (router, engine) = convertRouter(bundle: "com.microsoft.VSCode")
        typeKeys(router, [8, 31, 1])
        XCTAssertFalse(router.mirror.currentWord.isEmpty)
        XCTAssertNil(router.convertLastWord())
        XCTAssertTrue(router.mirror.currentWord.isEmpty, "the router dropped its mirror word")
        XCTAssertNil(engine.convertLastWord(), "the shim started over: no word left to convert")
    }

    /// Ruling 14: with Vietnamese off by the user, ⌃⌫ passes through untouched.
    func testConvertLastWordPassesThroughWhenVietnameseIsOff() {
        let (router, _) = convertRouter()
        router.setEnabled(false, explicit: true)
        typeKeys(router, cosKeys)
        XCTAssertNil(router.convertLastWord())
    }

    func testConvertLastWordIsNilOnAFreshLineAndDropsTheMirror() {
        let (router, _) = convertRouter()
        router.clear()
        XCTAssertNil(router.convertLastWord())
        typeKeys(router, [8, 31])
        XCTAssertFalse(router.mirror.currentWord.isEmpty)
        XCTAssertNil(router.convertLastWord(), "mid-word: nothing to convert yet; the key goes to the app")
        XCTAssertTrue(router.mirror.currentWord.isEmpty, "the router dropped its mirror word (the shim reset itself in convertLastWord)")
    }

    func testConvertLastWordIsNilForGoNhanh() {
        let router = makeRouter()
        router.setMethod(1)
        XCTAssertNil(router.convertLastWord())
    }

    // MARK: - Mirrored settings, Enter AX gating, and Option/immediate shortcuts

    func testMirroredSettingsAreStoredAndAppliedWithoutSilentDrops() {
        let (router, _) = convertRouter()

        router.setSkipWShortcut(true)
        router.setBracketShortcut(false)
        router.setFreeTone(true)
        router.setAutoCapitalize(true)

        XCTAssertTrue(router.skipWShortcut)
        XCTAssertFalse(router.bracketShortcut)
        XCTAssertTrue(router.freeTone)
        XCTAssertTrue(router.autoCapitalizeSetting)

        // Standalone 'w' (0x0D) passes through as raw 'w' when skipWShortcut is enabled.
        guard case .handled(let wResult) = router.intercept(keyCode: 13, caps: false, ctrl: false, shift: false) else {
            return XCTFail("expected Vikey handled")
        }
        XCTAssertNil(wResult, "skipWShortcut keeps standalone w raw")

        // ']' (0x1E) stays literal when bracketShortcut is false.
        router.clear()
        guard case .handled(let bracketResult) = router.intercept(keyCode: 30, caps: false, ctrl: false, shift: false) else {
            return XCTFail("expected Vikey handled")
        }
        XCTAssertNil(bracketResult, "bracketShortcut=false keeps ] literal")
    }

    func testOptionAndImmediateSymbolShortcutsExpandUnderVikey() {
        let (router, _) = convertRouter()
        router.setShortcuts([
            ("√√", "✅"),
            ("->", "→"),
        ])

        // Option+V ('√') twice: first passes through, second expands to "✅" deleting the first '√'.
        guard case .handled(let opt1) = router.intercept(keyCode: 9, caps: false, ctrl: false, shift: false, option: true, char: "√") else {
            return XCTFail("expected handled")
        }
        XCTAssertNil(opt1)
        guard case .handled(let opt2?) = router.intercept(keyCode: 9, caps: false, ctrl: false, shift: false, option: true, char: "√") else {
            return XCTFail("expected Option shortcut expansion")
        }
        XCTAssertEqual(opt2.0, 1)
        XCTAssertEqual(String(opt2.1), "✅")
        XCTAssertTrue(opt2.2)

        // Immediate symbol shortcut "->" (minus 27, Shift+dot 47 = '>').
        router.clear()
        _ = router.intercept(keyCode: 27, caps: false, ctrl: false, shift: false)
        guard case .handled(let arrow?) = router.intercept(keyCode: 47, caps: true, ctrl: false, shift: true) else {
            return XCTFail("expected immediate symbol shortcut expansion")
        }
        XCTAssertEqual(arrow.0, 1)
        XCTAssertEqual(String(arrow.1), "→")
        XCTAssertTrue(arrow.2)
    }

    func testSkipWShortcutKeepsWholeLeadingWWordRawAndBackspacesCleanly() {
        let (router, _) = convertRouter()
        router.setSkipWShortcut(true)
        router.setShortcuts([("wc", "World Cup")])

        // "work " (w=13, o=31, r=15, k=40, space=49): must not compose "ork" → "ỏk".
        for k: UInt16 in [13, 31, 15, 40, 49] {
            guard case .handled(let r) = router.intercept(keyCode: k, caps: false, ctrl: false, shift: false) else {
                return XCTFail("expected handled")
            }
            XCTAssertNil(r, "key \(k) inside leading-w word must stay raw")
        }

        // Backspace out of leading 'w' then "aa" → "â" (a=0).
        _ = router.intercept(keyCode: 13, caps: false, ctrl: false, shift: false) // w
        _ = router.intercept(keyCode: 51, caps: false, ctrl: false, shift: false) // backspace
        _ = router.intercept(keyCode: 0, caps: false, ctrl: false, shift: false)  // a
        guard case .handled(let aa?) = router.intercept(keyCode: 0, caps: false, ctrl: false, shift: false) else {
            return XCTFail("expected â after deleting leading w")
        }
        XCTAssertEqual(String(aa.1), "â")

        // Mid-word 'w' ("tuw" -> "tư"): t=17, u=32, w=13.
        router.clear()
        _ = router.intercept(keyCode: 17, caps: false, ctrl: false, shift: false)
        _ = router.intercept(keyCode: 32, caps: false, ctrl: false, shift: false)
        guard case .handled(let uw?) = router.intercept(keyCode: 13, caps: false, ctrl: false, shift: false) else {
            return XCTFail("expected thư/tư mid-word w")
        }
        XCTAssertEqual(String(uw.1), "ư")

        // Shortcut starting with 'w' ("wc ") still expands at space.
        router.clear()
        _ = router.intercept(keyCode: 13, caps: false, ctrl: false, shift: false)
        _ = router.intercept(keyCode: 8, caps: false, ctrl: false, shift: false)
        guard case .handled(let sc?) = router.intercept(keyCode: 49, caps: false, ctrl: false, shift: false) else {
            return XCTFail("expected shortcut expansion for wc")
        }
        XCTAssertEqual(sc.0, 2)
        XCTAssertEqual(String(sc.1), "World Cup ")
    }
}
