import CoreGraphics
import Foundation

/// One misspelled word in the focused field. `rect` is in Quartz coordinates (origin top-left of the primary screen)
/// and stays `.zero` until the field reader answers `AXBoundsForRange`.
public struct SpellingMark: Equatable {
    public let range: NSRange
    public let word: String
    public var rect: CGRect

    public init(range: NSRange, word: String, rect: CGRect = .zero) {
        self.range = range
        self.word = word
        self.rect = rect
    }
}

/// The pure part of the red-underline scan (spec C): which words are wrong, which rects can be trusted, which part of
/// a long field to read. No Accessibility here, so it is unit-tested.
public enum SpellingScan {
    public static let maxMarks = 50
    public static let windowCap = 5000
    static let minHeight: CGFloat = 6
    static let maxHeight: CGFloat = 60

    /// Words of `text` (split `.byWords`) that `checker` calls wrong, in order, at most `limit`. Ranges are UTF-16 and
    /// shifted by `offset` (where `text` starts in the field). The word that ends at `caret` is still being typed: skipped.
    public static func wrongWords(in text: String, offset: Int, caret: Int?, checker: SpellingChecker,
                                  context: SpellingContext, limit: Int = maxMarks) -> [SpellingMark] {
        var marks: [SpellingMark] = []
        guard limit > 0 else { return marks }
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, range, _, stop in
            guard let word else { return }
            let local = NSRange(range, in: text)
            let shifted = NSRange(location: local.location + offset, length: local.length)
            if let caret, NSMaxRange(shifted) == caret { return }
            guard checker.corrections(for: word, context: context) != nil else { return }
            marks.append(SpellingMark(range: shifted, word: word))
            if marks.count >= limit { stop = true }
        }
        return marks
    }

    /// How many words `.byWords` finds (for the debug log's count).
    public static func wordCount(in text: String) -> Int {
        var n = 0
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { _, _, _, _ in n += 1 }
        return n
    }

    /// Keeps the marks whose rect can be a word's: positive width, 6 to 60 pt high, inside the field (2 pt slack
    /// sideways, one line of slack above and below) and on a screen. Chrome and Electron answer `AXBoundsForRange`
    /// with `(0, 1117, 0, 0)` or with the whole field; more than half bad means the app's answers are not to be
    /// trusted, so none is drawn.
    public static func plausible(_ marks: [SpellingMark], elementFrame: CGRect, screens: [CGRect]) -> [SpellingMark] {
        let good = marks.filter { isPlausible($0.rect, elementFrame: elementFrame, screens: screens) }
        let bad = marks.count - good.count
        guard bad * 2 <= marks.count else { return [] }
        // A word wrapped across two lines answers one tall rect: a wave along its bottom would sit under the wrong
        // line. Such rects (over 1.6 times the median height) are dropped one by one; they do not count as bad
        // answers above, since a wrapped word is a normal thing and says nothing about the app's trustworthiness.
        let heights = good.map(\.rect.height).sorted()
        guard !heights.isEmpty else { return [] }
        let median = heights.count % 2 == 1 ? heights[heights.count / 2]
            : (heights[heights.count / 2 - 1] + heights[heights.count / 2]) / 2
        return good.filter { $0.rect.height <= median * 1.6 }
    }

    static func isPlausible(_ rect: CGRect, elementFrame: CGRect, screens: [CGRect]) -> Bool {
        guard rect.width > 0, rect.height >= minHeight, rect.height <= maxHeight else { return false }
        guard elementFrame.insetBy(dx: -2, dy: -rect.height).contains(rect) else { return false }
        // The field's own frame (some apps answer it for any range) is not a word.
        let sameAsField = abs(rect.minX - elementFrame.minX) < 2 && abs(rect.maxX - elementFrame.maxX) < 2
            && abs(rect.minY - elementFrame.minY) < 2 && abs(rect.maxY - elementFrame.maxY) < 2
        if sameAsField { return false }
        return screens.contains { $0.intersects(rect) }
    }

    /// The part of the field to read: the visible range cut to `cap`, else `cap` characters around the caret
    /// (the start of the field without a caret). Always inside `0..<textLength`.
    public static func window(textLength: Int, visible: NSRange?, caret: Int?, cap: Int = windowCap) -> NSRange {
        let total = max(0, textLength)
        let cap = max(1, cap)
        if let visible, visible.location != NSNotFound, visible.length > 0 {
            let start = min(max(0, visible.location), total)
            return NSRange(location: start, length: min(visible.length, cap, total - start))
        }
        guard total > cap else { return NSRange(location: 0, length: total) }
        guard let caret else { return NSRange(location: 0, length: cap) }
        let start = min(max(0, caret - cap / 2), total - cap)
        return NSRange(location: start, length: cap)
    }
}
