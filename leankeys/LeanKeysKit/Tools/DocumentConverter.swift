import AppKit
import Foundation
import PDFKit
import Vision

/// Converts whole files between Vietnamese encodings, like UniKey's converter but for today's formats.
///
/// - Plain text (.txt, .csv, .srt, .md, .html…): read as UTF-8/UTF-16 when it is, otherwise as the legacy
///   bytes it holds; written back as UTF-8 (Unicode) or as legacy bytes (TCVN3, VNI…).
/// - Word, Excel, PowerPoint (.docx, .xlsx, .pptx): the text inside the file is converted in place, keeping
///   every table, image and style. Legacy font names (.VnTime, VNI-Times) become Unicode fonts.
/// - .rtf keeps its formatting; .doc and .odt are converted into .docx (simple formatting only).
/// - PDF cannot be edited in place: its text is taken out (read with OCR when the PDF is a scan) and saved
///   as a .txt file.
///
/// The original file is never changed: the result is written next to it (or into a chosen folder) as
/// "name (Unicode).ext". File contents are read only on demand and never logged.
public enum DocumentConverter {
    public enum Kind: Equatable {
        case plainText, rtf, wordProcessing, officeOpenXML, pdf
    }

    public struct Output: Equatable {
        public let url: URL
        public let decodedFrom: VietnameseCharset?
        /// Extra information for the user ("đã đọc bằng OCR", "3 đoạn đã là Unicode, giữ nguyên"…).
        public let notes: [String]
    }

    public enum Failure: LocalizedError, Equatable {
        case unsupported(String)
        case unreadable(String)
        case notRecognized
        case alreadyUnicode
        case noText
        case writeFailed(String)

        public var errorDescription: String? {
            switch self {
            case let .unsupported(ext): return "Chưa hỗ trợ tệp .\(ext)" + (ext == "xls" ? ". Hãy lưu lại thành .xlsx rồi chuyển." : ".")
            case let .unreadable(why): return "Không đọc được tệp: \(why)"
            case .notRecognized: return "Không nhận ra bảng mã. Hãy chọn bảng mã nguồn bằng tay."
            case .alreadyUnicode: return "Tệp đã là Unicode, không có gì để chuyển."
            case .noText: return "Không lấy được chữ nào từ tệp."
            case let .writeFailed(why): return "Không ghi được tệp kết quả: \(why)"
            }
        }
    }

    static let plainTextExtensions: Set<String> = ["txt", "text", "csv", "tsv", "srt", "vtt", "md", "markdown",
                                                   "html", "htm", "xml", "json", "log", "ini", "tex"]
    static let officeExtensions: Set<String> = ["docx", "docm", "dotx", "xlsx", "xlsm", "xltx", "pptx", "pptm", "potx"]

    public static let supportedExtensions: [String] =
        ["docx", "xlsx", "pptx", "doc", "odt", "rtf", "pdf", "txt", "csv", "srt", "html", "htm", "md"]

    public static func kind(of url: URL) -> Kind? {
        let ext = url.pathExtension.lowercased()
        if plainTextExtensions.contains(ext) { return .plainText }
        if officeExtensions.contains(ext) { return .officeOpenXML }
        switch ext {
        case "rtf": return .rtf
        case "doc", "odt", "wordml": return .wordProcessing
        case "pdf": return .pdf
        default: return nil
        }
    }

    /// Converts `url` and writes the result next to it, or into `outputFolder`.
    public static func convert(_ url: URL, with conversion: VietnameseConversion, outputFolder: URL? = nil) throws -> Output {
        guard let kind = kind(of: url) else { throw Failure.unsupported(url.pathExtension.lowercased()) }
        let folder = outputFolder ?? url.deletingLastPathComponent()
        let label = conversion.target?.shortName ?? "Unicode"
        switch kind {
        case .plainText:
            return try convertPlainText(url, conversion, into: folder, label: label)
        case .rtf:
            return try convertAttributed(url, conversion, into: folder, label: label, readAs: .rtf, writeAs: .rtf, ext: "rtf")
        case .wordProcessing:
            let type: NSAttributedString.DocumentType = url.pathExtension.lowercased() == "odt" ? .openDocument : .docFormat
            var out = try convertAttributed(url, conversion, into: folder, label: label, readAs: type, writeAs: .officeOpenXML, ext: "docx")
            out = Output(url: out.url, decodedFrom: out.decodedFrom, notes: out.notes + ["Đã lưu thành .docx; bảng và hình phức tạp có thể không giữ được."])
            return out
        case .officeOpenXML:
            return try OfficeOpenXML.convert(url, conversion, into: folder, label: label)
        case .pdf:
            return try convertPDF(url, conversion, into: folder, label: label)
        }
    }

    // MARK: - Output names

    /// "Báo cáo (Unicode).docx", then "Báo cáo (Unicode) 2.docx"… so nothing is ever overwritten.
    static func outputURL(for source: URL, in folder: URL, label: String, ext: String? = nil) -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        let ext = ext ?? source.pathExtension
        var candidate = folder.appendingPathComponent("\(base) (\(label))").appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) (\(label)) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return candidate
    }

    // MARK: - Plain text

    /// Reads text files the way they were saved: a BOM or valid UTF-8 means Unicode; anything else is a
    /// legacy 8-bit file, read byte for byte into the code points the encoders work with.
    static func readText(_ data: Data, legacyByteMap: [UInt32] = VietnameseCharset.cp1252) -> (text: String, wasUnicode: Bool) {
        let bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]), let s = String(bytes: bytes.dropFirst(3), encoding: .utf8) { return (s, true) }
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]), let s = String(data: data, encoding: .utf16) { return (s, true) }
        if let s = String(bytes: bytes, encoding: .utf8) { return (s, true) }
        var view = String.UnicodeScalarView()
        for b in bytes { if let s = Unicode.Scalar(legacyByteMap[Int(b)]) { view.append(s) } }
        return (String(view), false)
    }

    /// Legacy encodings are written as their bytes; everything else as UTF-8.
    static func writeText(_ text: String, target: VietnameseCharset?, ext: String) -> Data {
        switch target {
        case nil, .viqr?, .unicodeComposite?, .ncrDecimal?, .ncrHex?, .cString?:
            var data = Data()
            if ["csv", "tsv"].contains(ext) { data.append(contentsOf: [0xEF, 0xBB, 0xBF]) } // Excel needs the BOM
            data.append(contentsOf: Array(text.utf8))
            return data
        case let charset?:
            let reverse: [UInt32: UInt8]
            if charset == .vniMac {
                var map: [UInt32: UInt8] = [:]
                for (b, cp) in VietnameseCharset.macRoman.enumerated() { map[cp] = UInt8(b) }
                reverse = map
            } else {
                reverse = VietnameseCharset.cp1252Reverse
            }
            return Data(text.unicodeScalars.map { reverse[$0.value] ?? 0x3F })
        }
    }

    private static func convertPlainText(_ url: URL, _ conversion: VietnameseConversion, into folder: URL, label: String) throws -> Output {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw Failure.unreadable(error.localizedDescription) }
        let byteMap = conversion.source == .charset(.vniMac) ? VietnameseCharset.macRoman : VietnameseCharset.cp1252
        let (text, _) = readText(data, legacyByteMap: byteMap)
        guard !text.isEmpty else { throw Failure.noText }
        let result = try checked(conversion.convert(text), conversion: conversion, original: text)
        let ext = url.pathExtension.lowercased()
        let out = outputURL(for: url, in: folder, label: label)
        do { try writeText(result.text, target: conversion.target, ext: ext).write(to: out) } catch {
            throw Failure.writeFailed(error.localizedDescription)
        }
        return Output(url: out, decodedFrom: result.decodedFrom, notes: notes(for: result))
    }

    /// Turns "nothing happened" into a clear failure instead of writing an identical copy.
    static func checked(_ result: VietnameseConversion.Result, conversion: VietnameseConversion, original: String) throws -> VietnameseConversion.Result {
        if conversion.source == .auto, result.decodedFrom == nil, conversion.target == nil, conversion.caseTool == .keep {
            throw VietnameseCharset.containsUnicodeVietnamese(original) ? Failure.alreadyUnicode : Failure.notRecognized
        }
        return result
    }

    static func notes(for result: VietnameseConversion.Result) -> [String] {
        var notes: [String] = []
        if let from = result.decodedFrom { notes.append("Bảng mã nguồn: \(from.shortName)") }
        if result.skippedUnicodeParts > 0 { notes.append("\(result.skippedUnicodeParts) đoạn đã đúng Unicode, giữ nguyên.") }
        return notes
    }

    // MARK: - RTF, DOC, ODT

    /// Executes AppKit attributed-string / importer calls on the main thread when invoked from a worker queue.
    private static func onMain<T>(_ work: () throws -> T) throws -> T {
        if Thread.isMainThread { return try work() }
        return try DispatchQueue.main.sync(execute: work)
    }

    private static func convertAttributed(_ url: URL, _ conversion: VietnameseConversion, into folder: URL, label: String,
                                          readAs: NSAttributedString.DocumentType, writeAs: NSAttributedString.DocumentType,
                                          ext: String) throws -> Output {
        let (attributed, from, data): (NSAttributedString, VietnameseCharset?, Data) = try onMain {
            let attr: NSAttributedString
            do {
                attr = try NSAttributedString(url: url, options: [.documentType: readAs], documentAttributes: nil)
            } catch { throw Failure.unreadable(error.localizedDescription) }
            guard attr.length > 0 else { throw Failure.noText }
            let detectedFrom: VietnameseCharset?
            switch conversion.source {
            case .unicode: detectedFrom = nil
            case let .charset(c): detectedFrom = c
            case .auto: detectedFrom = VietnameseCharsetDetector.detect(attr.string)?.charset ?? fontHint(in: attr)
            }
            if conversion.source == .auto, detectedFrom == nil, conversion.target == nil, conversion.caseTool == .keep {
                throw VietnameseCharset.containsUnicodeVietnamese(attr.string) ? Failure.alreadyUnicode : Failure.notRecognized
            }
            let converted = convertAttributed(attr, conversion, decodingFrom: detectedFrom)
            let encoded: Data
            do {
                encoded = try converted.data(from: NSRange(location: 0, length: converted.length),
                                             documentAttributes: [.documentType: writeAs])
            } catch { throw Failure.writeFailed(error.localizedDescription) }
            return (attr, detectedFrom, encoded)
        }
        _ = attributed
        let out = outputURL(for: url, in: folder, label: label, ext: ext)
        do {
            try data.write(to: out)
        } catch { throw Failure.writeFailed(error.localizedDescription) }
        return Output(url: out, decodedFrom: from, notes: from.map { ["Bảng mã nguồn: \($0.shortName)"] } ?? [])
    }

    /// The legacy encoding a document's fonts point to (.VnTime → TCVN3, VNI-Times → VNI).
    static func fontHint(in text: NSAttributedString) -> VietnameseCharset? {
        var hint: VietnameseCharset?
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            guard let name = (value as? NSFont)?.fontName else { return }
            if name.hasPrefix(".Vn") { hint = .tcvn3; stop.pointee = true }
            else if name.hasPrefix("VNI-") { hint = .vniWindows; stop.pointee = true }
        }
        return hint
    }

    /// Converts styled text paragraph by paragraph, keeping each run's formatting.
    static func convertAttributed(_ text: NSAttributedString, _ conversion: VietnameseConversion,
                                  decodingFrom from: VietnameseCharset?) -> NSAttributedString {
        let ns = text.string as NSString
        let out = NSMutableAttributedString()
        var paragraphStart = 0
        while paragraphStart < ns.length {
            let paraRange = ns.paragraphRange(for: NSRange(location: paragraphStart, length: 0))
            var runs: [(String, [NSAttributedString.Key: Any])] = []
            text.enumerateAttributes(in: paraRange) { attrs, range, _ in
                runs.append((ns.substring(with: range), attrs))
            }
            let pieces = conversion.convertPieces(runs.map(\.0), decodingFrom: from)
            for (i, piece) in pieces.enumerated() {
                var attrs = runs[i].1
                var piece = piece
                if from != nil, conversion.target == nil, let font = attrs[.font] as? NSFont {
                    let name = font.fontName
                    if name.hasPrefix(".Vn") || name.hasPrefix("VNI-") {
                        if name.hasPrefix(".Vn"), name.hasSuffix("H") { piece = piece.uppercased() }
                        attrs[.font] = ClipboardTextTool.unicodeFont(replacing: name, size: font.pointSize)
                    }
                }
                out.append(NSAttributedString(string: piece, attributes: attrs))
            }
            paragraphStart = paraRange.location + paraRange.length
        }
        return out
    }

    // MARK: - PDF

    private static func convertPDF(_ url: URL, _ conversion: VietnameseConversion, into folder: URL, label: String) throws -> Output {
        guard let document = PDFDocument(url: url) else { throw Failure.unreadable("PDF hỏng hoặc có mật khẩu.") }
        var notes: [String] = ["PDF không sửa trực tiếp được; chữ đã được lấy ra và lưu thành .txt."]
        var text = document.string ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = try recognizeText(in: document)
            notes.append("PDF là ảnh quét: chữ được đọc bằng OCR, nên kiểm tra lại.")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.noText }
        var conversion = conversion
        // OCR output is already Unicode.
        if notes.count > 1, conversion.source == .auto { conversion.source = .unicode }
        let result: VietnameseConversion.Result
        if notes.count > 1 {
            result = conversion.convert(text)
        } else {
            result = try checked(conversion.convert(text), conversion: conversion, original: text)
        }
        let out = outputURL(for: url, in: folder, label: label, ext: "txt")
        do { try writeText(result.text, target: conversion.target, ext: "txt").write(to: out) } catch {
            throw Failure.writeFailed(error.localizedDescription)
        }
        return Output(url: out, decodedFrom: result.decodedFrom, notes: notes + Self.notes(for: result))
    }

    /// Reads a scanned PDF with Apple's on-device text recognition (Vietnamese and English).
    static func recognizeText(in document: PDFDocument) throws -> String {
        var pages: [String] = []
        for index in 0..<document.pageCount {
            let pageText: String? = try autoreleasepool {
                guard let page = document.page(at: index) else { return nil }
                let bounds = page.bounds(for: .mediaBox)
                let scale: CGFloat = 2.5
                let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
                let image = page.thumbnail(of: size, for: .mediaBox)
                guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                let supported = (try? request.supportedRecognitionLanguages()) ?? []
                request.recognitionLanguages = ["vi-VN", "en-US"].filter { supported.contains($0) }
                do { try VNImageRequestHandler(cgImage: cg).perform([request]) } catch {
                    throw Failure.unreadable("OCR lỗi: \(error.localizedDescription)")
                }
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                return lines.joined(separator: "\n")
            }
            if let pageText { pages.append(pageText) }
        }
        return pages.joined(separator: "\n\n")
    }
}

// MARK: - Word, Excel, PowerPoint

/// Edits the XML inside .docx/.xlsx/.pptx: only text nodes and font names change, so layout, tables,
/// images and styles survive untouched.
enum OfficeOpenXML {
    /// Parts that hold text, by package type.
    static func isTextPart(_ path: String) -> Bool {
        let p = path.lowercased()
        guard p.hasSuffix(".xml") else { return false }
        if p.hasPrefix("word/") {
            let name = (p as NSString).lastPathComponent
            return name == "document.xml" || name.hasPrefix("header") || name.hasPrefix("footer")
                || name == "footnotes.xml" || name == "endnotes.xml" || name == "comments.xml"
        }
        if p.hasPrefix("ppt/slides/") || p.hasPrefix("ppt/notesslides/") { return true }
        if p == "xl/sharedstrings.xml" || p.hasPrefix("xl/worksheets/") { return true }
        return false
    }

    static func convert(_ url: URL, _ conversion: VietnameseConversion, into folder: URL, label: String) throws -> DocumentConverter.Output {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("LeanKeysConvert-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: work) }
        do { try fm.createDirectory(at: work, withIntermediateDirectories: true) } catch {
            throw DocumentConverter.Failure.writeFailed(error.localizedDescription)
        }
        try validateArchive(at: url)
        try run("/usr/bin/unzip", ["-q", "-o", url.path, "-d", work.path])
        try validateExtractedTree(at: work)

        let files = (fm.enumerator(at: work, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension.lowercased() == "xml" || $0.pathExtension.lowercased() == "rels" }
        let root = work.standardizedFileURL.path
        func relative(_ f: URL) -> String { String(f.standardizedFileURL.path.dropFirst(root.count + 1)) }
        let textParts = files.filter { isTextPart(relative($0)) }.sorted { relative($0) < relative($1) }
        guard !textParts.isEmpty else { throw DocumentConverter.Failure.unreadable("không phải tệp Word/Excel/PowerPoint hợp lệ.") }

        var xml: [URL: String] = [:]
        for part in files where part.pathExtension.lowercased() == "xml" {
            guard let data = try? Data(contentsOf: part), let s = String(data: data, encoding: .utf8) else { continue }
            xml[part] = s
        }

        let original = xml
        // Decide the source once for the whole document.
        let allText = textParts.compactMap { xml[$0] }.map { paragraphs(in: $0).map { $0.texts.joined() }.joined(separator: "\n") }
            .joined(separator: "\n")
        let from: VietnameseCharset?
        switch conversion.source {
        case .unicode: from = nil
        case let .charset(c): from = c
        case .auto:
            from = VietnameseCharsetDetector.detect(allText)?.charset ?? fontHint(in: xml.values.joined())
        }
        if conversion.source == .auto, from == nil, conversion.target == nil, conversion.caseTool == .keep {
            throw VietnameseCharset.containsUnicodeVietnamese(allText) ? DocumentConverter.Failure.alreadyUnicode : DocumentConverter.Failure.notRecognized
        }

        var skipped = 0
        for part in textParts {
            guard let source = xml[part] else { continue }
            let (converted, skippedHere) = convertPart(source, conversion, decodingFrom: from)
            xml[part] = converted
            skipped += skippedHere
        }
        if from != nil, conversion.target == nil {
            for (part, source) in xml { xml[part] = replaceLegacyFonts(source) }
        }
        for (part, source) in xml where source != original[part] {
            do { try Data(source.utf8).write(to: part) } catch { throw DocumentConverter.Failure.writeFailed(error.localizedDescription) }
        }

        let out = DocumentConverter.outputURL(for: url, in: folder, label: label)
        // [Content_Types].xml first, then the rest, without Finder clutter.
        try run("/usr/bin/zip", ["-X", "-q", "-r", out.path, "[Content_Types].xml", ".", "-x", ".DS_Store", "__MACOSX/*"], in: work)
        var notes: [String] = []
        if let from { notes.append("Bảng mã nguồn: \(from.shortName)") }
        if skipped > 0 { notes.append("\(skipped) đoạn đã đúng Unicode, giữ nguyên.") }
        if let target = conversion.target, [.tcvn3, .vniWindows, .vniMac].contains(target) {
            notes.append(target == .tcvn3 ? "Mở tệp với font .VnTime để đọc đúng." : "Mở tệp với font VNI-Times để đọc đúng.")
        }
        return DocumentConverter.Output(url: out, decodedFrom: from, notes: notes)
    }

    // MARK: Text nodes

    struct Paragraph {
        var ranges: [Range<String.Index>] // content ranges of the text nodes, in document order
        var texts: [String] // unescaped
        var allCapsFlags: [Bool] = [] // true when the enclosing run uses a TCVN3 all-caps font (.Vn*H)
    }

    private static let textNode = try! NSRegularExpression(pattern: "<(w:t|a:t|t)(\\s[^>]*)?>([^<]*)</\\1>")
    private static let paragraphEnd = try! NSRegularExpression(pattern: "</(w:p|a:p|si|is)>")
    private static let allCapsLegacyFont = try! NSRegularExpression(pattern: "=\"\\.Vn[^\"]*H\"")

    /// True when the XML immediately preceding a text node within the same run specifies a TCVN3 all-caps font
    /// (such as `.VnTimeH` or `.VnArialH`).
    private static func isAllCapsRun(in xml: NSString, before location: Int) -> Bool {
        let searchStart = max(0, location - 2048)
        let window = xml.substring(with: NSRange(location: searchStart, length: location - searchStart))
        // Find the start of the enclosing run (<w:r> / <w:r ...> or <a:r> / <a:r ...>), not crossing a run/paragraph end.
        let runOpen = [
            window.range(of: "<w:r>", options: .backwards)?.lowerBound,
            window.range(of: "<w:r ", options: .backwards)?.lowerBound,
            window.range(of: "<a:r>", options: .backwards)?.lowerBound,
            window.range(of: "<a:r ", options: .backwards)?.lowerBound,
        ].compactMap { $0 }.max()
        guard let runOpen else { return false }
        let runSlice = String(window[runOpen...])
        if runSlice.contains("</w:r>") || runSlice.contains("</a:r>") || runSlice.contains("</w:p>") || runSlice.contains("</a:p>") {
            return false
        }
        let sliceNS = runSlice as NSString
        return allCapsLegacyFont.firstMatch(in: runSlice, range: NSRange(location: 0, length: sliceNS.length)) != nil
    }

    /// Groups text nodes into paragraphs: a paragraph ends where Word/PowerPoint/Excel closes one.
    static func paragraphs(in xml: String) -> [Paragraph] {
        let ns = xml as NSString
        var result: [Paragraph] = []
        var current = Paragraph(ranges: [], texts: [], allCapsFlags: [])
        var lastEnd = 0
        for match in textNode.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let gap = NSRange(location: lastEnd, length: match.range.location - lastEnd)
            if !current.ranges.isEmpty, paragraphEnd.firstMatch(in: xml, range: gap) != nil {
                result.append(current)
                current = Paragraph(ranges: [], texts: [], allCapsFlags: [])
            }
            let content = match.range(at: 3)
            if let r = Range(content, in: xml) {
                current.ranges.append(r)
                current.texts.append(unescape(String(xml[r])))
                current.allCapsFlags.append(isAllCapsRun(in: ns, before: match.range.location))
            }
            lastEnd = match.range.location + match.range.length
        }
        if !current.ranges.isEmpty { result.append(current) }
        return result
    }

    static func convertPart(_ xml: String, _ conversion: VietnameseConversion, decodingFrom from: VietnameseCharset?) -> (String, Int) {
        var replacements: [(Range<String.Index>, String)] = []
        var skipped = 0
        for para in paragraphs(in: xml) {
            if let from, VietnameseConversion.decodeIfBetter(para.texts.joined(), from) == nil { skipped += 1 }
            let converted = conversion.convertPieces(para.texts, decodingFrom: from)
            for (index, (range, rawText)) in zip(para.ranges, converted).enumerated() {
                let isAllCaps = from != nil && conversion.target == nil
                    && index < para.allCapsFlags.count && para.allCapsFlags[index]
                let text = isAllCaps ? rawText.uppercased() : rawText
                replacements.append((range, escape(text)))
            }
        }
        var out = xml
        for (range, text) in replacements.reversed() { out.replaceSubrange(range, with: text) }
        return (out, skipped)
    }

    static func unescape(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
        out = VietnameseCharset.decodeNCR(out)
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: Fonts

    private static let legacyFontValue = try! NSRegularExpression(pattern: "=\"(\\.Vn[^\"]*|VNI-[^\"]*)\"")

    static func fontHint(in xml: String) -> VietnameseCharset? {
        if xml.contains("\".Vn") { return .tcvn3 }
        if xml.contains("\"VNI-") { return .vniWindows }
        return nil
    }

    /// .VnTime/.VnTimeH → Times New Roman, .VnArial → Arial, VNI-Times → Times New Roman…
    static func replaceLegacyFonts(_ xml: String) -> String {
        let ns = xml as NSString
        var out = ""
        var last = 0
        for match in legacyFontValue.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            out += "=\"\(unicodeFontName(for: ns.substring(with: match.range(at: 1))))\""
            last = match.range.location + match.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    static func unicodeFontName(for legacy: String) -> String {
        let lower = legacy.lowercased()
        if lower.contains("time") { return "Times New Roman" }
        if lower.contains("arial") || lower.contains("helve") { return "Arial" }
        if lower.contains("cour") { return "Courier New" }
        return "Times New Roman"
    }

    // MARK: Zip

    /// Maximum total uncompressed size accepted from a single OOXML archive (512 MB).
    static let maxUncompressedBytes: UInt64 = 512 * 1024 * 1024

    /// Validates archive entry paths and modes before extracting: rejects absolute paths, `..` traversal,
    /// symbolic links, and oversized archives.
    static func validateArchive(at url: URL) throws {
        let paths = try runCapturingOutput("/usr/bin/zipinfo", ["-1", url.path])
            .split(whereSeparator: \.isNewline).map(String.init)
        try validateArchiveEntryPaths(paths)
        let listing = try runCapturingOutput("/usr/bin/zipinfo", ["-l", url.path])
            .split(whereSeparator: \.isNewline).map(String.init)
        try validateArchiveListingLines(listing)
    }

    static func validateArchiveEntryPaths(_ paths: [String]) throws {
        for path in paths {
            if path.hasPrefix("/") || path.hasPrefix("\\") {
                throw DocumentConverter.Failure.unreadable("tệp nén chứa đường dẫn tuyệt đối không an toàn.")
            }
            let components = path.split(whereSeparator: { $0 == "/" || $0 == "\\" })
            if components.contains("..") {
                throw DocumentConverter.Failure.unreadable("tệp nén chứa đường dẫn không hợp lệ (..).")
            }
        }
    }

    static func validateArchiveListingLines(_ lines: [String]) throws {
        var totalBytes: UInt64 = 0
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let fields = trimmed.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 4 else { continue }
            let mode = fields[0]
            // Unix mode strings from zipinfo -l look like "-rw-r--r--", "drwxr-xr-x", or "lrwxr-xr-x".
            guard mode.count == 10 else { continue }
            if mode.first == "l" {
                throw DocumentConverter.Failure.unreadable("tệp nén chứa liên kết tượng trưng (symlink) không an toàn.")
            }
            if let size = UInt64(fields[3]) {
                let (sum, overflow) = totalBytes.addingReportingOverflow(size)
                if overflow || sum > maxUncompressedBytes {
                    throw DocumentConverter.Failure.unreadable("tệp nén vượt quá kích thước cho phép.")
                }
                totalBytes = sum
            }
        }
    }

    /// Post-extraction check: ensures no symlink was created and every extracted file resolves inside `root`.
    static func validateExtractedTree(at root: URL) throws {
        let fm = FileManager.default
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) else { return }
        for case let item as URL in enumerator {
            let values = try item.resourceValues(forKeys: [.isSymbolicLinkKey])
            if values.isSymbolicLink == true {
                throw DocumentConverter.Failure.unreadable("tệp nén chứa liên kết tượng trưng (symlink) không an toàn.")
            }
            let resolved = item.resolvingSymlinksInPath().standardizedFileURL.path
            if resolved != canonicalRoot && !resolved.hasPrefix(prefix) {
                throw DocumentConverter.Failure.unreadable("tệp nén trích xuất ra ngoài thư mục tạm.")
            }
        }
    }

    private static func runCapturingOutput(_ tool: String, _ args: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { throw DocumentConverter.Failure.unreadable(error.localizedDescription) }
        // Drain both pipes before waitUntilExit to avoid >64 KB pipe deadlocks.
        var errData = Data()
        let errGroup = DispatchGroup()
        errGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = errors.fileHandleForReading.readDataToEndOfFile()
            errGroup.leave()
        }
        let outData = output.fileHandleForReading.readDataToEndOfFile()
        errGroup.wait()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: errData, encoding: .utf8) ?? ""
            throw DocumentConverter.Failure.unreadable("\((tool as NSString).lastPathComponent) lỗi \(process.terminationStatus) \(message.prefix(200))")
        }
        return String(decoding: outData, as: UTF8.self)
    }

    static func run(_ tool: String, _ args: [String], in directory: URL? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        if let directory { process.currentDirectoryURL = directory }
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        do { try process.run() } catch { throw DocumentConverter.Failure.unreadable(error.localizedDescription) }
        // Read stderr pipe BEFORE waitUntilExit() to prevent >64 KB pipe buffer deadlock.
        let errData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: errData, encoding: .utf8) ?? ""
            throw DocumentConverter.Failure.unreadable("\((tool as NSString).lastPathComponent) lỗi \(process.terminationStatus) \(message.prefix(200))")
        }
    }
}
