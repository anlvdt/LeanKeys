import Foundation

/// Vietnamese text encodings the toolkit converts to and from Unicode (dựng sẵn, NFC).
///
/// Every conversion goes through Unicode: one decoder and one encoder per encoding. The byte tables for the
/// legacy 8-bit encodings come from UniKey's vnconv (see `VietnameseCharsetTables.swift`).
///
/// Legacy text reaches the Mac clipboard already turned into Unicode code points, one per byte: Windows
/// encodings through Windows-1252 (what Word and browsers use for a .VnTime or VNI-Times run), VNI Mac through
/// Mac OS Roman. The tables below work in that code-point space.
public enum VietnameseCharset: String, CaseIterable, Hashable {
    case tcvn3
    case vniWindows
    case viqr
    case unicodeComposite
    case ncrDecimal
    case ncrHex
    case utf8Literal
    case cString
    case viscii
    case vps
    case vniMac
    case bkhcm1
    case bkhcm2
    case vietwareF
    case vietwareX
    case isc

    public var title: String {
        switch self {
        case .tcvn3: return "TCVN3 (ABC)"
        case .vniWindows: return "VNI Windows"
        case .viqr: return "VIQR (Vie^.t Nam)"
        case .unicodeComposite: return "Unicode tổ hợp / CP 1258"
        case .ncrDecimal: return "Mã HTML thập phân (&#7879;)"
        case .ncrHex: return "Mã HTML thập lục (&#x1EC7;)"
        case .utf8Literal: return "UTF-8 lỗi hiển thị (Viá»‡t)"
        case .cString: return "Mã \\u (\\u1EC7)"
        case .viscii: return "VISCII"
        case .vps: return "VPS"
        case .vniMac: return "VNI Mac"
        case .bkhcm1: return "BK HCM 1"
        case .bkhcm2: return "BK HCM 2"
        case .vietwareF: return "Vietware F"
        case .vietwareX: return "Vietware X"
        case .isc: return "ISC"
        }
    }

    /// Short name for messages ("Đã chuyển TCVN3 → Unicode").
    public var shortName: String {
        switch self {
        case .tcvn3: return "TCVN3"
        case .unicodeComposite: return "Unicode tổ hợp"
        case .ncrDecimal, .ncrHex: return "mã HTML"
        case .utf8Literal: return "UTF-8 lỗi"
        case .cString: return "mã \\u"
        case .viqr: return "VIQR"
        default: return title
        }
    }

    /// Decoding menu: one entry for HTML codes (the decoder reads decimal and hex alike).
    public static let decodeCommon: [VietnameseCharset] = [.tcvn3, .vniWindows, .viqr, .unicodeComposite, .ncrDecimal, .utf8Literal, .cString]
    public static let encodeCommon: [VietnameseCharset] = [.tcvn3, .vniWindows, .viqr, .unicodeComposite, .ncrDecimal, .ncrHex, .utf8Literal, .cString]
    public static let rare: [VietnameseCharset] = [.viscii, .vps, .vniMac, .bkhcm1, .bkhcm2, .vietwareF, .vietwareX, .isc]

    /// Menu title when decoding (HTML codes read both forms).
    public var decodeTitle: String { self == .ncrDecimal ? "Mã HTML (&#7879; hoặc &#x1EC7;)" : title }

    /// Encodings whose decoder would damage text that is already Unicode Vietnamese (e.g. TCVN3 reads "á" as "ỏ").
    var decodingDamagesUnicode: Bool {
        switch self {
        case .unicodeComposite, .ncrDecimal, .ncrHex, .utf8Literal, .cString: return false
        default: return true
        }
    }

    // MARK: - Public API

    public func decode(_ text: String) -> String {
        switch self {
        case .unicodeComposite: return text.precomposedStringWithCanonicalMapping
        case .ncrDecimal, .ncrHex: return Self.decodeNCR(text)
        case .cString: return Self.decodeCString(text)
        case .utf8Literal: return Self.decodeUTF8Literal(text)
        case .viqr: return VIQR.decode(text)
        default: return Self.tableCodec(self).decode(text)
        }
    }

    public func encode(_ text: String) -> String {
        let nfc = text.precomposedStringWithCanonicalMapping
        switch self {
        case .unicodeComposite: return Self.encodeComposite(nfc)
        case .ncrDecimal: return Self.encodeEscaped(nfc) { "&#\($0.value);" }
        case .ncrHex: return Self.encodeEscaped(nfc) { "&#x\(String($0.value, radix: 16, uppercase: true));" }
        case .cString: return Self.encodeCString(nfc)
        case .utf8Literal: return Self.encodeUTF8Literal(nfc)
        case .viqr: return VIQR.encode(nfc)
        default: return Self.tableCodec(self).encode(nfc)
        }
    }

    /// True when `text` holds letters that only Unicode has (ạ, ă, đ, ơ, ư, ĩ, ũ…). Legacy-encoded text, as it
    /// arrives on the clipboard, never contains them.
    public static func containsUnicodeVietnamese(_ text: String) -> Bool {
        text.unicodeScalars.contains { unicodeOnlyVietnamese.contains($0.value) }
    }

    private static let unicodeOnlyVietnamese: Set<UInt32> = {
        var set = Set<UInt32>(0x1EA0...0x1EF9)
        set.formUnion([0x0102, 0x0103, 0x0110, 0x0111, 0x0128, 0x0129, 0x0168, 0x0169, 0x01A0, 0x01A1, 0x01AF, 0x01B0])
        return set
    }()

    // MARK: - Byte <-> code point (how legacy bytes look on the clipboard)

    /// Windows-1252 code point for each byte; the five bytes Windows-1252 leaves undefined keep their Latin-1 value.
    static let cp1252: [UInt32] = (0..<256).map { b in
        guard (0x80...0x9F).contains(b) else { return UInt32(b) }
        let s = String(bytes: [UInt8(b)], encoding: .windowsCP1252)
        return s?.unicodeScalars.first?.value ?? UInt32(b)
    }

    static let macRoman: [UInt32] = (0..<256).map { b in
        guard b >= 0x80 else { return UInt32(b) }
        return String(bytes: [UInt8(b)], encoding: .macOSRoman)?.unicodeScalars.first?.value ?? UInt32(b)
    }

    /// Code point -> byte for Windows-1252, also accepting the raw C1 control (U+0080–U+009F) for 0x80–0x9F.
    static let cp1252Reverse: [UInt32: UInt8] = {
        var map: [UInt32: UInt8] = [:]
        for b in 0..<256 {
            map[cp1252[b]] = UInt8(b)
            if (0x80...0x9F).contains(b), map[UInt32(b)] == nil { map[UInt32(b)] = UInt8(b) }
        }
        return map
    }()

    // MARK: - Table codecs (TCVN3, VNI, VISCII…)

    struct TableCodec {
        /// Unicode scalar -> legacy sequence (one or two scalars).
        let encodeMap: [UInt32: [Unicode.Scalar]]
        /// Legacy single scalar -> Unicode scalar.
        let single: [UInt32: UInt32]
        /// Legacy pair (base, mark) -> Unicode scalar.
        let pair: [UInt64: UInt32]

        func encode(_ nfc: String) -> String {
            var out = String.UnicodeScalarView()
            for s in nfc.unicodeScalars {
                if let mapped = encodeMap[s.value] { out.append(contentsOf: mapped) } else { out.append(s) }
            }
            return String(out)
        }

        func decode(_ text: String) -> String {
            let scalars = Array(text.unicodeScalars)
            var out = String.UnicodeScalarView()
            var i = 0
            while i < scalars.count {
                if !pair.isEmpty, i + 1 < scalars.count,
                   let u = pair[UInt64(scalars[i].value) << 32 | UInt64(scalars[i + 1].value)],
                   let scalar = Unicode.Scalar(u) {
                    out.append(scalar)
                    i += 2
                    continue
                }
                if let u = single[scalars[i].value], let scalar = Unicode.Scalar(u) {
                    out.append(scalar)
                } else {
                    out.append(scalars[i])
                }
                i += 1
            }
            return String(out).precomposedStringWithCanonicalMapping
        }
    }

    private static let codecLock = NSLock()
    private static var codecCache: [VietnameseCharset: TableCodec] = [:]

    static func tableCodec(_ charset: VietnameseCharset) -> TableCodec {
        codecLock.lock()
        defer { codecLock.unlock() }
        if let cached = codecCache[charset] { return cached }
        let built = buildCodec(charset)
        codecCache[charset] = built
        return built
    }

    private static func buildCodec(_ charset: VietnameseCharset) -> TableCodec {
        let uni = VietnameseCharsetTables.unicode
        let byteMap = charset == .vniMac ? macRoman : cp1252
        // Each table entry as the code points it shows up as.
        var entries: [[UInt32]] = []
        switch charset {
        case .tcvn3: entries = VietnameseCharsetTables.tcvn3.map { $0 == 0 ? [] : [byteMap[Int($0)]] }
        case .vps: entries = VietnameseCharsetTables.vps.map { $0 == 0 ? [] : [byteMap[Int($0)]] }
        case .viscii: entries = VietnameseCharsetTables.viscii.map { $0 == 0 ? [] : [byteMap[Int($0)]] }
        case .bkhcm1: entries = VietnameseCharsetTables.bkhcm1.map { $0 == 0 ? [] : [byteMap[Int($0)]] }
        case .vietwareF: entries = VietnameseCharsetTables.vietwareF.map { $0 == 0 ? [] : [byteMap[Int($0)]] }
        case .isc: entries = VietnameseCharsetTables.isc.map { $0 == 0 ? [] : [byteMap[Int($0)]] }
        case .vniWindows, .bkhcm2, .vietwareX, .vniMac:
            let words: [UInt16]
            switch charset {
            case .vniWindows: words = VietnameseCharsetTables.vniWindows
            case .bkhcm2: words = VietnameseCharsetTables.bkhcm2
            case .vietwareX: words = VietnameseCharsetTables.vietwareX
            default: words = VietnameseCharsetTables.vniMac
            }
            // Low byte is the base letter, high byte the mark that follows it.
            entries = words.map { w in
                guard w != 0 else { return [] }
                let lo = Int(w & 0xFF), hi = Int(w >> 8)
                return hi == 0 ? [byteMap[lo]] : [byteMap[lo], byteMap[hi]]
            }
        default:
            break
        }

        var encodeMap: [UInt32: [Unicode.Scalar]] = [:]
        var single: [UInt32: UInt32] = [:]
        var pair: [UInt64: UInt32] = [:]
        for (index, codes) in entries.enumerated() where index < uni.count && !codes.isEmpty {
            let u = uni[index]
            let isLower = index % 2 == 1 // the table lists each letter as an (upper, lower) pair
            if codes != [u] { encodeMap[u] = codes.compactMap { Unicode.Scalar($0) } }
            // A code shared by both cases (TCVN3 has no capital toned letters) decodes to the lowercase letter.
            if codes.count == 1 {
                // Identity entries are recorded too, so "ý" (0xFD in TCVN3) is not decoded as the "Ý" sharing it.
                if single[codes[0]] == nil || isLower { single[codes[0]] = u }
                // Also accept the raw C1 control for bytes 0x80–0x9F.
                if let b = cp1252Reverse[codes[0]], (0x80...0x9F).contains(b), charset != .vniMac,
                   single[UInt32(b)] == nil || isLower { single[UInt32(b)] = u }
            } else {
                let key = UInt64(codes[0]) << 32 | UInt64(codes[1])
                if pair[key] == nil || isLower { pair[key] = u }
            }
        }
        return TableCodec(encodeMap: encodeMap, single: single, pair: pair)
    }

    // MARK: - Unicode tổ hợp (base letter with its hat/horn/breve, then a combining tone mark)

    static let toneMarks: Set<UInt32> = [0x0300, 0x0301, 0x0303, 0x0309, 0x0323]

    private static func encodeComposite(_ nfc: String) -> String {
        var out = ""
        for ch in nfc {
            let scalars = String(ch).decomposedStringWithCanonicalMapping.unicodeScalars
            let tones = scalars.filter { toneMarks.contains($0.value) }
            guard !tones.isEmpty else { out.append(ch); continue }
            var base = String.UnicodeScalarView()
            base.append(contentsOf: scalars.filter { !toneMarks.contains($0.value) })
            out += String(base).precomposedStringWithCanonicalMapping
            var marks = String.UnicodeScalarView()
            marks.append(contentsOf: tones)
            out += String(marks)
        }
        return out
    }

    // MARK: - NCR (&#7879; / &#x1EC7;) and C escapes (ệ)

    private static let ncrRegex = try! NSRegularExpression(pattern: "&#(?:([0-9]{1,7})|[xX]([0-9a-fA-F]{1,6}));")
    private static let cStringRegex = try! NSRegularExpression(pattern: "\\\\u([0-9a-fA-F]{4})|\\\\U([0-9a-fA-F]{8})")

    static func decodeNCR(_ text: String) -> String {
        let decoded = replaceMatches(ncrRegex, in: text) { groups in
            if let dec = groups[0], let v = UInt32(dec) { return v }
            if let hex = groups[1], let v = UInt32(hex, radix: 16) { return v }
            return nil
        }
        return decoded.precomposedStringWithCanonicalMapping
    }

    static func decodeCString(_ text: String) -> String {
        // Two passes: join UTF-16 surrogate pairs (😀), then map the rest.
        let ns = text as NSString
        var out = ""
        var last = 0
        var pendingHigh: UInt32?
        for match in cStringRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let between = ns.substring(with: NSRange(location: last, length: match.range.location - last))
            if !between.isEmpty, let high = pendingHigh {
                out += "\\u" + String(high, radix: 16, uppercase: true)
                pendingHigh = nil
            }
            out += between
            let g1 = match.range(at: 1), g2 = match.range(at: 2)
            let hex = ns.substring(with: g1.location != NSNotFound ? g1 : g2)
            var value = UInt32(hex, radix: 16) ?? 0
            if let high = pendingHigh {
                pendingHigh = nil
                if (0xDC00...0xDFFF).contains(value) {
                    value = 0x10000 + ((high - 0xD800) << 10) + (value - 0xDC00)
                } else {
                    out += "\\u" + String(high, radix: 16, uppercase: true)
                }
            }
            if (0xD800...0xDBFF).contains(value) {
                pendingHigh = value
            } else if let scalar = Unicode.Scalar(value) {
                out.unicodeScalars.append(scalar)
            } else {
                out += ns.substring(with: match.range)
            }
            last = match.range.location + match.range.length
        }
        if let high = pendingHigh { out += "\\u" + String(high, radix: 16, uppercase: true) }
        out += ns.substring(from: last)
        return out.precomposedStringWithCanonicalMapping
    }

    private static func replaceMatches(_ regex: NSRegularExpression, in text: String,
                                       value: ([String?]) -> UInt32?) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let groups: [String?] = (1..<match.numberOfRanges).map {
                let r = match.range(at: $0)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
            if let v = value(groups), let scalar = Unicode.Scalar(v), v != 0 {
                out.unicodeScalars.append(scalar)
            } else {
                out += ns.substring(with: match.range)
            }
            last = match.range.location + match.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    private static func encodeEscaped(_ nfc: String, _ format: (Unicode.Scalar) -> String) -> String {
        var out = ""
        for s in nfc.unicodeScalars {
            if s.isASCII { out.unicodeScalars.append(s) } else { out += format(s) }
        }
        return out
    }

    private static func encodeCString(_ nfc: String) -> String {
        var out = ""
        for s in nfc.unicodeScalars {
            if s.isASCII { out.unicodeScalars.append(s); continue }
            for unit in String(s).utf16 {
                let hex = String(unit, radix: 16, uppercase: true)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            }
        }
        return out
    }

    // MARK: - UTF-8 read as Windows-1252 ("Viá»‡t" -> "Việt")

    /// Repairs UTF-8 that was read as Windows-1252 (or Latin-1). Only complete, valid UTF-8 sequences are
    /// rebuilt; everything else is left alone, so text that is partly fine stays fine. Repeats for text that was
    /// mangled twice.
    static func decodeUTF8Literal(_ text: String) -> String {
        var current = text
        for _ in 0..<3 {
            let next = decodeUTF8LiteralOnce(current)
            if next == current { break }
            current = next
        }
        return current.precomposedStringWithCanonicalMapping
    }

    private static func decodeUTF8LiteralOnce(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        let bytes: [UInt8?] = scalars.map { s in
            if s.value < 0x80 { return UInt8(s.value) }
            return cp1252Reverse[s.value]
        }
        var out = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            guard let lead = bytes[i], lead >= 0xC2 else { out.append(scalars[i]); i += 1; continue }
            let length: Int
            switch lead {
            case 0xC2...0xDF: length = 2
            case 0xE0...0xEF: length = 3
            case 0xF0...0xF4: length = 4
            default: length = 0
            }
            if length > 0, i + length <= scalars.count {
                let seq = (0..<length).compactMap { bytes[i + $0] }
                if seq.count == length, seq.dropFirst().allSatisfy({ (0x80...0xBF).contains($0) }),
                   let decoded = String(bytes: seq, encoding: .utf8), decoded.unicodeScalars.count == 1 {
                    out.append(contentsOf: decoded.unicodeScalars)
                    i += length
                    continue
                }
            }
            out.append(scalars[i])
            i += 1
        }
        return String(out)
    }

    private static func encodeUTF8Literal(_ nfc: String) -> String {
        var out = String.UnicodeScalarView()
        for b in nfc.utf8 {
            if let scalar = Unicode.Scalar(b < 0x80 ? UInt32(b) : cp1252[Int(b)]) { out.append(scalar) }
        }
        return String(out)
    }
}

// MARK: - VIQR

/// VIQR ("Vie^.t Nam"): a letter, then ^ ( + for the hat, breve and horn, then ' ` ? ~ . for the tone; dd is đ.
///
/// Decoding follows UniKey's rules: one tone per word (a second "?" or "." is punctuation), "dd" only at the
/// start of a word, "\" escapes the next mark, and words that look like a link or an email stay as they are.
/// On top of that, "?" or "." at the end of a word followed by the end of the text or a capital letter is
/// read as punctuation ("Có ai?" stays a question).
enum VIQR {
    static let tones: [Character: UInt32] = ["'": 0x0301, "`": 0x0300, "?": 0x0309, "~": 0x0303, ".": 0x0323]
    private static let modifiers: [Character: UInt32] = ["^": 0x0302, "(": 0x0306, "+": 0x031B]
    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y", "A", "E", "I", "O", "U", "Y"]
    private static let markChars: Set<Character> = ["'", "`", "?", "~", ".", "^", "(", "+"]

    private static func modifierFits(_ mod: Character, _ base: Character) -> Bool {
        switch (mod, Character(base.lowercased())) {
        case ("^", "a"), ("^", "e"), ("^", "o"), ("(", "a"), ("+", "o"), ("+", "u"): return true
        default: return false
        }
    }

    static func decode(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        var i = 0
        var atWordStart = true
        var gotTone = false
        var verbatimUntilSpace = false

        func wordLooksLikeLink(from start: Int) -> Bool {
            var j = start
            var word = ""
            while j < chars.count, !chars[j].isWhitespace { word.append(chars[j]); j += 1 }
            let lower = word.lowercased()
            return lower.contains("://") || lower.contains("@") || lower.hasPrefix("www.") || lower.contains("/")
        }

        func isPunctuationEnd(_ markIndex: Int) -> Bool {
            // "?" or "." closing the text, or followed by spaces then a capital letter / line break.
            var j = markIndex + 1
            if j >= chars.count { return true }
            guard chars[j].isWhitespace || chars[j] == "\"" || chars[j] == ")" else { return false }
            while j < chars.count, chars[j].isWhitespace, !chars[j].isNewline { j += 1 }
            if j >= chars.count || chars[j].isNewline { return true }
            return chars[j].isUppercase
        }

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                out.append(c)
                atWordStart = true
                gotTone = false
                verbatimUntilSpace = false
                i += 1
                continue
            }
            if atWordStart, !verbatimUntilSpace, wordLooksLikeLink(from: i) { verbatimUntilSpace = true }
            if verbatimUntilSpace {
                out.append(c)
                i += 1
                continue
            }
            if c == "\\", i + 1 < chars.count, markChars.contains(chars[i + 1]) || chars[i + 1] == "d" || chars[i + 1] == "D" || chars[i + 1] == "\\" {
                out.append(chars[i + 1])
                atWordStart = false
                i += 2
                continue
            }
            if atWordStart, c == "d" || c == "D", i + 1 < chars.count, chars[i + 1] == "d" || chars[i + 1] == "D" {
                out.append(c == "D" ? "Đ" : "đ")
                atWordStart = false
                i += 2
                continue
            }
            if vowels.contains(c) {
                var scalars = String(c).unicodeScalars.map { $0.value }
                var j = i + 1
                var tookModifier = false
                if j < chars.count, let mod = modifiers[chars[j]], modifierFits(chars[j], c) {
                    scalars.append(mod)
                    tookModifier = true
                    j += 1
                }
                if j < chars.count, let tone = tones[chars[j]] {
                    // Like UniKey: a "?" or "." straight after a bare vowel is punctuation once the word already
                    // has a mark (hat, horn or tone); right after a hat or horn it is always the tone.
                    let weak = chars[j] == "?" || chars[j] == "."
                    let accept = !(weak && ((!tookModifier && gotTone) || isPunctuationEnd(j)))
                    if accept {
                        scalars.append(tone)
                        gotTone = true
                        j += 1
                    }
                }
                if tookModifier { gotTone = true }
                var view = String.UnicodeScalarView()
                view.append(contentsOf: scalars.compactMap(Unicode.Scalar.init))
                out += String(view).precomposedStringWithCanonicalMapping
                atWordStart = false
                i = j
                continue
            }
            out.append(c)
            atWordStart = !(c.isLetter || c.isNumber)
            if atWordStart { gotTone = false }
            i += 1
        }
        return out
    }

    private static let toneChars: [UInt32: Character] = [0x0301: "'", 0x0300: "`", 0x0309: "?", 0x0303: "~", 0x0323: "."]
    private static let modifierChars: [UInt32: Character] = [0x0302: "^", 0x0306: "(", 0x031B: "+"]

    static func encode(_ nfc: String) -> String {
        let chars = Array(nfc)
        var out = ""
        var atWordStart = true
        for (index, ch) in chars.enumerated() {
            var emittedVowel = false
            var emittedD = false
            switch ch {
            case "\\":
                let next = index + 1 < chars.count ? chars[index + 1] : " "
                out += markChars.contains(next) || next == "\\" || next == "d" || next == "D" ? "\\\\" : "\\"
            case "đ": out += "dd"
            case "Đ": out += "DD"
            default:
                let scalars = Array(String(ch).decomposedStringWithCanonicalMapping.unicodeScalars)
                if let first = scalars.first, scalars.count > 1, vowels.contains(Character(first)) {
                    out.append(Character(first))
                    for s in scalars.dropFirst() { if let m = modifierChars[s.value] { out.append(m) } }
                    for s in scalars.dropFirst() { if let t = toneChars[s.value] { out.append(t) } }
                    emittedVowel = true
                } else {
                    out.append(ch)
                    emittedVowel = vowels.contains(ch)
                    emittedD = atWordStart && (ch == "d" || ch == "D")
                }
            }
            // Escape a literal mark that would otherwise join the letter before it.
            if index + 1 < chars.count {
                let next = chars[index + 1]
                if (emittedVowel && markChars.contains(next)) || (emittedD && (next == "d" || next == "D")) {
                    out.append("\\")
                }
            }
            atWordStart = !(ch.isLetter || ch.isNumber)
        }
        return out
    }
}
