import Foundation

/// The word the spelling check looks at near the caret, and the break characters typed after it.
public struct SpellingCaretWord: Equatable {
    public let word: String
    public let trailing: String

    static let breaks: Set<Character> = [" ", ",", ".", ";", ":", "!", "?"]
    static let maxBreaks = 3

    /// Mid-word: `currentWord` of 3 letters or more. Just after a word: `typedTail` ends with 1 to 3 break
    /// characters and a word of 2 letters or more stands before them. Otherwise nil.
    static func find(currentWord: String, typedTail: String) -> SpellingCaretWord? {
        if currentWord.count >= 3 { return SpellingCaretWord(word: currentWord, trailing: "") }
        guard currentWord.isEmpty else { return nil }
        var trailing = ""
        var rest = Substring(typedTail)
        while let last = rest.last, breaks.contains(last) {
            trailing.insert(last, at: trailing.startIndex)
            rest = rest.dropLast()
            if trailing.count > maxBreaks { return nil }
        }
        guard !trailing.isEmpty else { return nil }
        var word = ""
        while let last = rest.last, !last.isWhitespace, !breaks.contains(last) {
            word.insert(last, at: word.startIndex)
            rest = rest.dropLast()
        }
        // A tail of `gov.vn ` or `an@vidu.vn `: the run follows a break that is not whitespace.
        guard rest.isEmpty || rest.last!.isWhitespace else { return nil }
        return word.count >= 2 ? SpellingCaretWord(word: word, trailing: trailing) : nil
    }
}
