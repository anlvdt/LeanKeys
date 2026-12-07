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
        word.reserveCapacity(16)
        var hasNonASCII = false
        for ch in text {
            if ch.isLetter {
                word.append(ch)
                if !ch.isASCII { hasNonASCII = true }
            } else if !word.isEmpty {
                if hasNonASCII { total += VietnameseSyllable.isValid(word) ? 2 : -2 }
                word.removeAll(keepingCapacity: true)
                hasNonASCII = false
            }
        }
        if !word.isEmpty, hasNonASCII {
            total += VietnameseSyllable.isValid(word) ? 2 : -2
        }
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
    /// Open syllables only (never take a final consonant).
    private static let openOnlyNuclei: Set<String> = [
        "ai", "ao", "au", "ay", "âu", "ây", "eo", "êu", "ia", "iu", "oi", "ôi", "ơi", "ui", "ưa", "ưi", "ưu",
        "oai", "oao", "oay", "oeo", "uây", "uôi", "uya", "uyu", "ươi", "ươu", "iêu", "yêu",
    ]
    /// Closed syllables only (require a non-empty coda).
    private static let closedOnlyNuclei: Set<String> = [
        "ă", "â", "iê", "oă", "oo", "uâ", "uă", "uô", "uyê", "ươ", "yê",
    ]
    /// Vowel groups valid in both open and closed syllables.
    private static let bothNuclei: Set<String> = [
        "a", "e", "ê", "i", "o", "ô", "ơ", "u", "ư", "y", "oa", "oe", "ua", "uê", "uy", "uơ",
    ]

    /// O(1) scalar map: precomposed Vietnamese/Latin letter -> (lowercased base scalar without tone, hasTone).
    private static let letterInfoByScalar: [UInt32: (base: UInt32, hasTone: Bool)] = {
        var map: [UInt32: (UInt32, Bool)] = [:]
        map.reserveCapacity(VietnameseCharsetTables.unicode.count)
        for u in VietnameseCharsetTables.unicode {
            guard let scalar = Unicode.Scalar(u) else { continue }
            var tones = false
            var baseScalars = String.UnicodeScalarView()
            for s in String(scalar).lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
                if VietnameseCharset.toneMarks.contains(s.value) {
                    tones = true
                } else {
                    baseScalars.append(s)
                }
            }
            if let base = String(baseScalars).precomposedStringWithCanonicalMapping.unicodeScalars.first {
                map[u] = (base.value, tones)
            }
        }
        return map
    }()

    static func isValid(_ word: String) -> Bool {
        var tones = 0
        var hasShapeCombiner = false
        var baseScalars = String.UnicodeScalarView()
        for s in word.unicodeScalars {
            let v = s.value
            if let info = letterInfoByScalar[v] {
                if info.hasTone { tones += 1 }
                if tones > 1 { return false }
                if let b = Unicode.Scalar(info.base) { baseScalars.append(b) }
            } else if VietnameseCharset.toneMarks.contains(v) {
                tones += 1
                if tones > 1 { return false }
            } else if v == 0x0302 || v == 0x0306 || v == 0x031B {
                hasShapeCombiner = true
                baseScalars.append(s)
            } else if v >= 0x41 && v <= 0x5A {
                // Fallback for non-Vietnamese ASCII letters if not in table.
                baseScalars.append(Unicode.Scalar(v + 32)!)
            } else {
                return false
            }
        }
        let plain = hasShapeCombiner ? String(baseScalars).precomposedStringWithCanonicalMapping : String(baseScalars)
        guard plain.count <= 7 else { return false }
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
            guard codas.contains(rest) else { continue }
            if rest.isEmpty {
                if openOnlyNuclei.contains(vowelsPart) || bothNuclei.contains(vowelsPart) { return true }
            } else {
                if closedOnlyNuclei.contains(vowelsPart) || bothNuclei.contains(vowelsPart) { return true }
            }
        }
        return false
    }

    private static let vowelLetters: Set<Character> = Set("aăâeêioôơuưy")
    private static let allowedLetters: Set<Character> = Set("aăâbcdđeêghiklmnoôơpqrstuưvxy")
}
