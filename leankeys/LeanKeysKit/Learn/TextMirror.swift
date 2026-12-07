import Foundation

/// The last few characters the user typed, as both engines report them: their edits (`apply`) and the keys that reach
/// the app by themselves (`typed`). Gõ tắt reads the word being typed and what comes before it; Option symbol
/// shortcuts read the tail. Memory only, at most `limit * 2` characters: nothing here is logged or stored, keep it so.
/// Single-threaded, like `EngineRouter`.
///
/// It once held the whole phrase and line for the learners (spec 17), which were removed on 2026-12-06; now each key
/// is one append to a short array.
public final class TextMirror {
    /// How much is kept once the text grows past twice this. A word longer than this is unknown (no gõ tắt is).
    static let limit = 64

    /// What was typed since the cursor last moved (or since a newline), as on screen; only its end once it grew long.
    private var recent: [Character] = []
    /// `recent` starts at a word boundary: right after a cursor move, a newline, a bypass or an app switch. False
    /// once its start was dropped, or an edit deleted more than it holds (the text left of the cursor is unknown).
    private var startKnown = true
    /// Where the word being typed starts in `recent`: just past its last word break, kept up to date on every change
    /// so reading the word never scans.
    private var wordStart = 0

    public init() {
        recent.reserveCapacity(Self.limit * 2 + 4)
    }

    /// What the mirror saw typed since the cursor last moved or the line began, as on screen; at most `limit * 2`
    /// characters, empty right after a move. Option symbol shortcuts match its end.
    public var typedTail: String {
        String(recent)
    }

    /// True when no current word is tracked (equivalent to `currentWord.isEmpty` without allocating a `String`).
    public var isCurrentWordEmpty: Bool {
        (wordStart == 0 && !startKnown) || wordStart >= recent.count
    }
    /// its start is unknown.
    public var currentWord: String {
        wordStart == 0 && !startKnown ? "" : String(recent[wordStart...])
    }

    /// The current word comes straight after a break other than whitespace (`gov.vn`, `a,vn`, `an@vidu.vn`), or what
    /// comes before it is unknown. Shortcuts expand only when this is false, as in Gõ Nhanh, which matches ".vn"
    /// there, not "vn".
    public var currentWordFollowsBreak: Bool {
        wordStart == 0 ? !startKnown : recent[wordStart - 1] != " "
    }

    /// An engine edit: delete `deleteCount` characters before the cursor, then insert `insert`.
    public func apply(deleteCount: Int, insert: [Character]) {
        if deleteCount > 0 {
            if deleteCount <= recent.count {
                recent.removeLast(deleteCount)
                // Deleted back into the previous word, which is current again.
                if wordStart > recent.count { wordStart = (recent.lastIndex(where: Self.isWordBreak) ?? -1) + 1 }
            } else {
                recent.removeAll(keepingCapacity: true)
                wordStart = 0
                startKnown = false
            }
        }
        for c in insert { typed(c) }
    }

    /// A key that reached the app by itself.
    public func typed(_ c: Character) {
        switch c {
        case "\n", "\r":
            // A new line: what is before it no longer touches the cursor.
            discard()
        case "\t":
            // Tab ends the word (shortcuts expand there) and moves focus in most fields: a cursor move.
            reset()
        default:
            recent.append(c)
            if Self.isWordBreak(c) { wordStart = recent.count }
            if recent.count > Self.limit * 2 {
                let dropped = recent.count - Self.limit
                recent.removeFirst(dropped)
                wordStart = max(0, wordStart - dropped)
                startKnown = false
            }
        }
    }

    /// The cursor moved inside the app (click, arrows, Home/End, Page Up/Down, Esc, Tab).
    public func reset() {
        discard()
    }

    /// Bypass, Secure Input and app switch (Cmd/Ctrl chords, Option+Backspace, restore shortcut, unknown keys, the
    /// frontmost app changing): forget what was typed.
    public func discard() {
        recent.removeAll(keepingCapacity: true)
        wordStart = 0
        startKnown = true
    }

    /// A switch, not a `Set<Character>`: hashing a Character costs more than the rest of a key.
    private static func isWordBreak(_ c: Character) -> Bool {
        switch c {
        case " ", ",", ".", ";", ":", "!", "?": return true
        default: return false
        }
    }
}
