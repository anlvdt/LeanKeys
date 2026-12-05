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
        /// Legacy encoding -> Unicode. `nil` guesses the encoding.
        case toUnicode(from: VietnameseCharset?)
        /// Unicode -> legacy encoding.
        case fromUnicode(to: VietnameseCharset)

        public static let caseTools: [Action] = [.stripDiacritics, .uppercase, .lowercase, .sentenceCase, .titleCase]

        public var title: String {
            switch self {
            case .stripDiacritics: return "Bỏ dấu tiếng Việt"
            case .uppercase: return "CHỮ HOA"
            case .lowercase: return "chữ thường"
            case .sentenceCase: return "Viết hoa đầu câu"
            case .titleCase: return "Viết Hoa Từng Từ"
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
        case let .toUnicode(from?): return from.decode(text)
        case .toUnicode(nil): return VietnameseCharsetDetector.detect(text)?.text ?? text
        case let .fromUnicode(to): return to.encode(text)
        }
    }

    public static func stripDiacritics(_ text: String) -> String {
        caseMapped(text.precomposedStringWithCanonicalMapping, stripDiacriticsMap).joined()
    }

    public static func sentenceCase(_ text: String) -> String {
        caseMapped(text.precomposedStringWithCanonicalMapping, sentenceCaseMap).joined()
    }

    public static func titleCase(_ text: String) -> String {
        caseMapped(text.precomposedStringWithCanonicalMapping, titleCaseMap).joined()
    }

    // Kept for callers of the 1.x API.
    public static func tcvn3ToUnicode(_ text: String) -> String { VietnameseCharset.tcvn3.decode(text) }
    public static func unicodeToTCVN3(_ text: String) -> String { VietnameseCharset.tcvn3.encode(text) }
    public static func vniWindowsToUnicode(_ text: String) -> String { VietnameseCharset.vniWindows.decode(text) }
    public static func unicodeToVNIWindows(_ text: String) -> String { VietnameseCharset.vniWindows.encode(text) }

    /// One output string per input Character, so formatting runs can be kept when the text is styled.
    typealias CharacterMap = ([Character]) -> [String]

    static func caseMapped(_ text: String, _ map: CharacterMap) -> [String] { map(Array(text)) }

    static let stripDiacriticsMap: CharacterMap = { chars in
        chars.map { ch in
            switch ch {
            case "đ": return "d"
            case "Đ": return "D"
            default:
                guard !ch.isASCII else { return String(ch) }
                var kept = String.UnicodeScalarView()
                for s in String(ch).decomposedStringWithCanonicalMapping.unicodeScalars
                where !(0x0300...0x036F).contains(s.value) { kept.append(s) }
                return String(kept)
            }
        }
    }

    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…"]
    /// Marks that may sit between a sentence end and the first letter of the next sentence.
    private static let openers: Set<Character> = ["\"", "“", "‘", "'", "(", "[", "«", "-", "–", "—", "*", "•"]
    /// Marks that close a sentence after its end mark ("Đi." → `."`).
    private static let closers: Set<Character> = [")", "]", "”", "’", "»"]

    static let sentenceCaseMap: CharacterMap = { chars in
        var out: [String] = []
        out.reserveCapacity(chars.count)
        var capNext = true
        for ch in chars {
            if ch.isLetter {
                out.append(capNext ? String(ch).uppercased() : String(ch).lowercased())
                capNext = false
                continue
            }
            out.append(String(ch))
            if sentenceEnds.contains(ch) || ch.isNewline {
                capNext = true
            } else if !(ch.isWhitespace || openers.contains(ch) || closers.contains(ch)) {
                capNext = false // "1, 2 và ba" or "ok, tốt": a digit or comma starts no sentence
            }
        }
        return out
    }

    static let titleCaseMap: CharacterMap = { chars in
        var out: [String] = []
        out.reserveCapacity(chars.count)
        var atWordStart = true
        for (i, ch) in chars.enumerated() {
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

    func apply(_ action: VietnameseTextToolkit.Action, pasteboard: NSPasteboard) -> VietnameseTextToolkit.Outcome {
        guard let plain = pasteboard.string(forType: .string), !plain.isEmpty else { return .emptyClipboard }

        // Pick the conversion (and refuse ones that would wreck text that is already Unicode).
        var decodeCharset: VietnameseCharset?
        var detectedLabel: String?
        switch action {
        case let .toUnicode(from?):
            if from.decodingDamagesUnicode && VietnameseCharset.containsUnicodeVietnamese(plain) { return .alreadyUnicode }
            decodeCharset = from
        case .toUnicode(nil):
            guard let guess = VietnameseCharsetDetector.detect(plain) else {
                return VietnameseCharset.containsUnicodeVietnamese(plain) ? .alreadyUnicode : .notRecognized
            }
            decodeCharset = guess.charset
            detectedLabel = guess.charset.shortName
        default:
            break
        }
        let effective: VietnameseTextToolkit.Action = decodeCharset.map { .toUnicode(from: $0) } ?? action

        let rich = pasteboard.data(forType: .rtf).flatMap {
            NSAttributedString(rtf: $0, documentAttributes: nil)
        }
        let newPlain: String
        var newRTF: Data?
        if let rich, rich.length > 0, Self.sameText(rich.string, plain) {
            let converted = Self.transform(rich, action: effective)
            newPlain = converted.string
            newRTF = converted.rtf(from: NSRange(location: 0, length: converted.length), documentAttributes: [:])
        } else {
            newPlain = VietnameseTextToolkit.transform(plain, action: effective)
        }
        // Compare code points: Swift's == treats NFD and NFC spellings as equal, and NFD -> NFC is a real change.
        guard !newPlain.unicodeScalars.elementsEqual(plain.unicodeScalars) else { return .unchanged }

        let snapshot = Self.snapshot(pasteboard)
        pasteboard.clearContents()
        if let newRTF { pasteboard.setData(newRTF, forType: .rtf) }
        pasteboard.setString(newPlain, forType: .string)

        lock.lock()
        lastSnapshot = Snapshot(pasteboardName: pasteboard.name, items: snapshot, changeCount: pasteboard.changeCount)
        lock.unlock()

        return .done(Self.describe(action, detected: detectedLabel))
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
        case .stripDiacritics, .uppercase, .lowercase, .sentenceCase, .titleCase:
            let map: VietnameseTextToolkit.CharacterMap
            switch action {
            case .stripDiacritics: map = VietnameseTextToolkit.stripDiacriticsMap
            case .uppercase: map = { $0.map { String($0).uppercased() } }
            case .lowercase: map = { $0.map { String($0).lowercased() } }
            case .sentenceCase: map = VietnameseTextToolkit.sentenceCaseMap
            default: map = VietnameseTextToolkit.titleCaseMap
            }
            let chars = Array(string)
            let mapped = map(chars)
            var offset = 0
            var runEnd = 0
            var currentAttrs: [NSAttributedString.Key: Any] = [:]
            var batch = ""
            batch.reserveCapacity(string.utf8.count)
            for (i, ch) in chars.enumerated() {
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
                if case .toUnicode = action, let font = attrs[.font] as? NSFont {
                    let name = font.fontName
                    if name.hasPrefix(".Vn") || name.hasPrefix("VNI-") {
                        if name.hasPrefix(".Vn"), name.hasSuffix("H") { converted = converted.uppercased() }
                        newAttrs[.font] = unicodeFont(replacing: name, size: font.pointSize)
                    }
                }
                out.append(NSAttributedString(string: converted, attributes: newAttrs))
            }
        }
        return out
    }

    static func unicodeFont(replacing legacyName: String, size: CGFloat) -> NSFont {
        let lower = legacyName.lowercased()
        let family: String
        if lower.contains("time") { family = "Times New Roman" }
        else if lower.contains("arial") || lower.contains("helve") { family = "Arial" }
        else if lower.contains("courier") || lower.contains("cour") { family = "Courier New" }
        else { return NSFont.systemFont(ofSize: size) }
        return NSFont(name: family, size: size) ?? NSFont.systemFont(ofSize: size)
    }
}
