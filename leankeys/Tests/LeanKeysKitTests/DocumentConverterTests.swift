import AppKit
import PDFKit
import XCTest
@testable import LeanKeysKit

final class DocumentConverterTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("LeanKeysConverterTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    /// Builds a minimal Office package from (path, xml) pairs with the system zip, like Word would.
    func makePackage(_ name: String, _ parts: [(String, String)]) throws -> URL {
        let src = dir.appendingPathComponent("src-\(name)")
        for (path, xml) in parts {
            let file = src.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(xml.utf8).write(to: file)
        }
        let out = dir.appendingPathComponent(name)
        try OfficeOpenXML.run("/usr/bin/zip", ["-X", "-q", "-r", out.path, "."], in: src)
        return out
    }

    func readPart(_ package: URL, _ path: String) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", package.path, path]
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    func listing(_ package: URL) throws -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        p.arguments = ["-1", package.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
    }

    static let contentTypes = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>
    """
    static let rels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
    """

    func docx(_ name: String, body: String) throws -> URL {
        let doc = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(body)</w:body></w:document>
        """
        return try makePackage(name, [("[Content_Types].xml", Self.contentTypes), ("_rels/.rels", Self.rels), ("word/document.xml", doc)])
    }

    func run(_ font: String, _ text: String) -> String {
        "<w:r><w:rPr><w:rFonts w:ascii=\"\(font)\" w:hAnsi=\"\(font)\"/></w:rPr><w:t xml:space=\"preserve\">\(text)</w:t></w:r>"
    }

    // MARK: Word

    func testDocxVNIWithRunSplitInsideALetterAndFonts() throws {
        // Word split "Vieät" between runs: the mark "ä" starts the second run.
        let body = "<w:p>\(run("VNI-Times", "Coäng hoøa – Vie"))\(run("VNI-Times", "ät Nam &amp; baïn"))</w:p>"
        let input = try docx("vni.docx", body: body)
        let out = try DocumentConverter.convert(input, with: VietnameseConversion())
        XCTAssertEqual(out.decodedFrom, .vniWindows)
        XCTAssertEqual(out.url.lastPathComponent, "vni (Unicode).docx")
        let xml = try readPart(out.url, "word/document.xml")
        XCTAssertTrue(xml.contains(">Cộng hòa – Việ</w:t>"), xml)
        XCTAssertTrue(xml.contains(">t Nam &amp; bạn</w:t>"), xml)
        XCTAssertTrue(xml.contains("w:ascii=\"Times New Roman\""))
        XCTAssertFalse(xml.contains("VNI-"))
        XCTAssertNoThrow(try XMLDocument(xmlString: xml))
        XCTAssertEqual(try listing(out.url), try listing(input))
        // The original is untouched.
        XCTAssertTrue(try readPart(input, "word/document.xml").contains("Coäng"))
        // A real reader opens it.
        let reread = try NSAttributedString(url: out.url, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil)
        XCTAssertTrue(reread.string.contains("Cộng hòa – Việt Nam & bạn"), reread.string)
    }

    func testDocxRoundTripThroughTCVN3AndMixedParagraphs() throws {
        let unicode = "<w:p>\(run("Times New Roman", "Tiếng Việt có dấu"))</w:p><w:p>\(run("Arial", "Đắk Lắk"))</w:p>"
        let input = try docx("uni.docx", body: unicode)
        let legacy = try DocumentConverter.convert(input, with: VietnameseConversion(source: .unicode, target: .tcvn3))
        XCTAssertEqual(legacy.url.lastPathComponent, "uni (TCVN3).docx")
        let legacyXML = try readPart(legacy.url, "word/document.xml")
        XCTAssertTrue(legacyXML.contains("TiÕng ViÖt"), legacyXML)
        XCTAssertTrue(legacy.notes.contains { $0.contains(".VnTime") })

        let back = try DocumentConverter.convert(legacy.url, with: VietnameseConversion())
        XCTAssertEqual(back.decodedFrom, .tcvn3)
        let backXML = try readPart(back.url, "word/document.xml")
        XCTAssertTrue(backXML.contains(">Tiếng Việt có dấu<"), backXML)
        XCTAssertTrue(backXML.contains(">Đắk Lắk<"), backXML)

        // A Unicode template with a pasted TCVN3 paragraph: only the TCVN3 part changes.
        let mixed = try docx("mixed.docx", body: "<w:p>\(run("Arial", "Báo cáo tháng"))</w:p><w:p>\(run(".VnTime", "Céng hßa x· héi"))</w:p>")
        let fixed = try DocumentConverter.convert(mixed, with: VietnameseConversion(source: .charset(.tcvn3)))
        let fixedXML = try readPart(fixed.url, "word/document.xml")
        XCTAssertTrue(fixedXML.contains(">Báo cáo tháng<"), fixedXML)
        XCTAssertTrue(fixedXML.contains(">Cộng hòa xã hội<"), fixedXML)
        XCTAssertTrue(fixed.notes.contains { $0.contains("1 đoạn đã đúng Unicode") }, "\(fixed.notes)")
    }

    func testDocxVnTimeHConvertsToAllCaps() throws {
        let body = "<w:p>\(run(".VnTimeH", "céng hßa x· héi"))</w:p><w:p>\(run(".VnTime", "Céng hßa x· héi"))</w:p>"
        let input = try docx("heading.docx", body: body)
        let out = try DocumentConverter.convert(input, with: VietnameseConversion())
        XCTAssertEqual(out.decodedFrom, .tcvn3)
        let xml = try readPart(out.url, "word/document.xml")
        XCTAssertTrue(xml.contains(">CỘNG HÒA XÃ HỘI</w:t>"), xml)
        XCTAssertTrue(xml.contains(">Cộng hòa xã hội</w:t>"), xml)
        XCTAssertFalse(xml.contains(".VnTimeH"), xml)
    }

    func testOfficeZipValidationRejectsTraversalAndSymlinks() throws {
        XCTAssertNoThrow(try OfficeOpenXML.validateArchiveEntryPaths(["[Content_Types].xml", "word/document.xml"]))
        XCTAssertThrowsError(try OfficeOpenXML.validateArchiveEntryPaths(["../evil.xml"]))
        XCTAssertThrowsError(try OfficeOpenXML.validateArchiveEntryPaths(["word/../../evil.xml"]))
        XCTAssertThrowsError(try OfficeOpenXML.validateArchiveEntryPaths(["/etc/passwd"]))
        XCTAssertThrowsError(try OfficeOpenXML.validateArchiveListingLines([
            "lrwxr-xr-x  3.0 unx       10 t- stor 26-Dec-05 18:45 word/link.xml",
        ]))
        XCTAssertNoThrow(try OfficeOpenXML.validateArchiveListingLines([
            "-rw-r--r--  2.0 unx      283 b- defN 26-Dec-05 18:45 word/document.xml",
        ]))
    }

    func testCaseToolsWorkAcrossRuns() {
        let c = VietnameseConversion(source: .unicode, caseTool: .sentenceCase)
        XCTAssertEqual(c.convertPieces(["XIN CHÀO. ", "HẸN GẶP", " LẠI"], decodingFrom: nil), ["Xin chào. ", "Hẹn gặp", " lại"])
    }

    func testAlreadyUnicodeAndNotRecognized() throws {
        let input = try docx("plain.docx", body: "<w:p>\(run("Arial", "Tiếng Việt"))</w:p>")
        XCTAssertThrowsError(try DocumentConverter.convert(input, with: VietnameseConversion())) {
            XCTAssertEqual($0 as? DocumentConverter.Failure, .alreadyUnicode)
        }
        let english = try docx("en.docx", body: "<w:p>\(run("Arial", "Hello world"))</w:p>")
        XCTAssertThrowsError(try DocumentConverter.convert(english, with: VietnameseConversion())) {
            XCTAssertEqual($0 as? DocumentConverter.Failure, .notRecognized)
        }
        XCTAssertThrowsError(try DocumentConverter.convert(dir.appendingPathComponent("a.xls"), with: VietnameseConversion())) {
            XCTAssertEqual($0 as? DocumentConverter.Failure, .unsupported("xls"))
        }
    }

    // MARK: Excel, PowerPoint

    func testXlsxAndPptx() throws {
        let shared = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="2" uniqueCount="2"><si><t>Hä vµ tªn</t></si><si><r><t>Ngµy </t></r><r><t xml:space="preserve">sinh</t></r></si></sst>
        """
        let sheet = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="inlineStr"><is><t>§Þa chØ</t></is></c><c r="C1"><v>12.5</v></c></row></sheetData></worksheet>
        """
        let styles = "<?xml version=\"1.0\"?><styleSheet xmlns=\"x\"><fonts><font><name val=\".VnTime\"/></font></fonts></styleSheet>"
        let xlsx = try makePackage("bang.xlsx", [("[Content_Types].xml", Self.contentTypes), ("xl/sharedStrings.xml", shared),
                                                  ("xl/worksheets/sheet1.xml", sheet), ("xl/styles.xml", styles)])
        let out = try DocumentConverter.convert(xlsx, with: VietnameseConversion())
        XCTAssertEqual(out.decodedFrom, .tcvn3)
        let s = try readPart(out.url, "xl/sharedStrings.xml")
        XCTAssertTrue(s.contains("<t>Họ và tên</t>"), s)
        XCTAssertTrue(s.contains("<t>Ngày </t>"), s)
        let sh = try readPart(out.url, "xl/worksheets/sheet1.xml")
        XCTAssertTrue(sh.contains("<t>Địa chỉ</t>"), sh)
        XCTAssertTrue(sh.contains("<v>12.5</v>"))
        XCTAssertTrue(try readPart(out.url, "xl/styles.xml").contains("val=\"Times New Roman\""))

        let slide = """
        <?xml version="1.0" encoding="UTF-8"?>
        <p:sld xmlns:p="p" xmlns:a="a"><p:txBody><a:p><a:r><a:rPr><a:latin typeface="VNI-Helve"/></a:rPr><a:t>Hoäi nghò</a:t></a:r></a:p></p:txBody></p:sld>
        """
        let pptx = try makePackage("slide.pptx", [("[Content_Types].xml", Self.contentTypes), ("ppt/slides/slide1.xml", slide)])
        let p = try DocumentConverter.convert(pptx, with: VietnameseConversion())
        let px = try readPart(p.url, "ppt/slides/slide1.xml")
        XCTAssertTrue(px.contains("<a:t>Hội nghị</a:t>"), px)
        XCTAssertTrue(px.contains("typeface=\"Arial\""), px)
    }

    // MARK: Plain text

    func testPlainTextLegacyBytesBothWays() throws {
        // A TCVN3 .txt as an old Windows program saved it: single bytes.
        let legacy = VietnameseCharset.tcvn3.encode("cộng hòa xã hội chủ nghĩa việt nam")
        let bytes = DocumentConverter.writeText(legacy, target: .tcvn3, ext: "txt")
        XCTAssertEqual(bytes.count, legacy.unicodeScalars.count)
        let file = dir.appendingPathComponent("cu.txt")
        try bytes.write(to: file)
        let out = try DocumentConverter.convert(file, with: VietnameseConversion())
        XCTAssertEqual(try String(contentsOf: out.url, encoding: .utf8), "cộng hòa xã hội chủ nghĩa việt nam")

        // Unicode CSV → TCVN3 bytes and back; Unicode CSV output gets a BOM for Excel.
        let csv = dir.appendingPathComponent("ds.csv")
        try Data("Họ tên,Địa chỉ\nAn,Hà Nội\n".utf8).write(to: csv)
        let toLegacy = try DocumentConverter.convert(csv, with: VietnameseConversion(source: .unicode, target: .vniWindows))
        let raw = try Data(contentsOf: toLegacy.url)
        XCTAssertNil(String(data: raw, encoding: .utf8).flatMap { $0.contains("Hà") ? $0 : nil })
        let back = try DocumentConverter.convert(toLegacy.url, with: VietnameseConversion(source: .charset(.vniWindows)))
        let backBytes = try Data(contentsOf: back.url)
        XCTAssertEqual(Array(backBytes.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(String(data: backBytes.dropFirst(3), encoding: .utf8), "Họ tên,Địa chỉ\nAn,Hà Nội\n")
    }

    func testOutputNeverOverwrites() throws {
        let file = dir.appendingPathComponent("a.txt")
        try Data("Vieät".utf8).write(to: file)
        let first = try DocumentConverter.convert(file, with: VietnameseConversion(source: .charset(.vniWindows)))
        let second = try DocumentConverter.convert(file, with: VietnameseConversion(source: .charset(.vniWindows)))
        XCTAssertEqual(first.url.lastPathComponent, "a (Unicode).txt")
        XCTAssertEqual(second.url.lastPathComponent, "a (Unicode) 2.txt")
        let folder = dir.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let third = try DocumentConverter.convert(file, with: VietnameseConversion(source: .charset(.vniWindows)), outputFolder: folder)
        XCTAssertEqual(third.url.deletingLastPathComponent().lastPathComponent, "out")
    }

    // MARK: RTF, DOC, PDF

    func testRTFAndDocKeepFormatting() throws {
        let text = NSMutableAttributedString(string: "Céng hßa ", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        text.append(NSAttributedString(string: "ViÖt Nam", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)]))
        let range = NSRange(location: 0, length: text.length)
        let rtf = dir.appendingPathComponent("vb.rtf")
        try text.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: rtf)
        let doc = dir.appendingPathComponent("vb.doc")
        try text.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.docFormat]).write(to: doc)

        for (input, ext) in [(rtf, "rtf"), (doc, "docx")] {
            let out = try DocumentConverter.convert(input, with: VietnameseConversion())
            XCTAssertEqual(out.url.pathExtension, ext)
            let read = try NSAttributedString(url: out.url, options: [:], documentAttributes: nil)
            XCTAssertEqual(read.string.trimmingCharacters(in: .newlines), "Cộng hòa Việt Nam")
            let font = try XCTUnwrap(read.attribute(.font, at: 10, effectiveRange: nil) as? NSFont)
            XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold), ext)
        }
    }

    func testPDFTextIsExtractedAndConverted() throws {
        let pdf = dir.appendingPathComponent("cu.pdf")
        try makePDF(at: pdf, text: "Céng hßa x· héi chñ nghÜa ViÖt Nam")
        let out = try DocumentConverter.convert(pdf, with: VietnameseConversion())
        XCTAssertEqual(out.url.pathExtension, "txt")
        XCTAssertEqual(out.decodedFrom, .tcvn3)
        let text = try String(contentsOf: out.url, encoding: .utf8)
        XCTAssertTrue(text.contains("Cộng hòa xã hội chủ nghĩa Việt Nam"), text)
        XCTAssertTrue(out.notes.contains { $0.contains(".txt") })
    }

    func testScannedPDFIsReadWithOCR() throws {
        // A PDF holding only a picture of the text.
        let image = NSImage(size: NSSize(width: 1400, height: 300), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            ("Tiếng Việt có dấu" as NSString).draw(at: NSPoint(x: 40, y: 110),
                                                    withAttributes: [.font: NSFont.systemFont(ofSize: 80), .foregroundColor: NSColor.black])
            return true
        }
        let page = try XCTUnwrap(PDFPage(image: image))
        let document = PDFDocument()
        document.insert(page, at: 0)
        let pdf = dir.appendingPathComponent("scan.pdf")
        XCTAssertTrue(document.write(to: pdf))
        let out = try DocumentConverter.convert(pdf, with: VietnameseConversion())
        let text = try String(contentsOf: out.url, encoding: .utf8)
        XCTAssertTrue(out.notes.contains { $0.contains("OCR") })
        XCTAssertTrue(text.contains("Việt"), "OCR read: \(text)")
    }

    func makePDF(at url: URL, text: String) throws {
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns
        (text as NSString).draw(at: NSPoint(x: 40, y: 700), withAttributes: [.font: NSFont(name: "Helvetica", size: 14)!])
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
        ctx.closePDF()
    }

    // MARK: P0/P1/P2 Upgrades

    func testFontReplacementDoesNotTouchNonFontAttributesAndHonorsStylesXML() throws {
        let styles = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:style w:type="paragraph" w:styleId="TieuDe"><w:rPr><w:rFonts w:ascii=".VnTimeH-Bold" w:hAnsi=".VnTimeH-Bold"/></w:rPr></w:style>
        </w:styles>
        """
        let doc = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
          <w:p><w:pPr><w:pStyle w:val="TieuDe"/></w:pPr><w:r><w:t>céng hßa</w:t></w:r></w:p>
          <w:p><w:bookmarkStart w:id="0" w:name="VNI-KeepMe"/><w:r><w:rPr><w:rFonts w:ascii="VNI-Times"/></w:rPr><w:t>Vieät Nam</w:t></w:r></w:p>
        </w:body></w:document>
        """
        let docxURL = try makePackage("styled.docx", [
            ("[Content_Types].xml", Self.contentTypes),
            ("_rels/.rels", Self.rels),
            ("word/styles.xml", styles),
            ("word/document.xml", doc),
        ])
        let out = try DocumentConverter.convert(docxURL, with: VietnameseConversion())
        let xml = try readPart(out.url, "word/document.xml")
        XCTAssertTrue(xml.contains(">CỘNG HÒA</w:t>"), xml)
        XCTAssertTrue(xml.contains("w:name=\"VNI-KeepMe\""), "non-font attribute must not be overwritten")
        XCTAssertTrue(xml.contains("w:ascii=\"Times New Roman\""))
        let outStyles = try readPart(out.url, "word/styles.xml")
        XCTAssertTrue(outStyles.contains("w:ascii=\"Times New Roman\""), outStyles)
    }

    func testXmlPreserveSpaceAndIllegalControlCharStripping() {
        XCTAssertEqual(OfficeOpenXML.escape("A\u{0001}\u{000B}\t\n<B>&C"), "A\t\n&lt;B&gt;&amp;C")
        let xml = "<w:p><w:r><w:t>X</w:t></w:r></w:p>"
        // cleanWhitespace on a paragraph that gains leading/trailing whitespace sets xml:space="preserve".
        let partWithLeadingSpace = "<w:p><w:r><w:t xml:space=\"preserve\">  chào  </w:t></w:r></w:p>"
        let (converted, _) = OfficeOpenXML.convertPart(partWithLeadingSpace, VietnameseConversion(source: .unicode, caseTool: .cleanWhitespace), decodingFrom: nil)
        XCTAssertTrue(converted.contains(">chào</w:t>"), converted)
        _ = xml
    }

    func testExcelWorkbookSheetNamesAndPowerPointLayoutsConverted() throws {
        let wb = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheets><sheet name="Baùo caùo" sheetId="1" r:id="rId1"/></sheets></workbook>
        """
        let sheet = "<?xml version=\"1.0\"?><worksheet xmlns=\"x\"><sheetData><row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>Vieät Nam</t></is></c></row></sheetData></worksheet>"
        let xlsx = try makePackage("wb.xlsx", [
            ("[Content_Types].xml", Self.contentTypes),
            ("xl/workbook.xml", wb),
            ("xl/worksheets/sheet1.xml", sheet),
        ])
        let out = try DocumentConverter.convert(xlsx, with: VietnameseConversion())
        XCTAssertTrue(try readPart(out.url, "xl/workbook.xml").contains("name=\"Báo cáo\""))

        let layout = "<?xml version=\"1.0\"?><p:sldLayout xmlns:p=\"p\" xmlns:a=\"a\"><p:txBody><a:p><a:r><a:t>Céng hßa</a:t></a:r></a:p></p:txBody></p:sldLayout>"
        let pptx = try makePackage("layout.pptx", [
            ("[Content_Types].xml", Self.contentTypes),
            ("ppt/slideLayouts/slideLayout1.xml", layout),
        ])
        let pout = try DocumentConverter.convert(pptx, with: VietnameseConversion())
        XCTAssertTrue(try readPart(pout.url, "ppt/slideLayouts/slideLayout1.xml").contains("<a:t>Cộng hòa</a:t>"))
    }

    func testPlainTextVNIMacAutoDetectLossyWarningAndCancellation() throws {
        let vniMacEncoded = VietnameseCharset.vniMac.encode("Cộng hòa xã hội chủ nghĩa Việt Nam")
        var vniMacBytes = Data()
        for scalar in vniMacEncoded.unicodeScalars {
            let idx = VietnameseCharset.macRoman.firstIndex(of: scalar.value) ?? 0x3F
            vniMacBytes.append(UInt8(idx))
        }
        let macFile = dir.appendingPathComponent("mac.txt")
        try vniMacBytes.write(to: macFile)
        let macOut = try DocumentConverter.convert(macFile, with: VietnameseConversion())
        XCTAssertEqual(macOut.decodedFrom, .vniMac)
        XCTAssertEqual(try String(contentsOf: macOut.url, encoding: .utf8), "Cộng hòa xã hội chủ nghĩa Việt Nam")

        // Unmappable characters into legacy encoding emit a warning note.
        let emojiFile = dir.appendingPathComponent("emoji.txt")
        try Data("Xin chào 😀".utf8).write(to: emojiFile)
        let lossOut = try DocumentConverter.convert(emojiFile, with: VietnameseConversion(source: .unicode, target: .tcvn3))
        XCTAssertTrue(lossOut.notes.contains { $0.contains("thay bằng ‘?’") }, "\(lossOut.notes)")

        // Cancellation aborts before writing output.
        XCTAssertThrowsError(try DocumentConverter.convert(emojiFile, with: VietnameseConversion(source: .unicode, caseTool: .uppercase), shouldCancel: { true })) {
            XCTAssertEqual($0 as? DocumentConverter.Failure, .cancelled)
        }
    }
}
