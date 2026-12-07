import Foundation

/// One conversion as the "Chuyển mã" window sets it up: decode from a source encoding, optionally change
/// letter case or strip marks, then encode to a target encoding. Unicode can be either end.
public struct VietnameseConversion: Hashable {
    public enum Source: Hashable {
        /// Guess the encoding from the text.
        case auto
        case unicode
        case charset(VietnameseCharset)
    }

    public enum CaseTool: String, CaseIterable, Hashable {
        case keep, stripDiacritics, uppercase, lowercase, sentenceCase, titleCase
        case normalizeToneModern, normalizeToneOld, cleanWhitespace

        public var title: String {
            switch self {
            case .keep: return "Giữ nguyên"
            case .stripDiacritics: return "Bỏ dấu"
            case .uppercase: return "CHỮ HOA"
            case .lowercase: return "chữ thường"
            case .sentenceCase: return "Viết hoa đầu câu"
            case .titleCase: return "Viết Hoa Từng Từ"
            case .normalizeToneModern: return "Dấu kiểu mới (hoà, thuý)"
            case .normalizeToneOld: return "Dấu kiểu cũ (hòa, thúy)"
            case .cleanWhitespace: return "Dọn khoảng trắng"
            }
        }

        var map: VietnameseTextToolkit.CharacterMap? {
            switch self {
            case .keep: return nil
            case .stripDiacritics: return VietnameseTextToolkit.stripDiacriticsMap
            case .uppercase: return { $0.map { String($0).uppercased() } }
            case .lowercase: return { $0.map { String($0).lowercased() } }
            case .sentenceCase: return VietnameseTextToolkit.sentenceCaseMap
            case .titleCase: return VietnameseTextToolkit.titleCaseMap
            case .normalizeToneModern: return VietnameseTextToolkit.normalizeToneMap(modern: true)
            case .normalizeToneOld: return VietnameseTextToolkit.normalizeToneMap(modern: false)
            case .cleanWhitespace: return VietnameseTextToolkit.cleanWhitespaceMap
            }
        }
    }

    public var source: Source
    /// `nil` means Unicode (dựng sẵn).
    public var target: VietnameseCharset?
    public var caseTool: CaseTool

    public init(source: Source = .auto, target: VietnameseCharset? = nil, caseTool: CaseTool = .keep) {
        self.source = source
        self.target = target
        self.caseTool = caseTool
    }

    /// The encoding the text will be decoded from once `.auto` has been resolved (`nil` = already Unicode).
    public func resolvedSource(for text: String) -> VietnameseCharset? {
        switch source {
        case .unicode: return nil
        case let .charset(c): return c
        case .auto: return VietnameseCharsetDetector.detect(text)?.charset
        }
    }

    public struct Result: Equatable {
        public let text: String
        /// The encoding that was decoded (`nil` when the text was taken as Unicode).
        public let decodedFrom: VietnameseCharset?
        /// Paragraphs left as they were because they already were Unicode.
        public let skippedUnicodeParts: Int
    }

    /// Converts plain text. Paragraphs that are already Unicode are left alone when decoding them would
    /// damage them, so a Unicode document with a pasted TCVN3 part converts only that part.
    public func convert(_ text: String) -> Result {
        let from = resolvedSource(for: text)
        var skipped = 0
        let paragraphs = text.components(separatedBy: "\n")
        let decoded = paragraphs.map { para -> String in
            guard let from else { return para.precomposedStringWithCanonicalMapping }
            guard let decoded = Self.decodeIfBetter(para, from) else {
                skipped += 1
                return para.precomposedStringWithCanonicalMapping
            }
            return decoded
        }.joined(separator: "\n")
        var out = decoded
        switch caseTool {
        case .keep: break
        case .stripDiacritics: out = VietnameseTextToolkit.stripDiacritics(decoded)
        case .uppercase: out = decoded.uppercased()
        case .lowercase: out = decoded.lowercased()
        case .sentenceCase: out = VietnameseTextToolkit.sentenceCase(decoded)
        case .titleCase: out = VietnameseTextToolkit.titleCase(decoded)
        case .normalizeToneModern: out = VietnameseTextToolkit.normalizeTone(decoded, modern: true)
        case .normalizeToneOld: out = VietnameseTextToolkit.normalizeTone(decoded, modern: false)
        case .cleanWhitespace: out = VietnameseTextToolkit.cleanWhitespace(decoded)
        }
        if let target { out = target.encode(out) }
        return Result(text: out, decodedFrom: from, skippedUnicodeParts: skipped)
    }

    /// Converts a paragraph stored as several pieces and also reports whether decoding was skipped because the
    /// paragraph already read as valid Unicode.
    func convertPiecesWithStatus(_ pieces: [String], decodingFrom from: VietnameseCharset?) -> (pieces: [String], skippedDecode: Bool) {
        guard !pieces.isEmpty else { return (pieces, false) }
        var parts = pieces.map { Array($0.unicodeScalars) }
        let joinedOriginal = pieces.joined()
        let skipDecode = from.map { Self.decodeIfBetter(joinedOriginal, $0) == nil } ?? true
        if let from, !skipDecode {
            for i in 1..<max(parts.count, 1) where i < parts.count {
                while let first = parts[i].first, let last = parts[i - 1].last,
                      Self.continues(first, after: last, in: from) {
                    parts[i - 1].append(first)
                    parts[i].removeFirst()
                }
            }
        }
        var decoded: [String] = parts.map { scalars in
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars)
            let s = String(view)
            guard let from, !skipDecode else { return s.precomposedStringWithCanonicalMapping }
            return from.decode(s)
        }
        if let map = caseTool.map {
            // Case changes need the whole paragraph (sentence starts), then go back to their pieces.
            let chars = decoded.map { Array($0) }
            let mapped = map(chars.flatMap { $0 })
            var index = 0
            decoded = chars.map { piece in
                defer { index += piece.count }
                return mapped[index..<(index + piece.count)].joined()
            }
        }
        if let target { decoded = decoded.map { target.encode($0) } }
        return (decoded, from != nil && skipDecode)
    }

    func convertPieces(_ pieces: [String], decodingFrom from: VietnameseCharset?) -> [String] {
        convertPiecesWithStatus(pieces, decodingFrom: from).pieces
    }

    /// Decodes one paragraph, or returns nil when it should stay as it is: it already holds Unicode-only
    /// letters, or decoding would make it read worse ("Báo cáo" is valid Unicode and would become "Bỏo cỏo"
    /// as TCVN3). Lossless decoders (HTML codes, NFD, \u, broken UTF-8) always apply.
    static func decodeIfBetter(_ paragraph: String, _ from: VietnameseCharset) -> String? {
        let decoded = from.decode(paragraph)
        guard from.decodingDamagesUnicode else { return decoded }
        if VietnameseCharset.containsUnicodeVietnamese(paragraph) { return nil }
        if decoded.unicodeScalars.elementsEqual(paragraph.unicodeScalars) { return decoded }
        return VietnameseCharsetDetector.score(decoded) > VietnameseCharsetDetector.score(paragraph) ? decoded : nil
    }

    /// Whether `next` continues the letter ending in `last` in the encoding `from`.
    static func continues(_ next: Unicode.Scalar, after last: Unicode.Scalar, in from: VietnameseCharset) -> Bool {
        if (0x0300...0x036F).contains(next.value) { return true }
        switch from {
        case .vniWindows, .vniMac, .bkhcm2, .vietwareX:
            return VietnameseCharset.tableCodec(from).pair[UInt64(last.value) << 32 | UInt64(next.value)] != nil
        case .utf8Literal:
            guard let b = VietnameseCharset.cp1252Reverse[next.value], (0x80...0xBF).contains(b),
                  let prev = VietnameseCharset.cp1252Reverse[last.value] else { return false }
            return prev >= 0x80
        case .viqr:
            let c = Character(next)
            return "'`?~.^(+".contains(c) && "aeiouyAEIOUY^(+".contains(Character(last))
        case .ncrDecimal, .ncrHex, .cString:
            return false
        default:
            return false
        }
    }
}
