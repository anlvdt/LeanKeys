import XCTest
import VikeyShim
@testable import LeanKeysKit

final class ShortcutPresetsTests: XCTestCase {
    private var engine: VikeyEngine!
    private var suiteName = ""
    private var defaults: UserDefaults!

    private static let keyCodes: [Character: (code: UInt16, shift: Bool)] = [
        "a": (0, false), "b": (11, false), "c": (8, false), "d": (2, false), "e": (14, false),
        "f": (3, false), "g": (5, false), "h": (4, false), "i": (34, false), "j": (38, false),
        "k": (40, false), "l": (37, false), "m": (46, false), "n": (45, false), "o": (31, false),
        "p": (35, false), "q": (12, false), "r": (15, false), "s": (1, false), "t": (17, false),
        "u": (32, false), "v": (9, false), "w": (13, false), "x": (7, false), "y": (16, false),
        "z": (6, false),
        "!": (18, true), "-": (27, false), "=": (24, false), "+": (24, true),
        "<": (43, true), ">": (47, true), ".": (47, false), " ": (49, false),
    ]

    override func setUp() {
        super.setUp()
        suiteName = "ShortcutPresetsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        engine = VikeyEngine()
        XCTAssertNotNil(engine, "lk_vikey_init failed")
        engine.setSpellCheck(true)
        engine.setVietnamese(true)
        engine.resetContext()
    }

    override func tearDown() {
        engine?.setModernTone(true)
        engine?.setSpellCheck(true)
        lk_vikey_set_options(1, 1, 0)
        lk_vikey_set_double_key_fix(1)
        lk_vikey_set_fix_filter(nil)
        engine?.setVietnamese(true)
        engine?.resetContext()
        defaults?.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testCatalogIntegrity() {
        let packs = ShortcutPresetCatalog.packs
        XCTAssertEqual(packs.map(\.id), ["common", "office", "locations", "symbols"])

        let allEntries = packs.flatMap(\.entries)
        XCTAssertEqual(allEntries.count, 54)

        var seenPackIDs = Set<String>()
        var seenTriggers = Set<String>()
        for pack in packs {
            XCTAssertFalse(pack.id.isEmpty)
            XCTAssertTrue(seenPackIDs.insert(pack.id).inserted, "Duplicate pack id: \(pack.id)")
            XCTAssertFalse(pack.title.isEmpty)
            XCTAssertFalse(pack.subtitle.isEmpty)
            XCTAssertFalse(pack.symbol.isEmpty)
            XCTAssertFalse(pack.entries.isEmpty)

            for entry in pack.entries {
                let trimmedTrigger = entry.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
                XCTAssertEqual(entry.trigger, trimmedTrigger, "Trigger should be trimmed: \(entry.trigger)")
                XCTAssertFalse(entry.trigger.isEmpty)
                XCTAssertFalse(entry.replacement.isEmpty)
                XCTAssertLessThanOrEqual(
                    entry.replacement.count,
                    255,
                    "Replacement exceeds MAX_REPLACEMENT_LEN (255) for trigger \(entry.trigger)"
                )
                XCTAssertTrue(
                    seenTriggers.insert(entry.trigger.lowercased()).inserted,
                    "Duplicate trigger across packs: \(entry.trigger)"
                )
            }
        }
    }

    func testWordTriggersAreTelexSafeInRealVikey() {
        let wordEntries = ShortcutPresetCatalog.packs
            .filter { $0.id != "symbols" }
            .flatMap(\.entries)

        for spellCheck in [true, false] {
            for entry in wordEntries {
                let typed = typeIntoVikey(entry.trigger, spellCheck: spellCheck)
                XCTAssertEqual(
                    typed,
                    entry.trigger,
                    "Trigger '\(entry.trigger)' altered by Vikey Telex with spellCheck=\(spellCheck) -> '\(typed)'"
                )
            }
        }
    }

    func testWordTriggersExpandViaEngineRouterWithRealVikey() {
        let wordEntries = ShortcutPresetCatalog.packs
            .filter { $0.id != "symbols" }
            .flatMap(\.entries)

        for entry in wordEntries {
            let router = EngineRouter(defaults: defaults, makeVikey: { [unowned self] in self.engine })
            router.setEnabled(true, explicit: true)
            router.spellCheck = true
            router.setShortcuts([(entry.trigger, entry.replacement)])

            var text: [Character] = []
            for ch in entry.trigger + " " {
                guard let key = Self.keyCodes[ch] else {
                    XCTFail("Missing keyCode for '\(ch)'")
                    return
                }
                guard case .handled(let result) = router.intercept(
                    keyCode: key.code,
                    caps: false,
                    ctrl: false,
                    shift: key.shift
                ) else {
                    XCTFail("Expected .handled for Vikey router on '\(entry.trigger)'")
                    return
                }
                if let (deleteCount, insert, consumed) = result {
                    text.removeLast(min(deleteCount, text.count))
                    text.append(contentsOf: insert)
                    if !consumed {
                        text.append(ch)
                    }
                } else {
                    text.append(ch)
                }
            }

            XCTAssertEqual(
                String(text),
                entry.replacement + " ",
                "Failed to expand '\(entry.trigger)' via EngineRouter"
            )
        }
    }

    func testSymbolPackIsNonConflictingAndExpandsImmediately() {
        guard let symbolPack = ShortcutPresetCatalog.packs.first(where: { $0.id == "symbols" }) else {
            XCTFail("Missing symbols pack")
            return
        }

        let triggers = symbolPack.entries.map(\.trigger)
        for trigger in triggers {
            XCTAssertGreaterThanOrEqual(trigger.count, 2, "Immediate symbol trigger must be >= 2 chars: \(trigger)")
            XCTAssertTrue(
                trigger.allSatisfy { !($0.isLetter || $0.isNumber || $0.isWhitespace) },
                "Symbol trigger contains alphanumeric or whitespace: \(trigger)"
            )
        }

        for i in triggers.indices {
            for j in triggers.indices where i != j {
                XCTAssertFalse(
                    triggers[i].hasPrefix(triggers[j]),
                    "Symbol trigger '\(triggers[i])' has prefix '\(triggers[j])'"
                )
                XCTAssertFalse(
                    triggers[i].hasSuffix(triggers[j]),
                    "Symbol trigger '\(triggers[i])' has suffix '\(triggers[j])'"
                )
            }
        }

        let router = EngineRouter(defaults: defaults, makeVikey: { [unowned self] in self.engine })
        router.setEnabled(true, explicit: true)
        router.setShortcuts(symbolPack.entries.map { ($0.trigger, $0.replacement) })

        for entry in symbolPack.entries {
            router.clear()
            var text: [Character] = []
            for ch in entry.trigger {
                guard let key = Self.keyCodes[ch] else {
                    XCTFail("Missing keyCode for symbol '\(ch)'")
                    return
                }
                guard case .handled(let result) = router.intercept(
                    keyCode: key.code,
                    caps: false,
                    ctrl: false,
                    shift: key.shift
                ) else {
                    XCTFail("Expected .handled on symbol '\(entry.trigger)'")
                    return
                }
                if let (deleteCount, insert, consumed) = result {
                    text.removeLast(min(deleteCount, text.count))
                    text.append(contentsOf: insert)
                    if !consumed {
                        text.append(ch)
                    }
                } else {
                    text.append(ch)
                }
            }

            XCTAssertEqual(
                String(text),
                entry.replacement,
                "Symbol '\(entry.trigger)' did not expand immediately"
            )
        }
    }

    func testMergePreservesExistingShortcutsRegardlessOfCaseOrEnabledState() {
        struct MockShortcut: Equatable {
            let key: String
            let value: String
            let isEnabled: Bool
        }

        let existing = [
            MockShortcut(key: "VN", value: "Tùy chỉnh VN", isEnabled: false),
            MockShortcut(key: "ko", value: "không bao giờ", isEnabled: true),
        ]

        let selected = [
            ShortcutPresetEntry(trigger: "vn", replacement: "Việt Nam"),
            ShortcutPresetEntry(trigger: "KO", replacement: "không"),
            ShortcutPresetEntry(trigger: "dc", replacement: "được"),
            ShortcutPresetEntry(trigger: "dc", replacement: "được trùng"),
            ShortcutPresetEntry(trigger: "hnay", replacement: "hôm nay"),
        ]

        let merged = ShortcutPresetCatalog.merge(
            selected: selected,
            into: existing,
            keyOf: \.key,
            makeItem: { MockShortcut(key: $0, value: $1, isEnabled: true) }
        )

        XCTAssertEqual(merged.addedCount, 2)
        XCTAssertEqual(merged.skippedCount, 3)
        XCTAssertEqual(merged.items, [
            MockShortcut(key: "VN", value: "Tùy chỉnh VN", isEnabled: false),
            MockShortcut(key: "ko", value: "không bao giờ", isEnabled: true),
            MockShortcut(key: "dc", value: "được", isEnabled: true),
            MockShortcut(key: "hnay", value: "hôm nay", isEnabled: true),
        ])
    }

    func testMergeIntoEmptyAddsAllSelectedEnabled() {
        struct MockShortcut: Equatable {
            let key: String
            let value: String
            let isEnabled: Bool
        }

        let selected = [
            ShortcutPresetEntry(trigger: "vn", replacement: "Việt Nam"),
            ShortcutPresetEntry(trigger: "->", replacement: "→"),
        ]

        let merged = ShortcutPresetCatalog.merge(
            selected: selected,
            into: [MockShortcut](),
            keyOf: \.key,
            makeItem: { MockShortcut(key: $0, value: $1, isEnabled: true) }
        )

        XCTAssertEqual(merged.addedCount, 2)
        XCTAssertEqual(merged.skippedCount, 0)
        XCTAssertEqual(merged.items, [
            MockShortcut(key: "vn", value: "Việt Nam", isEnabled: true),
            MockShortcut(key: "->", value: "→", isEnabled: true),
        ])
    }

    private func typeIntoVikey(_ word: String, spellCheck: Bool) -> String {
        engine.setSpellCheck(spellCheck)
        engine.setVietnamese(true)
        engine.resetContext()

        var buffer: [Character] = []
        for ch in word {
            guard let key = Self.keyCodes[ch] else {
                XCTFail("Missing keyCode for '\(ch)'")
                return ""
            }
            if let edit = engine.process(keyCode: key.code, caps: false, shift: key.shift) {
                buffer.removeLast(min(edit.deleteCount, buffer.count))
                buffer.append(contentsOf: edit.text)
                if edit.keyPassesThrough {
                    buffer.append(ch)
                }
            } else {
                buffer.append(ch)
            }
        }
        return String(buffer)
    }
}
