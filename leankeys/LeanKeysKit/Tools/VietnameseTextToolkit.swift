import AppKit
import Foundation

/// UniKey-style text tools ("Công cụ chữ") applied to the clipboard on an explicit menu click.
/// Never monitors the clipboard and never logs its contents.
public enum VietnameseTextToolkit {
    public enum Action: Hashable {
        case stripDiacritics
        case uppercase
        case lowercase
        case sentenceCase
        case titleCase
        case normalizeTone(modern: Bool)
        case cleanWhitespace
        /// Legacy encoding -> Unicode. `nil` guesses the encoding.
        case toUnicode(from: VietnameseCharset?)
        /// Unicode -> legacy encoding.
        case fromUnicode(to: VietnameseCharset)

        public static let caseTools: [Action] = [.stripDiacritics, .uppercase, .lowercase, .sentenceCase, .titleCase]
        public static let normalizeTools: [Action] = [.normalizeTone(modern: true), .normalizeTone(modern: false), .cleanWhitespace]

        public var title: String {
            switch self {
            case .stripDiacritics: return "Bỏ dấu tiếng Việt"
            case .uppercase: return "CHỮ HOA"
            case .lowercase: return "chữ thường"
            case .sentenceCase: return "Viết hoa đầu câu"
            case .titleCase: return "Viết Hoa Từng Từ"
            case .normalizeTone(modern: true): return "Chuẩn hóa dấu kiểu mới (hoà, thuý)"
            case .normalizeTone(modern: false): return "Chuẩn hóa dấu kiểu cũ (hòa, thúy)"
            case .cleanWhitespace: return "Dọn khoảng trắng & nối dòng"
            case .toUnicode(nil): return "Tự nhận bảng mã → Unicode"
            case let .toUnicode(from?): return from.decodeTitle
            case let .fromUnicode(to): return to.title
            }
        }
    }

    /// What a clipboard run did, with the sentence to show the user.
    public enum Outcome: Equatable {
        case done(String)
        case unchanged
        case emptyClipboard
        case alreadyUnicode
        case notRecognized
        case undone
        case nothingToUndo

        public var message: String {
            switch self {
            case let .done(what): return "\(what). Dán (⌘V) để dùng."
            case .unchanged: return "Chữ đã copy không có gì cần đổi."
            case .emptyClipboard: return "Chưa có chữ trong bộ nhớ tạm. Chọn chữ rồi bấm ⌘C trước."
            case .alreadyUnicode: return "Chữ đã copy đã là Unicode, không cần chuyển."
            case .notRecognized: return "Không nhận ra bảng mã của chữ đã copy."
            case .undone: return "Đã trả bộ nhớ tạm về như trước."
            case .nothingToUndo: return "Không còn gì để hoàn tác."
            }
        }

        public var succeeded: Bool {
            switch self {
            case .done, .undone: return true
            default: return false
            }
        }
    }

    // MARK: - Plain-text transforms

    public static func transform(_ text: String, action: Action) -> String {
        switch action {
        case .stripDiacritics: return stripDiacritics(text)
        case .uppercase: return text.precomposedStringWithCanonicalMapping.uppercased()
        case .lowercase: return text.precomposedStringWithCanonicalMapping.lowercased()
        case .sentenceCase: return sentenceCase(text)
        case .titleCase: return titleCase(text)
        case let .normalizeTone(modern): return normalizeTone(text, modern: modern)
        case .cleanWhitespace: return cleanWhitespace(text)
        case let .toUnicode(from?): return from.decode(text)
        case .toUnicode(nil): return VietnameseCharsetDetector.detect(text)?.text ?? text
        case let .fromUnicode(to): return to.encode(text)
        }
    }

    public static func stripDiacritics(_ text: String) -> String {
        var view = String.UnicodeScalarView()
        view.reserveCapacity(text.unicodeScalars.count)
        for s in text.unicodeScalars {
            let v = s.value
            if v < 0x80 {
                view.append(s)
            } else if (0x0300...0x036F).contains(v) {
                continue
            } else if let mapped = stripScalarMap[v], let scalar = Unicode.Scalar(mapped) {
                view.append(scalar)
            } else if let decomposedFirst = String(s).decomposedStringWithCanonicalMapping.unicodeScalars
                .first(where: { !(0x0300...0x036F).contains($0.value) }) {
                let mappedFirst = stripScalarMap[decomposedFirst.value].flatMap(Unicode.Scalar.init) ?? decomposedFirst
                view.append(mappedFirst)
            }
        }
        return String(view)
    }

    public static func sentenceCase(_ text: String) -> String {
        let chars = Array(text.precomposedStringWithCanonicalMapping)
        let verbatim = protectedVerbatimMask(in: chars)
        var out = ""
        out.reserveCapacity(chars.count)
        var capNext = true
        for (i, ch) in chars.enumerated() {
            if verbatim[i] {
                out.append(ch)
                capNext = false
                continue
            }
            if ch.isLetter {
                out.append(contentsOf: capNext ? String(ch).uppercased() : String(ch).lowercased())
                capNext = false
                continue
            }
            out.append(ch)
            if isSentenceBoundary(at: i, in: chars, verbatim: verbatim) || ch.isNewline {
                capNext = true
            } else if !(ch.isWhitespace || openers.contains(ch) || closers.contains(ch)) {
                capNext = false
            }
        }
        return out
    }

    public static func titleCase(_ text: String) -> String {
        let chars = Array(text.precomposedStringWithCanonicalMapping)
        let verbatim = protectedVerbatimMask(in: chars)
        var out = ""
        out.reserveCapacity(chars.count)
        var atWordStart = true
        for (i, ch) in chars.enumerated() {
            if verbatim[i] {
                out.append(ch)
                atWordStart = false
                continue
            }
            if ch.isLetter || ch.isNumber {
                out.append(contentsOf: atWordStart && ch.isLetter ? String(ch).uppercased() : String(ch).lowercased())
                atWordStart = false
            } else {
                out.append(ch)
                let inWordApostrophe = (ch == "'" || ch == "’") && i > 0 && chars[i - 1].isLetter
                    && i + 1 < chars.count && chars[i + 1].isLetter
                atWordStart = !inWordApostrophe
            }
        }
        return out
    }

    public static func normalizeTone(_ text: String, modern: Bool) -> String {
        normalizeToneMap(modern: modern)(Array(text.precomposedStringWithCanonicalMapping)).joined()
    }

    public static func cleanWhitespace(_ text: String) -> String {
        cleanWhitespaceMap(Array(text.precomposedStringWithCanonicalMapping)).joined()
    }

    // Kept for callers of the 1.x API.
    public static func tcvn3ToUnicode(_ text: String) -> String { VietnameseCharset.tcvn3.decode(text) }
    public static func unicodeToTCVN3(_ text: String) -> String { VietnameseCharset.tcvn3.encode(text) }
    public static func vniWindowsToUnicode(_ text: String) -> String { VietnameseCharset.vniWindows.decode(text) }
    public static func unicodeToVNIWindows(_ text: String) -> String { VietnameseCharset.vniWindows.encode(text) }

    /// One output string per input Character, so formatting runs can be kept when the text is styled.
    typealias CharacterMap = ([Character]) -> [String]

    static func caseMapped(_ text: String, _ map: CharacterMap) -> [String] { map(Array(text)) }

    private static let stripScalarMap: [UInt32: UInt32] = {
        var map: [UInt32: UInt32] = [0x0110: 0x44, 0x0111: 0x64] // Đ, đ
        for u in VietnameseCharsetTables.unicode where u > 0x7F && u != 0x0110 && u != 0x0111 {
            guard let scalar = Unicode.Scalar(u) else { continue }
            for base in String(scalar).decomposedStringWithCanonicalMapping.unicodeScalars
            where !(0x0300...0x036F).contains(base.value) {
                map[u] = base.value
                break
            }
        }
        return map
    }()

    static let stripDiacriticsMap: CharacterMap = { chars in
        chars.map { ch in
            if ch == "đ" { return "d" }
            if ch == "Đ" { return "D" }
            if ch.isASCII { return String(ch) }
            if let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1,
               let mapped = stripScalarMap[scalar.value], let ascii = Unicode.Scalar(mapped) {
                return String(Character(ascii))
            }
            var kept = String.UnicodeScalarView()
            for s in String(ch).decomposedStringWithCanonicalMapping.unicodeScalars
            where !(0x0300...0x036F).contains(s.value) {
                if let mapped = stripScalarMap[s.value], let ascii = Unicode.Scalar(mapped) {
                    kept.append(ascii)
                } else {
                    kept.append(s)
                }
            }
            return String(kept)
        }
    }

    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…"]
    /// Marks that may sit between a sentence end and the first letter of the next sentence.
    private static let openers: Set<Character> = ["\"", "“", "‘", "'", "(", "[", "«", "-", "–", "—", "*", "•"]
    /// Marks that close a sentence after its end mark ("Đi." → `."`).
    private static let closers: Set<Character> = [")", "]", "”", "’", "»"]
    private static let abbreviations: Set<String> = [
        "v.v", "e.g", "i.e", "etc", "tp", "ts", "pgs", "ths", "ks", "bs", "gs", "mr", "mrs", "ms", "dr", "prof", "vs",
    ]
    private static let edgeTrimSet: Set<Character> = Set("()[]{}\"'“”‘’«».,;:!?…")

    /// Marks URLs and emails so case tools do not corrupt links or addresses.
    private static func protectedVerbatimMask(in chars: [Character]) -> [Bool] {
        var mask = [Bool](repeating: false, count: chars.count)
        var i = 0
        while i < chars.count {
            if chars[i].isWhitespace { i += 1; continue }
            var j = i
            while j < chars.count, !chars[j].isWhitespace { j += 1 }
            var start = i, end = j
            while start < end, edgeTrimSet.contains(chars[start]) { start += 1 }
            while end > start, edgeTrimSet.contains(chars[end - 1]) { end -= 1 }
            if start < end {
                let token = String(chars[start..<end])
                let lower = token.lowercased()
                let isURL = lower.contains("://") || lower.hasPrefix("www.")
                let isEmail: Bool = {
                    guard let at = token.firstIndex(of: "@") else { return false }
                    let local = token[..<at], domain = token[token.index(after: at)...]
                    return !local.isEmpty && domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
                }()
                if isURL || isEmail {
                    for k in start..<end { mask[k] = true }
                }
            }
            i = j
        }
        return mask
    }

    private static func isSentenceBoundary(at index: Int, in chars: [Character], verbatim: [Bool]) -> Bool {
        let ch = chars[index]
        guard sentenceEnds.contains(ch), !verbatim[index] else { return false }
        if ch == "." {
            // Dot glued to a letter/digit on the right (example.com, file.txt, 3.14, v1.27) is not a sentence end.
            if index + 1 < chars.count, chars[index + 1].isLetter || chars[index + 1].isNumber { return false }
            // Check abbreviation immediately before '.'.
            var start = index
            while start > 0, chars[start - 1].isLetter || chars[start - 1] == "." { start -= 1 }
            if start < index {
                let token = String(chars[start..<index]).lowercased()
                if abbreviations.contains(token) { return false }
            }
        }
        return true
    }

    static let sentenceCaseMap: CharacterMap = { chars in
        let verbatim = protectedVerbatimMask(in: chars)
        var out: [String] = []
        out.reserveCapacity(chars.count)
        var capNext = true
        for (i, ch) in chars.enumerated() {
            if verbatim[i] {
                out.append(String(ch))
                capNext = false
                continue
            }
            if ch.isLetter {
                out.append(capNext ? String(ch).uppercased() : String(ch).lowercased())
                capNext = false
                continue
            }
            out.append(String(ch))
            if isSentenceBoundary(at: i, in: chars, verbatim: verbatim) || ch.isNewline {
                capNext = true
            } else if !(ch.isWhitespace || openers.contains(ch) || closers.contains(ch)) {
                capNext = false // "1, 2 và ba" or "ok, tốt": a digit or comma starts no sentence
            }
        }
        return out
    }

    static let titleCaseMap: CharacterMap = { chars in
        let verbatim = protectedVerbatimMask(in: chars)
        var out: [String] = []
        out.reserveCapacity(chars.count)
        var atWordStart = true
        for (i, ch) in chars.enumerated() {
            if verbatim[i] {
                out.append(String(ch))
                atWordStart = false
                continue
            }
            if ch.isLetter || ch.isNumber {
                out.append(atWordStart && ch.isLetter ? String(ch).uppercased() : String(ch).lowercased())
                atWordStart = false
            } else {
                out.append(String(ch))
                // An apostrophe inside a word ("it's", "o'clock") does not start a new word.
                let inWordApostrophe = (ch == "'" || ch == "’") && i > 0 && chars[i - 1].isLetter
                    && i + 1 < chars.count && chars[i + 1].isLetter
                atWordStart = !inWordApostrophe
            }
        }
        return out
    }

    // MARK: - Tone normalization & whitespace cleanup

    private struct ScalarParts {
        let baseNoTone: Character // lowercased base letter with hat/breve/horn/d-stroke kept
        let asciiBase: Character  // a/e/i/o/u/y/d/...
        let tone: UInt32          // 0 or 0x0300, 0x0301, 0x0303, 0x0309, 0x0323
        let isUpper: Bool
    }

    private struct TonedKey: Hashable {
        let baseNoTone: Character
        let tone: UInt32
        let isUpper: Bool
    }

    private static let toneTable: (byChar: [Character: ScalarParts], toChar: [TonedKey: Character]) = {
        var byChar: [Character: ScalarParts] = [:]
        var toChar: [TonedKey: Character] = [:]
        for u in VietnameseCharsetTables.unicode {
            guard let scalar = Unicode.Scalar(u) else { continue }
            let ch = Character(scalar)
            let isUpper = ch.isUppercase
            var tone: UInt32 = 0
            var kept = String.UnicodeScalarView()
            var firstBase: UInt32 = 0
            for s in String(ch).lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
                if VietnameseCharset.toneMarks.contains(s.value) {
                    tone = s.value
                } else {
                    if firstBase == 0 { firstBase = s.value }
                    kept.append(s)
                }
            }
            guard let noToneChar = String(kept).precomposedStringWithCanonicalMapping.first,
                  let asciiScalar = Unicode.Scalar(firstBase) else { continue }
            let asciiChar = Character(asciiScalar)
            byChar[ch] = ScalarParts(baseNoTone: noToneChar, asciiBase: asciiChar, tone: tone, isUpper: isUpper)
            toChar[TonedKey(baseNoTone: noToneChar, tone: tone, isUpper: isUpper)] = ch
        }
        return (byChar, toChar)
    }()

    private static let toneVowelLetters: Set<Character> = Set("aăâeêioôơuưy")
    private static let toneMarkCapableVowels: Set<Character> = Set("aăâeêioôơuưy")
    private static let openTwoVowelPairs: Set<String> = ["oa", "oe", "uy"]

    static func normalizeToneMap(modern: Bool) -> CharacterMap {
        { chars in
            var out = chars.map { String($0) }
            let table = toneTable
            var i = 0
            while i < chars.count {
                guard chars[i].isLetter else { i += 1; continue }
                var j = i
                while j < chars.count, chars[j].isLetter { j += 1 }
                let len = j - i
                guard len >= 1, len <= 7 else { i = j; continue }
                // Parse letters into parts (only process words made of Vietnamese/ASCII letters).
                var parts: [ScalarParts] = []
                parts.reserveCapacity(len)
                var toneCount = 0
                var activeTone: UInt32 = 0
                var allKnown = true
                for k in i..<j {
                    let nfcChar = String(chars[k]).precomposedStringWithCanonicalMapping.first ?? chars[k]
                    guard let p = table.byChar[nfcChar] else { allKnown = false; break }
                    if p.tone != 0 {
                        toneCount += 1
                        activeTone = p.tone
                    }
                    parts.append(p)
                }
                guard allKnown, toneCount == 1 else { i = j; continue }

                // Locate onset length (handling "qu" + vowel and "gi" + vowel).
                var onsetLen = 0
                if len >= 2, parts[0].baseNoTone == "q", parts[1].baseNoTone == "u",
                   len >= 3, toneVowelLetters.contains(parts[2].baseNoTone) {
                    onsetLen = 2
                } else if len >= 2, parts[0].baseNoTone == "g", parts[1].baseNoTone == "i",
                          len >= 3, toneVowelLetters.contains(parts[2].baseNoTone) {
                    onsetLen = 2
                } else {
                    while onsetLen < len, !toneVowelLetters.contains(parts[onsetLen].baseNoTone) {
                        onsetLen += 1
                    }
                }
                var codaStart = onsetLen
                while codaStart < len, toneVowelLetters.contains(parts[codaStart].baseNoTone) {
                    codaStart += 1
                }
                let vowelCount = codaStart - onsetLen
                guard vowelCount >= 1 else { i = j; continue }
                let hasCoda = codaStart < len

                let targetVowelOffset: Int
                if vowelCount == 1 {
                    targetVowelOffset = 0
                } else if vowelCount == 2 {
                    let v0 = parts[onsetLen].baseNoTone
                    let v1 = parts[onsetLen + 1].baseNoTone
                    let pair = String([v0, v1])
                    if openTwoVowelPairs.contains(pair) {
                        targetVowelOffset = hasCoda ? 1 : (modern ? 1 : 0)
                    } else if hasCoda || v1 == "ê" || v1 == "ơ" {
                        targetVowelOffset = 1
                    } else {
                        targetVowelOffset = 0
                    }
                } else if vowelCount == 3 {
                    let v0 = parts[onsetLen].baseNoTone
                    let v1 = parts[onsetLen + 1].baseNoTone
                    let v2 = parts[onsetLen + 2].baseNoTone
                    targetVowelOffset = (v0 == "u" && v1 == "y" && v2 == "ê") ? 2 : 1
                } else {
                    i = j
                    continue
                }

                let targetGlobal = i + onsetLen + targetVowelOffset
                for k in 0..<len {
                    let globalIdx = i + k
                    let p = parts[k]
                    let desiredTone: UInt32 = (globalIdx == targetGlobal) ? activeTone : 0
                    if p.tone != desiredTone,
                       let replacement = table.toChar[TonedKey(baseNoTone: p.baseNoTone, tone: desiredTone, isUpper: p.isUpper)] {
                        out[globalIdx] = String(replacement)
                    }
                }
                i = j
            }
            return out
        }
    }

    private static let attachLeftPunctuation: Set<Character> = [",", ".", ";", ":", "!", "?", ")", "]"]

    static let cleanWhitespaceMap: CharacterMap = { chars in
        guard !chars.isEmpty else { return [] }
        var out = chars.map { String($0) }

        // Split into lines so we can trim, keep blank-line paragraph breaks, and unwrap soft line breaks.
        var lines: [(start: Int, end: Int, newlineRange: Range<Int>?)] = []
        var idx = 0
        while idx < chars.count {
            let start = idx
            while idx < chars.count, chars[idx] != "\n", chars[idx] != "\r" { idx += 1 }
            let end = idx
            var nlRange: Range<Int>?
            if idx < chars.count {
                let nlStart = idx
                if chars[idx] == "\r", idx + 1 < chars.count, chars[idx + 1] == "\n" {
                    idx += 2
                } else {
                    idx += 1
                }
                nlRange = nlStart..<idx
            }
            lines.append((start, end, nlRange))
        }

        func trimmedBounds(_ start: Int, _ end: Int) -> (Int, Int) {
            var s = start, e = end
            while s < e, chars[s].isWhitespace { s += 1 }
            while e > s, chars[e - 1].isWhitespace { e -= 1 }
            return (s, e)
        }

        func startsWithListMarker(_ start: Int, _ end: Int) -> Bool {
            guard start < end else { return false }
            let c = chars[start]
            if (c == "-" || c == "*" || c == "•" || c == "–" || c == "—"),
               start + 1 < end, chars[start + 1] == " " { return true }
            var k = start
            while k < end, chars[k].isNumber { k += 1 }
            if k > start, k + 1 < end, (chars[k] == "." || chars[k] == ")"), chars[k + 1] == " " { return true }
            return false
        }

        var lineIdx = 0
        while lineIdx < lines.count {
            let line = lines[lineIdx]
            let (ts, te) = trimmedBounds(line.start, line.end)
            // Trim leading/trailing spaces on this line.
            for k in line.start..<ts { out[k] = "" }
            for k in te..<line.end { out[k] = "" }

            let isBlank = ts == te
            if isBlank {
                // Collapse consecutive blank lines to at most one blank line separator.
                if let nl = line.newlineRange {
                    let prevBlank = lineIdx > 0 && {
                        let b = trimmedBounds(lines[lineIdx - 1].start, lines[lineIdx - 1].end)
                        return b.0 == b.1
                    }()
                    let isTrailing = lineIdx == lines.count - 1
                    for k in nl { out[k] = (prevBlank || isTrailing) ? "" : (k == nl.lowerBound ? "\n" : "") }
                }
                lineIdx += 1
                continue
            }

            // Inside content: collapse internal horizontal spaces and drop spaces before closing punctuation.
            let verbatim = protectedVerbatimMask(in: chars)
            var prevWasSpace = false
            for k in ts..<te {
                if verbatim[k] { prevWasSpace = false; continue }
                let ch = chars[k]
                if ch == " " || ch == "\t" {
                    if prevWasSpace {
                        out[k] = ""
                    } else {
                        out[k] = " "
                        prevWasSpace = true
                    }
                } else {
                    if attachLeftPunctuation.contains(ch), prevWasSpace, k > ts {
                        // Look back to clear the immediate preceding single emitted space unless following another space-dropped spot.
                        var prevIdx = k - 1
                        while prevIdx >= ts && out[prevIdx].isEmpty { prevIdx -= 1 }
                        if prevIdx >= ts && out[prevIdx] == " " { out[prevIdx] = "" }
                    }
                    prevWasSpace = false
                }
            }

            // Handle line ending: join soft-wrapped line with next non-blank, non-list line using a single space.
            if let nl = line.newlineRange {
                if lineIdx + 1 < lines.count {
                    let nextLine = lines[lineIdx + 1]
                    let (ns, ne) = trimmedBounds(nextLine.start, nextLine.end)
                    let nextIsBlank = ns == ne
                    let keepNewline = nextIsBlank || startsWithListMarker(ns, ne)
                    for k in nl {
                        if k == nl.lowerBound { out[k] = keepNewline ? "\n" : " " }
                        else { out[k] = "" }
                    }
                } else {
                    for k in nl { out[k] = "" }
                }
            }
            lineIdx += 1
        }
        return out
    }

    // MARK: - Clipboard

    /// Runs `action` on the clipboard. Rich text (RTF) keeps its formatting; plain text stays plain.
    @discardableResult
    public static func applyToClipboard(_ action: Action, pasteboard: NSPasteboard = .general) -> Outcome {
        ClipboardTextTool.shared.apply(action, pasteboard: pasteboard)
    }

    /// Puts back what the clipboard held before the last tool run, if nothing else was copied since.
    @discardableResult
    public static func undoLastClipboardChange(pasteboard: NSPasteboard = .general) -> Outcome {
        ClipboardTextTool.shared.undo(pasteboard: pasteboard)
    }

    public static func canUndo(pasteboard: NSPasteboard = .general) -> Bool {
        ClipboardTextTool.shared.canUndo(pasteboard: pasteboard)
    }
}

/// Clipboard side of the toolkit: reads on demand, writes the result, remembers the previous contents once
/// for undo.
final class ClipboardTextTool {
    static let shared = ClipboardTextTool()

    private struct Snapshot {
        let pasteboardName: NSPasteboard.Name
        let items: [[NSPasteboard.PasteboardType: Data]]
        let changeCount: Int
    }

    private var lastSnapshot: Snapshot?
    private let lock = NSLock()

    func canUndo(pasteboard: NSPasteboard) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let snap = lastSnapshot else { return false }
        return snap.pasteboardName == pasteboard.name && snap.changeCount == pasteboard.changeCount
    }

    func undo(pasteboard: NSPasteboard) -> VietnameseTextToolkit.Outcome {
        lock.lock(); defer { lock.unlock() }
        guard let snap = lastSnapshot, snap.pasteboardName == pasteboard.name,
              snap.changeCount == pasteboard.changeCount
        else {
            lastSnapshot = nil
            return .nothingToUndo
        }
        pasteboard.clearContents()
        let items: [NSPasteboardItem] = snap.items.map { types in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        }
        pasteboard.writeObjects(items)
        lastSnapshot = nil
        return .undone
    }

    /// Applies `action` to plain string `plain` (and styled `rich` if matching) and returns the pure result
    /// before writing to `pasteboard`. Separating compute from `NSPasteboard` I/O lets callers run large inputs off
    /// the main thread without touching `NSPasteboard` off-main.
    struct PreparedResult {
        let outcome: VietnameseTextToolkit.Outcome
        let newPlain: String?
        let newRTF: Data?
    }

    func apply(_ action: VietnameseTextToolkit.Action, pasteboard: NSPasteboard) -> VietnameseTextToolkit.Outcome {
        guard let plain = pasteboard.string(forType: .string), !plain.isEmpty else { return .emptyClipboard }
        let rich = pasteboard.data(forType: .rtf).flatMap {
            NSAttributedString(rtf: $0, documentAttributes: nil)
        }
        let prepared = prepare(action, plain: plain, rich: rich)
        return commit(prepared, pasteboard: pasteboard, expectedChangeCount: nil)
    }

    func prepare(_ action: VietnameseTextToolkit.Action, plain: String, rich: NSAttributedString?) -> PreparedResult {
        var decodeCharset: VietnameseCharset?
        var detectedLabel: String?
        var predecodedPlain: String?
        switch action {
        case let .toUnicode(from?):
            decodeCharset = from
        case .toUnicode(nil):
            guard let guess = VietnameseCharsetDetector.detect(plain) else {
                let isUnicode = VietnameseCharset.containsUnicodeVietnamese(plain)
                    || VietnameseCharsetDetector.score(plain) > 0
                return PreparedResult(outcome: isUnicode ? .alreadyUnicode : .notRecognized, newPlain: nil, newRTF: nil)
            }
            decodeCharset = guess.charset
            detectedLabel = guess.charset.shortName
            predecodedPlain = guess.text
        default:
            break
        }

        let conversion = conversion(for: action, resolvedSource: decodeCharset)
        let newPlain: String
        var newRTF: Data?
        if let rich, rich.length > 0, Self.sameText(rich.string, plain) {
            let converted: NSAttributedString
            switch action {
            case .toUnicode, .fromUnicode:
                converted = DocumentConverter.convertAttributed(rich, conversion, decodingFrom: decodeCharset)
            default:
                converted = Self.transform(rich, action: action)
            }
            newPlain = converted.string
            newRTF = converted.rtf(from: NSRange(location: 0, length: converted.length), documentAttributes: [:])
        } else {
            switch action {
            case let .toUnicode(from?):
                if !VietnameseCharset.containsUnicodeVietnamese(plain), VietnameseCharsetDetector.score(plain) > 0,
                   from.decodingDamagesUnicode {
                    return PreparedResult(outcome: .alreadyUnicode, newPlain: nil, newRTF: nil)
                }
                let result = conversion.convert(plain)
                if result.text.unicodeScalars.elementsEqual(plain.unicodeScalars),
                   from.decodingDamagesUnicode,
                   VietnameseCharset.containsUnicodeVietnamese(plain) || VietnameseCharsetDetector.score(plain) > 0 {
                    return PreparedResult(outcome: .alreadyUnicode, newPlain: nil, newRTF: nil)
                }
                newPlain = result.text
            case .toUnicode(nil):
                if let predecodedPlain, !VietnameseCharset.containsUnicodeVietnamese(plain) {
                    newPlain = predecodedPlain
                } else if let from = decodeCharset {
                    newPlain = VietnameseConversion(source: .charset(from)).convert(plain).text
                } else {
                    newPlain = plain
                }
            default:
                newPlain = VietnameseTextToolkit.transform(plain, action: action)
            }
        }
        // Compare code points: Swift's == treats NFD and NFC spellings as equal, and NFD -> NFC is a real change.
        guard !newPlain.unicodeScalars.elementsEqual(plain.unicodeScalars) else {
            if case let .toUnicode(from?) = action, from.decodingDamagesUnicode,
               VietnameseCharset.containsUnicodeVietnamese(plain) || VietnameseCharsetDetector.score(plain) > 0 {
                return PreparedResult(outcome: .alreadyUnicode, newPlain: nil, newRTF: nil)
            }
            return PreparedResult(outcome: .unchanged, newPlain: nil, newRTF: nil)
        }
        return PreparedResult(outcome: .done(Self.describe(action, detected: detectedLabel)), newPlain: newPlain, newRTF: newRTF)
    }

    @discardableResult
    func commit(_ prepared: PreparedResult, pasteboard: NSPasteboard, expectedChangeCount: Int?) -> VietnameseTextToolkit.Outcome {
        guard let newPlain = prepared.newPlain else { return prepared.outcome }
        if let expectedChangeCount, pasteboard.changeCount != expectedChangeCount {
            return .unchanged
        }
        let snapshot = Self.snapshot(pasteboard)
        pasteboard.clearContents()
        if let newRTF = prepared.newRTF { pasteboard.setData(newRTF, forType: .rtf) }
        pasteboard.setString(newPlain, forType: .string)

        lock.lock()
        lastSnapshot = Snapshot(pasteboardName: pasteboard.name, items: snapshot, changeCount: pasteboard.changeCount)
        lock.unlock()
        return prepared.outcome
    }

    private func conversion(for action: VietnameseTextToolkit.Action,
                            resolvedSource: VietnameseCharset?) -> VietnameseConversion {
        switch action {
        case .stripDiacritics: return VietnameseConversion(source: .unicode, caseTool: .stripDiacritics)
        case .uppercase: return VietnameseConversion(source: .unicode, caseTool: .uppercase)
        case .lowercase: return VietnameseConversion(source: .unicode, caseTool: .lowercase)
        case .sentenceCase: return VietnameseConversion(source: .unicode, caseTool: .sentenceCase)
        case .titleCase: return VietnameseConversion(source: .unicode, caseTool: .titleCase)
        case let .normalizeTone(modern):
            return VietnameseConversion(source: .unicode, caseTool: modern ? .normalizeToneModern : .normalizeToneOld)
        case .cleanWhitespace: return VietnameseConversion(source: .unicode, caseTool: .cleanWhitespace)
        case .toUnicode:
            return VietnameseConversion(source: resolvedSource.map { .charset($0) } ?? .unicode)
        case let .fromUnicode(to):
            return VietnameseConversion(source: .unicode, target: to)
        }
    }

    private static func describe(_ action: VietnameseTextToolkit.Action, detected: String?) -> String {
        switch action {
        case .toUnicode(nil): return "Nhận ra \(detected ?? "bảng mã cũ"), đã chuyển sang Unicode"
        case let .toUnicode(from?): return "Đã chuyển \(from.shortName) → Unicode"
        case let .fromUnicode(to): return "Đã chuyển Unicode → \(to.shortName)"
        default: return "Đã đổi thành “\(action.title)”"
        }
    }

    /// Text flavours kept for undo. Only these are read: asking for every type would make Word or Excel render
    /// each lazily promised format (PDF, images…) on the spot.
    private static let undoTypes: [NSPasteboard.PasteboardType] = [.string, .rtf, .html]

    private static func snapshot(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (pasteboard.pasteboardItems ?? []).map { item in
            var types: [NSPasteboard.PasteboardType: Data] = [:]
            for type in undoTypes where item.types.contains(type) {
                if let data = item.data(forType: type) { types[type] = data }
            }
            return types
        }.filter { !$0.isEmpty }
    }

    /// Whether the RTF on the clipboard is the same text as the plain string, ignoring line-ending style,
    /// a trailing line break and NFC/NFD spelling (apps differ on all three).
    static func sameText(_ a: String, _ b: String) -> Bool {
        func norm(_ s: String) -> String {
            var t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                .replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
            while t.hasSuffix("\n") { t.removeLast() }
            return t.precomposedStringWithCanonicalMapping
        }
        return norm(a) == norm(b)
    }

    // MARK: Rich text

    /// Transforms styled text run by run so bold, italics, colours and sizes survive. Fonts made for a legacy
    /// encoding (.VnTime, VNI-Times) are swapped for a Unicode font when converting to Unicode, and an
    /// all-capitals TCVN3 font (.VnTimeH) gives capital letters.
    static func transform(_ text: NSAttributedString, action: VietnameseTextToolkit.Action) -> NSAttributedString {
        let string = text.string
        let out = NSMutableAttributedString()
        switch action {
        case .stripDiacritics, .uppercase, .lowercase, .sentenceCase, .titleCase, .normalizeTone, .cleanWhitespace:
            let map: VietnameseTextToolkit.CharacterMap
            switch action {
            case .stripDiacritics: map = VietnameseTextToolkit.stripDiacriticsMap
            case .uppercase: map = { $0.map { String($0).uppercased() } }
            case .lowercase: map = { $0.map { String($0).lowercased() } }
            case .sentenceCase: map = VietnameseTextToolkit.sentenceCaseMap
            case .titleCase: map = VietnameseTextToolkit.titleCaseMap
            case let .normalizeTone(modern): map = VietnameseTextToolkit.normalizeToneMap(modern: modern)
            default: map = VietnameseTextToolkit.cleanWhitespaceMap
            }
            let chars = Array(string.precomposedStringWithCanonicalMapping)
            let rawChars = Array(string)
            let mapped = chars.count == rawChars.count ? map(chars) : map(rawChars)
            var offset = 0
            var runEnd = 0
            var currentAttrs: [NSAttributedString.Key: Any] = [:]
            var batch = ""
            batch.reserveCapacity(string.utf8.count)
            for (i, ch) in rawChars.enumerated() {
                if offset >= runEnd {
                    if !batch.isEmpty {
                        out.append(NSAttributedString(string: batch, attributes: currentAttrs))
                        batch.removeAll(keepingCapacity: true)
                    }
                    var effectiveRange = NSRange(location: 0, length: 0)
                    currentAttrs = text.attributes(at: offset, effectiveRange: &effectiveRange)
                    runEnd = effectiveRange.location + effectiveRange.length
                }
                batch.append(mapped[i])
                offset += ch.utf16.count
            }
            if !batch.isEmpty {
                out.append(NSAttributedString(string: batch, attributes: currentAttrs))
            }
        case .toUnicode, .fromUnicode:
            text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attrs, range, _ in
                let piece = (string as NSString).substring(with: range)
                var newAttrs = attrs
                var converted = VietnameseTextToolkit.transform(piece, action: action)
                if case .toUnicode = action, let font = attrs[.font] as? NSFont,
                   isLegacyVietnameseFontName(font.fontName) {
                    if isTCVN3AllCapsFontName(font.fontName) { converted = converted.uppercased() }
                    newAttrs[.font] = unicodeFont(replacing: font)
                }
                out.append(NSAttributedString(string: converted, attributes: newAttrs))
            }
        }
        return out
    }

    static func isLegacyVietnameseFontName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix(".vn") || lower.hasPrefix("vni-")
    }

    /// True for TCVN3 all-caps fonts (e.g. `.VnTimeH`, `.VnArialH`, `.VnTimeH-Bold`, `.VnCourierH Bold`).
    static func isTCVN3AllCapsFontName(_ name: String) -> Bool {
        guard name.lowercased().hasPrefix(".vn") else { return false }
        let base = name.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == " " }).first ?? Substring(name)
        return base.last == "H" || base.last == "h"
    }

    static func unicodeFont(replacing font: NSFont) -> NSFont {
        let name = font.fontName
        let lower = name.lowercased()
        let family: String
        if lower.contains("time") { family = "Times New Roman" }
        else if lower.contains("arial") || lower.contains("helve") { family = "Arial" }
        else if lower.contains("cour") { family = "Courier New" }
        else { family = NSFont.systemFont(ofSize: font.pointSize).familyName ?? "Times New Roman" }

        var traits = NSFontTraitMask()
        let sym = font.fontDescriptor.symbolicTraits
        let isBold = sym.contains(.bold) || lower.contains("bold")
        let isItalic = sym.contains(.italic) || lower.contains("italic") || lower.contains("oblique")
        if isBold { traits.insert(.boldFontMask) }
        if isItalic { traits.insert(.italicFontMask) }

        if family == NSFont.systemFont(ofSize: font.pointSize).familyName {
            let base = NSFont.systemFont(ofSize: font.pointSize)
            return traits.isEmpty ? base : NSFontManager.shared.convert(base, toHaveTrait: traits)
        }
        let weight = isBold ? 9 : 5
        if let styled = NSFontManager.shared.font(withFamily: family, traits: traits, weight: weight, size: font.pointSize) {
            return styled
        }
        return NSFont(name: family, size: font.pointSize) ?? NSFont.systemFont(ofSize: font.pointSize)
    }

    static func unicodeFont(replacing legacyName: String, size: CGFloat) -> NSFont {
        let lower = legacyName.lowercased()
        let family: String
        if lower.contains("time") { family = "Times New Roman" }
        else if lower.contains("arial") || lower.contains("helve") { family = "Arial" }
        else if lower.contains("cour") { family = "Courier New" }
        else {
            let base = NSFont.systemFont(ofSize: size)
            var traits = NSFontTraitMask()
            if lower.contains("bold") { traits.insert(.boldFontMask) }
            if lower.contains("italic") || lower.contains("oblique") { traits.insert(.italicFontMask) }
            return traits.isEmpty ? base : NSFontManager.shared.convert(base, toHaveTrait: traits)
        }
        var traits = NSFontTraitMask()
        if lower.contains("bold") { traits.insert(.boldFontMask) }
        if lower.contains("italic") || lower.contains("oblique") { traits.insert(.italicFontMask) }
        if !traits.isEmpty,
           let styled = NSFontManager.shared.font(withFamily: family, traits: traits, weight: lower.contains("bold") ? 9 : 5, size: size) {
            return styled
        }
        return NSFont(name: family, size: size) ?? NSFont.systemFont(ofSize: size)
    }
}
