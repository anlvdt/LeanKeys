import Darwin
import Foundation
import VikeyShim

/// Vikey's engine (vendor/vikey) as a `TypingEngine`. Vikey keeps its state in process-wide globals,
/// so every instance drives the same engine.
public final class VikeyEngine: TypingEngine {
    /// nil when lk_vikey_init() fails.
    public init?() {
        guard lk_vikey_init() == 1 else { return nil }
        _ = Self.capsWordsInstalled
    }

    /// The names a word typed with Caps Lock keeps ("BUIF " -> "BÙI "): Vikey's dictionary scores names as low as
    /// acronyms. Family, middle and given names from the 4D name data, once per process.
    private static let capsWordsInstalled: Void = {
        let words = Array(CapsLockNames.bundled.joined(separator: "\n").utf16)
        words.withUnsafeBufferPointer { lk_vikey_set_caps_words($0.baseAddress, Int32($0.count)) }
    }()

    /// The next Return/Enter may finish the word being typed as Space would (see `lk_vikey_set_fix_at_return`).
    /// Off by default (Vikey D62); `process` clears it, so it allows one key only.
    public var fixWordAtReturn = false

    public func allowFixAtNextReturn() { fixWordAtReturn = true }

    public func process(keyCode: UInt16, caps: Bool, shift: Bool) -> EngineEdit? {
        let isReturn = Self.isReturnKey(keyCode)
        lk_vikey_set_fix_at_return(fixWordAtReturn && isReturn ? 1 : 0)
        fixWordAtReturn = false
        let letter = Self.isLetterKey(keyCode)
        // The macOS key path passes caps = Shift || Caps Lock, and macOS types capitals when either is held
        // (Shift does not invert Caps Lock). So a letter is upper case exactly when `caps` is set; other keys
        // take Shift as it is. (Phase-1 ruling R3 used Shift XOR caps, which turned "DD" + Shift into "đ".)
        let vikeyShift = letter ? caps : shift

        if Self.isNavigationKey(keyCode) {
            resetContext()
            return nil
        }

        var raw = lk_edit()
        // A capital without Shift is Caps Lock: the shim converts the first word of a run of capitals ("BUIF ").
        lk_vikey_set_caps_lock(letter && caps && !shift ? 1 : 0)
        lk_vikey_press(keyCode, vikeyShift ? 1 : 0, Self.monotonicUptime(), &raw)
        // Return finishes the word (Vikey may fix it), then the next word starts fresh.
        if isReturn { resetContext() }

        if raw.deleteCount == 0 && raw.length == 0 && raw.languageChanged == 0 { return nil }
        // Ruling R9: a plain Backspace (delete one, nothing typed) is the key's native effect.
        if keyCode == 51 && raw.deleteCount == 1 && raw.length == 0 && raw.languageChanged == 0 { return nil }
        if raw.deleteCount == 0 && raw.languageChanged == 0 && raw.length == 1,
           let ownUnit = Self.ownASCIIUnit(keyCode: keyCode, shift: vikeyShift), raw.text.0 == ownUnit {
            return nil
        }

        let edit = Self.edit(from: &raw)
        // Ruling R12: a break key (Return/Enter, punctuation) that Vikey appends after fixing the word is typed by
        // the key itself, so Return still submits and the host sees the real key. Space stays in the text: the
        // key handler does not let Space through after an edit.
        if let own = Self.ownCharacter(keyCode: keyCode, shift: vikeyShift), Self.isBreakCharacter(own),
           edit.text.last == own {
            let text = Array(edit.text.dropLast())
            if edit.deleteCount == 0 && text.isEmpty && !edit.languageChanged { return nil }
            return EngineEdit(deleteCount: edit.deleteCount, text: text, languageChanged: edit.languageChanged,
                              keyPassesThrough: true)
        }
        return edit
    }

    public func resetContext() {
        lk_vikey_reset_context()
    }

    public func setVietnamese(_ on: Bool) {
        lk_vikey_set_language(on ? 1 : 0)
    }

    public var isVietnamese: Bool { lk_vikey_language() == 1 }

    /// Spell check: Vikey restores the raw keys of a word that cannot be Vietnamese. Vikey's other automatic fixes
    /// (language switching, the ⌫ repair after a doubled key) are always off. Process-wide, like the engine.
    public func setSpellCheck(_ on: Bool) {
        Self.applyOptions()
        lk_vikey_set_double_key_fix(0)
        lk_vikey_set_restore_wrong_spelling(on ? 1 : 0)
        resetContext()
    }

    /// Spec 12.2: the user's ⌫⌫ undo of Vikey's fix of a word, once per undo; nil when there is none. Call it on the
    /// key-handling thread, right after `process` (the shim's undo slot has no lock).
    /// `kind`: 0 = ⌫⌫ (or ⌃⌫ on a word Vikey had just fixed), 1 = ⌃⌫ on a word Vikey left alone (`keys` are the raw
    /// keys), 2 = the user undid a conversion a learned rule made. `keys` is empty when the shim does not know them.
    public func takeUndo() -> (before: String, after: String, previous: String, keys: String, reverse: Bool, kind: Int32)? {
        var undo = lk_undo()
        guard lk_vikey_take_undo(&undo) == 1 else { return nil }
        return (Self.string(undo.fix.before, undo.fix.beforeLength), Self.string(undo.fix.after, undo.fix.afterLength),
                Self.string(undo.fix.previous, undo.fix.previousLength), Self.string(undo.fix.keys, undo.fix.keysLength),
                undo.reverse != 0, undo.kind)
    }

    /// The ⌃⌫ key (spec 5.1 of the convert-last-word design): the last word between its Telex form and its raw keys.
    /// nil when there is no word to convert, and the key goes through to the app. Key-handling thread.
    public func convertLastWord() -> EngineEdit? {
        var raw = lk_edit()
        guard lk_vikey_convert_last_word(Self.monotonicUptime(), &raw) == 1 else { return nil }
        return Self.edit(from: &raw)
    }

    @inline(__always)
    private static func monotonicUptime() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) * 1e-9
    }

    /// LeanKeys changed the case of the word just typed on screen (auto capitalisation): the shim's copy of it follows
    /// when the letters and length match, otherwise nothing happens. Key-handling thread.
    public func setLastWordCase(_ word: String) {
        let units = Array(word.utf16)
        units.withUnsafeBufferPointer { lk_vikey_set_last_word_case($0.baseAddress, Int32($0.count)) }
    }

    /// A word from one of the shim's fixed UTF-16 buffers (lk_fix: 64 units each).
    static func string<Units>(_ units: Units, _ length: Int32) -> String {
        withUnsafeBytes(of: units) { bytes in
            let all = bytes.bindMemory(to: UInt16.self)
            return String(decoding: all.prefix(max(0, min(Int(length), all.count))), as: UTF16.self)
        }
    }

    public func setModernTone(_ on: Bool) {
        Self.options.modernTone = on
        Self.applyOptions()
    }

    /// lk_vikey_set_options sets all three at once, so the current values live here (process-wide, like the
    /// engine). Automatic language switching is always off.
    private static var options = (modernTone: true, telexStyle: Int32(0))

    private static func applyOptions() {
        lk_vikey_set_options(options.modernTone ? 1 : 0, 0, options.telexStyle)
    }

    // MARK: - Mac virtual key codes (vendor/vikey/Engine/platforms/mac.h)

    @inline(__always)
    private static func isReturnKey(_ keyCode: UInt16) -> Bool {
        keyCode == 36 || keyCode == 76
    }

    /// Arrows, Tab and Esc: the cursor or the field changes, nothing to look back on.
    @inline(__always)
    private static func isNavigationKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 48, 53, 123, 124, 125, 126: return true
        default: return false
        }
    }

    @inline(__always)
    private static func isLetterKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 31, 32, 34, 35, 37, 38, 40, 45, 46:
            return true
        default:
            return false
        }
    }

    /// Characters whose key the macOS key handler lets through after an edit: Return/Enter and the punctuation
    /// it counts as break keys. Not Space, letters or digits.
    @inline(__always)
    private static func isBreakCharacter(_ c: Character) -> Bool {
        c == "\n" || !(c == " " || c.isLetter || c.isNumber)
    }

    /// What the key types when the app gets it untouched: `caps` (Shift or Caps Lock) cases letters, Shift picks
    /// the symbol. nil for keys without a character (arrows, Esc, Backspace, function keys).
    @inline(__always)
    static func typedCharacter(keyCode: UInt16, shift: Bool, caps: Bool) -> Character? {
        if let kp = keypadCharacter(keyCode: keyCode) { return kp }
        return ownCharacter(keyCode: keyCode, shift: isLetterKey(keyCode) ? caps : shift)
    }

    /// Keypad digits and decimal point (Carbon kVK_ANSI_Keypad0…9, kVK_ANSI_KeypadDecimal). Only for `typedCharacter`.
    @inline(__always)
    private static func keypadCharacter(keyCode: UInt16) -> Character? {
        switch keyCode {
        case 82: return "0"
        case 83: return "1"
        case 84: return "2"
        case 85: return "3"
        case 86: return "4"
        case 87: return "5"
        case 88: return "6"
        case 89: return "7"
        case 91: return "8"
        case 92: return "9"
        case 65: return "."
        default: return nil
        }
    }

    /// Single ASCII UTF-16 code unit typed by a key on a US layout, or nil.
    @inline(__always)
    private static func ownASCIIUnit(keyCode: UInt16, shift: Bool) -> UInt16? {
        let ascii: UInt8
        switch keyCode {
        case 0: ascii = shift ? UInt8(ascii: "A") : UInt8(ascii: "a")
        case 11: ascii = shift ? UInt8(ascii: "B") : UInt8(ascii: "b")
        case 8: ascii = shift ? UInt8(ascii: "C") : UInt8(ascii: "c")
        case 2: ascii = shift ? UInt8(ascii: "D") : UInt8(ascii: "d")
        case 14: ascii = shift ? UInt8(ascii: "E") : UInt8(ascii: "e")
        case 3: ascii = shift ? UInt8(ascii: "F") : UInt8(ascii: "f")
        case 5: ascii = shift ? UInt8(ascii: "G") : UInt8(ascii: "g")
        case 4: ascii = shift ? UInt8(ascii: "H") : UInt8(ascii: "h")
        case 34: ascii = shift ? UInt8(ascii: "I") : UInt8(ascii: "i")
        case 38: ascii = shift ? UInt8(ascii: "J") : UInt8(ascii: "j")
        case 40: ascii = shift ? UInt8(ascii: "K") : UInt8(ascii: "k")
        case 37: ascii = shift ? UInt8(ascii: "L") : UInt8(ascii: "l")
        case 46: ascii = shift ? UInt8(ascii: "M") : UInt8(ascii: "m")
        case 45: ascii = shift ? UInt8(ascii: "N") : UInt8(ascii: "n")
        case 31: ascii = shift ? UInt8(ascii: "O") : UInt8(ascii: "o")
        case 35: ascii = shift ? UInt8(ascii: "P") : UInt8(ascii: "p")
        case 12: ascii = shift ? UInt8(ascii: "Q") : UInt8(ascii: "q")
        case 15: ascii = shift ? UInt8(ascii: "R") : UInt8(ascii: "r")
        case 1: ascii = shift ? UInt8(ascii: "S") : UInt8(ascii: "s")
        case 17: ascii = shift ? UInt8(ascii: "T") : UInt8(ascii: "t")
        case 32: ascii = shift ? UInt8(ascii: "U") : UInt8(ascii: "u")
        case 9: ascii = shift ? UInt8(ascii: "V") : UInt8(ascii: "v")
        case 13: ascii = shift ? UInt8(ascii: "W") : UInt8(ascii: "w")
        case 7: ascii = shift ? UInt8(ascii: "X") : UInt8(ascii: "x")
        case 16: ascii = shift ? UInt8(ascii: "Y") : UInt8(ascii: "y")
        case 6: ascii = shift ? UInt8(ascii: "Z") : UInt8(ascii: "z")
        case 18: ascii = shift ? UInt8(ascii: "!") : UInt8(ascii: "1")
        case 19: ascii = shift ? UInt8(ascii: "@") : UInt8(ascii: "2")
        case 20: ascii = shift ? UInt8(ascii: "#") : UInt8(ascii: "3")
        case 21: ascii = shift ? UInt8(ascii: "$") : UInt8(ascii: "4")
        case 23: ascii = shift ? UInt8(ascii: "%") : UInt8(ascii: "5")
        case 22: ascii = shift ? UInt8(ascii: "^") : UInt8(ascii: "6")
        case 26: ascii = shift ? UInt8(ascii: "&") : UInt8(ascii: "7")
        case 28: ascii = shift ? UInt8(ascii: "*") : UInt8(ascii: "8")
        case 25: ascii = shift ? UInt8(ascii: "(") : UInt8(ascii: "9")
        case 29: ascii = shift ? UInt8(ascii: ")") : UInt8(ascii: "0")
        case 33: ascii = shift ? UInt8(ascii: "{") : UInt8(ascii: "[")
        case 30: ascii = shift ? UInt8(ascii: "}") : UInt8(ascii: "]")
        case 47: ascii = shift ? UInt8(ascii: ">") : UInt8(ascii: ".")
        case 43: ascii = shift ? UInt8(ascii: "<") : UInt8(ascii: ",")
        case 50: ascii = shift ? UInt8(ascii: "~") : UInt8(ascii: "`")
        case 27: ascii = shift ? UInt8(ascii: "_") : UInt8(ascii: "-")
        case 24: ascii = shift ? UInt8(ascii: "+") : UInt8(ascii: "=")
        case 42: ascii = shift ? UInt8(ascii: "|") : UInt8(ascii: "\\")
        case 41: ascii = shift ? UInt8(ascii: ":") : UInt8(ascii: ";")
        case 39: ascii = shift ? UInt8(ascii: "\"") : UInt8(ascii: "'")
        case 44: ascii = shift ? UInt8(ascii: "?") : UInt8(ascii: "/")
        case 49: ascii = UInt8(ascii: " ")
        case 36, 76: ascii = UInt8(ascii: "\n")
        default: return nil
        }
        return UInt16(ascii)
    }

    /// What the key types by itself.
    @inline(__always)
    private static func ownCharacter(keyCode: UInt16, shift: Bool) -> Character? {
        ownASCIIUnit(keyCode: keyCode, shift: shift).map { Character(UnicodeScalar($0)!) }
    }

    private static func edit(from raw: inout lk_edit) -> EngineEdit {
        let count = max(0, min(Int(raw.length), 256))
        if count == 0 {
            return EngineEdit(deleteCount: Int(raw.deleteCount), text: [], languageChanged: raw.languageChanged != 0)
        }
        let text: [Character] = withUnsafeBytes(of: &raw.text) { bytes in
            let buf = bytes.bindMemory(to: UInt16.self)
            return Array(String(decoding: UnsafeBufferPointer(start: buf.baseAddress, count: count), as: UTF16.self))
        }
        return EngineEdit(deleteCount: Int(raw.deleteCount),
                          text: text,
                          languageChanged: raw.languageChanged != 0)
    }
}

/// Family, middle and given names from Resources/ProperNouns.json: the words a run typed with Caps Lock keeps as
/// names. The file's other lists served the removed auto-capitalisation and are not read.
enum CapsLockNames {
    private struct File: Decodable {
        let surnames: [String]
        let middleNames: [String]
        let givenNames: [String]
    }

    /// Empty if the resource cannot be read, so typing goes on instead of crashing.
    static let bundled: [String] = {
        guard let url = Bundle.module.url(forResource: "ProperNouns", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data)
        else {
            assertionFailure("ProperNouns.json is missing or unreadable")
            return []
        }
        return file.surnames + file.middleNames + file.givenNames
    }()
}
