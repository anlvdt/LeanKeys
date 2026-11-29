import Foundation

/// Guesses which encoding a piece of copied text is in, by decoding it every plausible way and keeping the
/// result that reads most like Vietnamese: words that are valid Vietnamese syllables, with one tone each, and
/// no leftover stray symbols (·, ß, ø, Ã…).
public enum VietnameseCharsetDetector {
    /// Order matters only to break ties: the most common encodings first.
    static let candidates: [VietnameseCharset] = [
        .unicodeComposite, .ncrDecimal, .cString, .utf8Literal,
        .tcvn3, .vniWindows, .viqr, .viscii, .vps, .vniMac, .bkhcm2, .vietwareF, .vietwareX,
        // BK HCM 1 and ISC are left out: they use ASCII symbols (# ^ ` { | } ~ @) for letters, so they would
        // "find" Vietnamese in ordinary text. They stay available from the menu.
    ]

    public struct Guess: Equatable {
        public let charset: VietnameseCharset
        public let text: String
    }

    /// Long text is judged on a sample (start, middle, end) and decoded in full only once.
    static let sampleLength = 6_000

    /// The best decoding, or nil when no decoding reads better than the text as it is.
    public static func detect(_ text: String) -> Guess? {
        guard text.utf16.count > sampleLength * 2 else { return detectWhole(text) }
        let sample = Self.sample(text)
        guard let guess = detectWhole(sample) else { return nil }
        // The sample can miss the one Unicode-only letter that makes a lossy decoder unsafe; check it all.
        if guess.charset.decodingDamagesUnicode, VietnameseCharset.containsUnicodeVietnamese(text) { return nil }
        return Guess(charset: guess.charset, text: guess.charset.decode(text))
    }

    private static func sample(_ text: String) -> String {
        let chars = Array(text)
        let third = sampleLength / 3
        let middle = chars.count / 2 - third / 2
        return String(chars[0..<third]) + "\n" + String(chars[middle..<(middle + third)]) + "\n"
            + String(chars[(chars.count - third)...])
    }

    private static func detectWhole(_ text: String) -> Guess? {
        let original = score(text)
        let hasUnicodeVietnamese = VietnameseCharset.containsUnicodeVietnamese(text)
        var best: (guess: Guess, score: Int)?
        for charset in candidates {
            if hasUnicodeVietnamese && charset.decodingDamagesUnicode { continue }
            let decoded = charset.decode(text)
            // Compare code points: Swift's == treats NFD and NFC spellings as equal.
            guard !decoded.unicodeScalars.elementsEqual(text.unicodeScalars) else { continue }
            let s = score(decoded)
            if s > (best?.score ?? original) { best = (Guess(charset: charset, text: decoded), s) }
        }
        // The winner must read as Vietnamese on its own (French "Café crème" decodes "better" as TCVN3 but
        // still into nonsense), not just less broken than the input.
        guard let best, best.score > original, best.score > 0 else { return nil }
        return best.guess
    }

    /// Higher is more Vietnamese-looking. Pure ASCII words are neutral, so English text scores 0.
    static func score(_ text: String) -> Int {
        var total = 0
        for scalar in text.unicodeScalars where isJunk(scalar) { total -= 3 }
        var word = ""
        func flush() {
            defer { word = "" }
            guard !word.isEmpty, word.unicodeScalars.contains(where: { !$0.isASCII }) else { return }
            total += VietnameseSyllable.isValid(word) ? 2 : -2
        }
        for ch in text {
            if ch.isLetter { word.append(ch) } else { flush() }
        }
        flush()
        return total
    }

    /// Symbols that legacy or broken text leaves behind and real Vietnamese text does not use.
    private static func isJunk(_ s: Unicode.Scalar) -> Bool {
        let v = s.value
        if (0x80...0x9F).contains(v) { return true } // C1 controls
        if (0x0300...0x036F).contains(v) { return true } // loose combining marks
        if v == 0xFFFD { return true }
        if (0xA0...0xFF).contains(v) { return !latin1Vietnamese.contains(v) && !latin1Common.contains(v) }
        return cp1252Specials.contains(v)
    }

    private static let latin1Vietnamese: Set<UInt32> = Set("àáâãèéêìíòóôõùúýÀÁÂÃÈÉÊÌÍÒÓÔÕÙÚÝ".unicodeScalars.map(\.value))
    /// Latin-1 symbols normal text uses: no-break space, ©, ®, °, ±, «, », ×, ÷, ½…
    private static let latin1Common: Set<UInt32> = [0xA0, 0xA9, 0xAB, 0xB0, 0xB1, 0xBB, 0xD7, 0xF7]
    /// Windows-1252 extras that show up mostly in mojibake. Curly quotes, dashes and "…" are normal text.
    private static let cp1252Specials: Set<UInt32> = [0x0192, 0x201E, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039,
                                                      0x0152, 0x017D, 0x02DC, 0x0161, 0x203A, 0x0153, 0x017E, 0x0178]
}

/// A small Vietnamese syllable checker: onset + vowel group + ending, at most one tone. Used only to score
/// decodings, so it errs on the side of accepting.
enum VietnameseSyllable {
    private static let onsets: [String] = ["ngh", "ng", "gh", "gi", "kh", "nh", "ph", "th", "tr", "ch", "qu",
                                           "b", "c", "d", "đ", "g", "h", "k", "l", "m", "n", "p", "r", "s", "t", "v", "x", ""]
    private static let codas: Set<String> = ["", "c", "ch", "m", "n", "ng", "nh", "p", "t"]
    /// Vowel groups after removing tones (hats, breves and horns kept).
    private static let nuclei: Set<String> = [
        "a", "ă", "â", "e", "ê", "i", "o", "ô", "ơ", "u", "ư", "y",
        "ai", "ao", "au", "ay", "âu", "ây", "eo", "êu", "ia", "iê", "iu", "oa", "oă", "oe", "oi", "oo", "ôi", "ơi",
        "ua", "uâ", "uê", "ui", "uô", "uơ", "uy", "ưa", "ưi", "ươ", "ưu", "yê",
        "iêu", "oai", "oao", "oay", "oeo", "uây", "uôi", "uya", "uyê", "uyu", "ươi", "ươu", "yêu", "ưo", "ươ",
        // Vowel groups that only appear with an ending ("uân", "oăn", "uyêt").
        "uă", "uyê",
    ]

    static func isValid(_ word: String) -> Bool {
        let lower = word.lowercased().precomposedStringWithCanonicalMapping
        var tones = 0
        var plain = ""
        for ch in lower {
            let scalars = String(ch).decomposedStringWithCanonicalMapping.unicodeScalars
            var kept = String.UnicodeScalarView()
            for s in scalars {
                if VietnameseCharset.toneMarks.contains(s.value) { tones += 1 } else { kept.append(s) }
            }
            plain += String(kept).precomposedStringWithCanonicalMapping
        }
        guard tones <= 1, plain.count <= 7 else { return false }
        guard plain.allSatisfy({ allowedLetters.contains($0) }) else { return false }
        for onset in onsets where plain.hasPrefix(onset) {
            var rest = String(plain.dropFirst(onset.count))
            // "gi" and "qu" may lend their vowel to the group ("gì", "quá").
            if rest.isEmpty, onset == "gi" { return true }
            if onset == "gi" || onset == "qu", rest.first.map({ !vowelLetters.contains($0) }) ?? false { continue }
            var vowelsPart = ""
            while let first = rest.first, vowelLetters.contains(first) {
                vowelsPart.append(first)
                rest.removeFirst()
            }
            if nuclei.contains(vowelsPart), codas.contains(rest) { return true }
        }
        return false
    }

    private static let vowelLetters: Set<Character> = Set("aăâeêioôơuưy")
    private static let allowedLetters: Set<Character> = Set("aăâbcdđeêghiklmnoôơpqrstuưvxy")
}
