import ApplicationServices
import Foundation

/// The four Accessibility operations the replace needs, behind a protocol so the logic is unit-tested with a fake.
/// All ranges are UTF-16 offsets into the field. Called off the main thread.
protocol AXTextAccess {
    func string(in range: NSRange) -> String?
    func selection() -> NSRange?
    func setSelection(_ range: NSRange) -> Bool
    func setSelectedText(_ text: String) -> Bool
}

/// Replaces a red-underlined word with a correction (spec D, "Bấm một dòng để thay từ").
enum SpellingReplacer {
    enum Outcome: Equatable {
        /// `AXSelectedText` took the correction and it reads back.
        case written
        /// The app refuses `AXSelectedText` but the word was selected: the correction was typed over it.
        case typed
        case failed
        /// The text at the range was no longer the wrong word: nothing was touched.
        case stale
    }

    /// Where the caret goes after `replaced` became `newLength` units long: after the word it shifts by the length
    /// difference, before the word it stays, inside the word it goes to the end of the new word.
    static func caretAfter(caret: Int, replaced: NSRange, newLength: Int) -> Int {
        if caret <= replaced.location { return caret }
        if caret >= NSMaxRange(replaced) { return caret + newLength - replaced.length }
        return replaced.location + newLength
    }

    /// `settle`: seconds to wait after typing the fallback before reading it back (the app handles the typed keys
    /// asynchronously). `typeFallback` types `text` over the current selection, returns whether it did, and may hop
    /// to another thread.
    /// `isStale` is asked before the typed fallback and before the write: the user typed meanwhile, so nothing more
    /// is touched (`.stale`).
    static func replace(_ mark: SpellingMark, with text: String, access: AXTextAccess, settle: TimeInterval = 0.08,
                        isStale: () -> Bool = { false }, typeFallback: (String) -> Bool) -> Outcome {
        // 1. The text at the range must still be the wrong word.
        guard access.string(in: mark.range) == mark.word else { return .stale }
        // 2. The caret (or selection) to give back.
        let original = access.selection()
        guard !isStale() else { return .stale }
        // 3. Select the word.
        guard access.setSelection(mark.range) else {
            restore(original, access)
            return .failed
        }
        let newLength = (text as NSString).length
        let after = NSRange(location: mark.range.location, length: newLength)
        let outcome: Outcome
        // 3-4. Write (unless the user typed meanwhile), then read back.
        if isStale() {
            restore(original, access)
            return .stale
        }
        if access.setSelectedText(text), access.string(in: after) == text {
            outcome = .written
        } else if access.selection() == mark.range, access.string(in: mark.range) == mark.word {
            // 5. The write did not take, but the word is still exactly the selection: type over it.
            // `typeFallback` returns false when nothing was typed (injection off for this app). The result is then
            // verified by reading the text back, once more after a short wait for a slow app.
            if isStale() {
                restore(original, access)
                return .stale
            }
            guard typeFallback(text) else {
                restore(original, access)
                return .failed
            }
            var verified = false
            for _ in 0..<2 {
                if settle > 0 { Thread.sleep(forTimeInterval: settle) }
                if access.string(in: after) == text { verified = true; break }
            }
            guard verified else {
                restore(original, access)
                return .failed
            }
            outcome = .typed
        } else {
            restore(original, access)
            return .failed
        }
        // 6. Caret back where it was, shifted by the length difference.
        if let original {
            _ = access.setSelection(restoredSelection(original, replaced: mark.range, newLength: newLength))
        }
        return outcome
    }

    /// The brief's form: the real Accessibility element of `field`.
    static func replace(_ mark: SpellingMark, with text: String, in field: SpellingField,
                        typeFallback: (String) -> Bool) -> Bool {
        let outcome = replace(mark, with: text, access: AXElementTextAccess(element: field.element), typeFallback: typeFallback)
        return outcome == .written || outcome == .typed
    }

    private static func restore(_ original: NSRange?, _ access: AXTextAccess) {
        if let original { _ = access.setSelection(original) }
    }

    /// A caret moves by `caretAfter`; a selection keeps its length when it lies wholly before or after the word.
    static func restoredSelection(_ original: NSRange, replaced: NSRange, newLength: Int) -> NSRange {
        if original.length == 0 {
            return NSRange(location: caretAfter(caret: original.location, replaced: replaced, newLength: newLength), length: 0)
        }
        if NSMaxRange(original) <= replaced.location { return original }
        if original.location >= NSMaxRange(replaced) {
            return NSRange(location: caretAfter(caret: original.location, replaced: replaced, newLength: newLength),
                           length: original.length)
        }
        return NSRange(location: replaced.location + newLength, length: 0)  // overlaps the word: caret after it
    }
}

/// `AXTextAccess` over a real `AXUIElement`. Stateless; short timeouts, never on the main thread.
struct AXElementTextAccess: AXTextAccess {
    let element: AXUIElement

    init(element: AXUIElement) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, 0.1)
    }

    func string(in range: NSRange) -> String? {
        var cf = CFRange(location: range.location, length: range.length)
        guard let axRange = AXValueCreate(.cfRange, &cf) else { return nil }
        var ref: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         axRange, &ref) == .success else { return nil }
        return ref as? String
    }

    func selection() -> NSRange? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        var r = CFRange()
        guard AXValueGetValue(ref as! AXValue, .cfRange, &r), r.location >= 0, r.length >= 0 else { return nil }
        return NSRange(location: r.location, length: r.length)
    }

    func setSelection(_ range: NSRange) -> Bool {
        var cf = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &cf) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    func setSelectedText(_ text: String) -> Bool {
        AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }
}
