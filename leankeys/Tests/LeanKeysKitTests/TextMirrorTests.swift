import XCTest
@testable import LeanKeysKit

private func type(_ text: String, into mirror: TextMirror) {
    for c in text { mirror.typed(c) }
}

/// Minimal engine for router tests: plays back scripted edits, then lets keys through.
private final class ScriptedEngine: TypingEngine {
    var queue: [EngineEdit?] = []
    var isVietnamese = true
    func process(keyCode: UInt16, caps: Bool, shift: Bool) -> EngineEdit? {
        queue.isEmpty ? nil : queue.removeFirst()
    }
    func resetContext() {}
    func setVietnamese(_ on: Bool) { isVietnamese = on }
    func setModernTone(_ on: Bool) {}
}

final class TextMirrorTests: XCTestCase {
    func testCurrentWordEndsAtEachBreak() {
        let mirror = TextMirror()
        type("Xin chào, bạn", into: mirror)
        XCTAssertEqual(mirror.currentWord, "bạn")
        for c in [" ", ",", ".", ";", ":", "!", "?"] as [Character] {
            mirror.typed(c)
            XCTAssertEqual(mirror.currentWord, "", "break \(c)")
            type("ab", into: mirror)
            XCTAssertEqual(mirror.currentWord, "ab")
        }
    }

    /// Gõ tắt matches ".vn" after a break that is not whitespace, never "vn" (as in Gõ Nhanh).
    func testWordAfterPunctuationFollowsABreak() {
        let mirror = TextMirror()
        type("vn", into: mirror)
        XCTAssertFalse(mirror.currentWordFollowsBreak, "the start of the text")
        type(" vn", into: mirror)
        XCTAssertFalse(mirror.currentWordFollowsBreak)
        for text in ["gov.vn", "a,vn", "an@vidu.vn"] {
            mirror.reset()
            type(text, into: mirror)
            XCTAssertEqual(mirror.currentWord, "vn", text)
            XCTAssertTrue(mirror.currentWordFollowsBreak, text)
        }
    }

    func testAppliesEngineEdits() {
        let mirror = TextMirror()
        type("Vie", into: mirror)
        mirror.apply(deleteCount: 1, insert: ["ệ"])
        XCTAssertEqual(mirror.currentWord, "Việ")
        type("t", into: mirror)
        // An edit that carries a break (Vikey keeps Space in its text) ends the word like a typed key.
        mirror.apply(deleteCount: 0, insert: [" "])
        type("Na", into: mirror)
        XCTAssertEqual(mirror.currentWord, "Na")
        XCTAssertEqual(mirror.typedTail, "Việt Na")
    }

    /// Deleting the break makes the word before it current again.
    func testDeletingBackIntoThePreviousWord() {
        let mirror = TextMirror()
        type("Hả?! Ừ.", into: mirror)
        mirror.apply(deleteCount: 1, insert: [])
        XCTAssertEqual(mirror.currentWord, "Ừ")
        mirror.apply(deleteCount: 2, insert: [])
        XCTAssertEqual(mirror.currentWord, "")
        mirror.apply(deleteCount: 1, insert: [])
        XCTAssertEqual(mirror.currentWord, "")
        mirror.apply(deleteCount: 1, insert: [])
        XCTAssertEqual(mirror.currentWord, "Hả")
    }

    func testDeletingMoreThanMirroredMakesTheWordUnknown() {
        let mirror = TextMirror()
        type("ab", into: mirror)
        mirror.apply(deleteCount: 3, insert: [])
        type("c", into: mirror)
        XCTAssertEqual(mirror.currentWord, "", "what is left of 'c' is unknown")
        XCTAssertTrue(mirror.currentWordFollowsBreak)
        type(" vn", into: mirror)
        XCTAssertEqual(mirror.currentWord, "vn", "known again after the next break")
        XCTAssertFalse(mirror.currentWordFollowsBreak)
    }

    func testNewlineTabAndMovesStartOver() {
        let mirror = TextMirror()
        for end in ["\n", "\r", "\t"] as [Character] {
            type("a.b", into: mirror)
            mirror.typed(end)
            XCTAssertEqual(mirror.typedTail, "", "after \(end.debugDescription)")
            type("vn", into: mirror)
            XCTAssertEqual(mirror.currentWord, "vn")
            XCTAssertFalse(mirror.currentWordFollowsBreak)
        }
        mirror.reset()
        XCTAssertEqual(mirror.typedTail, "")
        type("x", into: mirror)
        mirror.discard()
        XCTAssertEqual(mirror.currentWord, "")
    }

    /// Only a short tail is held, however long the line; the word being typed survives the cut.
    func testHoldsOnlyAShortTail() {
        let mirror = TextMirror()
        type(String(repeating: "ab ", count: 200) + "cuối", into: mirror)
        XCTAssertEqual(mirror.currentWord, "cuối")
        XCTAssertLessThanOrEqual(mirror.typedTail.count, TextMirror.limit * 2)
        XCTAssertTrue(mirror.typedTail.hasSuffix("ab cuối"))
        // A single word longer than what is held is unknown, not cut.
        mirror.reset()
        type(String(repeating: "x", count: TextMirror.limit * 2 + 1), into: mirror)
        XCTAssertEqual(mirror.currentWord, "")
    }

    private func makeRouter(_ suite: String, engine: EngineKind = .gonhanh) -> EngineRouter {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let router = EngineRouter(defaults: defaults, makeVikey: { ScriptedEngine() })
        if engine == .gonhanh { router.setMethod(1) } // Gõ Nhanh types only under VNI
        return router
    }

    private let dia: [(UInt16, Bool)] = [(2, true), (34, false), (0, false)] // "Dia"

    private func typeKeys(_ keys: [(UInt16, Bool)], _ router: EngineRouter) {
        for (code, shift) in keys { router.observeGoNhanh(keyCode: code, shift: shift, caps: shift, result: nil) }
    }

    /// Arrows, Home/End, Page Up/Down, Esc, Tab, a click (`clear`), a bypass (`discardPending`) and keys without a
    /// character all forget the word.
    func testRouterForgetsTheWordWhereTheCursorMoves() {
        let router = makeRouter("TextMirrorTests.cursor")
        for code: UInt16 in [123, 124, 125, 126, 115, 119, 116, 121, 53, 48, 117, 122] {
            typeKeys(dia, router)
            XCTAssertEqual(router.mirror.currentWord, "Dia")
            typeKeys([(code, false)], router)
            XCTAssertEqual(router.mirror.currentWord, "", "key \(code)")
        }
        typeKeys(dia, router)
        router.clear()
        XCTAssertEqual(router.mirror.currentWord, "")
        typeKeys(dia, router)
        router.discardPending()
        XCTAssertEqual(router.mirror.currentWord, "")

        // A Ctrl chord under Vikey forgets it as well.
        let vikey = makeRouter("TextMirrorTests.cursor.vikey", engine: .vikey)
        for code: UInt16 in [0, 11] { _ = vikey.intercept(keyCode: code, caps: false, ctrl: false, shift: false) }
        XCTAssertEqual(vikey.mirror.currentWord, "ab")
        _ = vikey.intercept(keyCode: 8, caps: false, ctrl: true, shift: false) // Ctrl+C
        XCTAssertEqual(vikey.mirror.currentWord, "")
    }

    /// Ruling R5: numbers typed on the keypad are part of the word.
    func testKeypadDigitsTypeCharacters() {
        let router = makeRouter("TextMirrorTests.keypad")
        typeKeys([(45, true), (49, false)], router) // "N "
        typeKeys([(82, false), (83, false), (84, false), (85, false), (86, false), (87, false), (88, false),
                  (89, false), (91, false), (92, false), (65, false), (83, false)], router) // "0123456789.1"
        XCTAssertEqual(router.mirror.typedTail, "N 0123456789.1")
        XCTAssertEqual(router.mirror.currentWord, "1")
    }

    /// Gõ Nhanh (observeGoNhanh) and Vikey (intercept) feed one mirror by one standard.
    func testBothEnginesMirrorTheSame() {
        func run(_ engine: EngineKind) -> String {
            let vikey = ScriptedEngine()
            let suite = "TextMirrorTests.both.\(engine).\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
            let router = EngineRouter(defaults: defaults, makeVikey: { vikey })
            if engine == .gonhanh { router.setMethod(1) }
            // "Vieejt Nam." in Telex: e, e → ê (edit), j → ệ (edit), Space, Shift+n, a, m, "." passes through.
            typealias Step = (code: UInt16, shift: Bool, edit: (Int, [Character], Bool)?)
            let steps: [Step] = [
                (9, true, nil), (34, false, nil), (14, false, nil),
                (14, false, (1, ["ê"], true)), (38, false, (1, ["ệ"], true)), (17, false, nil),
                (49, false, nil), (45, true, nil), (0, false, nil), (46, false, nil),
                (47, false, (0, [], false)), // an edit with nothing to change; the "." itself still goes through
            ]
            for step in steps {
                if engine == .vikey {
                    vikey.queue = [step.edit.map { EngineEdit(deleteCount: $0.0, text: $0.1, languageChanged: false,
                                                               keyPassesThrough: !$0.2) }]
                    _ = router.intercept(keyCode: step.code, caps: step.shift, ctrl: false, shift: step.shift)
                } else {
                    router.observeGoNhanh(keyCode: step.code, shift: step.shift, caps: step.shift, result: step.edit)
                }
            }
            return router.mirror.typedTail
        }
        XCTAssertEqual(run(.vikey), "Việt Nam.")
        XCTAssertEqual(run(.gonhanh), "Việt Nam.")
    }

    func testNativeBackspaceDeletes() {
        let router = makeRouter("TextMirrorTests.bs.\(UUID().uuidString)")
        for code: UInt16 in [0, 11, 8] { router.observeGoNhanh(keyCode: code, shift: false, caps: false, result: nil) }
        router.observeGoNhanh(keyCode: 51, shift: false, caps: false, result: nil)
        XCTAssertEqual(router.mirror.currentWord, "ab")
        // An engine-handled Backspace is swallowed: only its edit counts.
        router.observeGoNhanh(keyCode: 51, shift: false, caps: false, result: (1, [], true))
        XCTAssertEqual(router.mirror.currentWord, "a")
    }
}
