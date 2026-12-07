import AppKit
import XCTest
@testable import LeanKeysKit

final class VietnameseTextToolkitTests: XCTestCase {
    typealias T = VietnameseTextToolkit

    /// All 134 Vietnamese letters with a diacritic, plus đ/Đ, from UniKey's table.
    static let vietnameseLetters: [String] = VietnameseCharsetTables.unicode
        .filter { $0 > 0x7F }
        .compactMap { Unicode.Scalar($0).map { String(Character($0)) } }

    static let sample = "Cộng hòa xã hội chủ nghĩa Việt Nam - Độc lập, Tự do, Hạnh phúc. Đắk Lắk, Quảng Ngãi, Thừa Thiên Huế."

    // MARK: Case tools

    func testStripDiacriticsAndCaseTransforms() {
        XCTAssertEqual(T.stripDiacritics("Đắk Lắk - Tiếng Việt 2026"), "Dak Lak - Tieng Viet 2026")
        XCTAssertEqual(T.stripDiacritics("Thừa Thiên Huế, Ngũ Hành Sơn"), "Thua Thien Hue, Ngu Hanh Son")
        XCTAssertEqual(T.transform("tiếng Việt", action: .uppercase), "TIẾNG VIỆT")
        XCTAssertEqual(T.transform("TIẾNG VIỆT", action: .lowercase), "tiếng việt")
        XCTAssertEqual(T.sentenceCase("chào bạn. hôm nay thế nào?"), "Chào bạn. Hôm nay thế nào?")
        XCTAssertEqual(T.titleCase("nguyễn văn an"), "Nguyễn Văn An")
    }

    func testStripDiacriticsHandlesDecomposedInputAndEveryLetter() {
        let nfd = "Tiếng Việt".decomposedStringWithCanonicalMapping
        XCTAssertEqual(T.stripDiacritics(nfd), "Tieng Viet")
        for letter in Self.vietnameseLetters {
            let stripped = T.stripDiacritics(letter)
            XCTAssertTrue(stripped.allSatisfy(\.isASCII), "\(letter) -> \(stripped)")
        }
    }

    func testSentenceCaseLineEndingsEllipsisAndQuotes() {
        XCTAssertEqual(T.sentenceCase("một dòng\r\nhai dòng"), "Một dòng\r\nHai dòng")
        XCTAssertEqual(T.sentenceCase("chờ chút… rồi đi"), "Chờ chút… Rồi đi")
        XCTAssertEqual(T.sentenceCase("anh nói: \"đi thôi.\" «được» nhé"), "Anh nói: \"đi thôi.\" «Được» nhé")
        XCTAssertEqual(T.sentenceCase("HÀ NỘI MÙA THU. TRỜI ĐẸP"), "Hà nội mùa thu. Trời đẹp")
        XCTAssertEqual(T.sentenceCase("2026 là năm mới"), "2026 là năm mới")
    }

    func testTitleCaseKeepsApostropheWords() {
        XCTAssertEqual(T.titleCase("it's o'clock ở hà nội"), "It's O'clock Ở Hà Nội")
        XCTAssertEqual(T.titleCase("NGUYỄN-THỊ MINH KHAI"), "Nguyễn-Thị Minh Khai")
    }

    // MARK: Every encoding round-trips every letter

    func testEveryCharsetRoundTripsEveryVietnameseLetter() {
        // UniKey's tables: TCVN3 and Vietware F have no capital toned letters (lowercase codes are used), and
        // VPS, VISCII and BK HCM 1 share a few codes. Those come back lowercase or as the letter sharing the code.
        let lossy: Set<VietnameseCharset> = [.tcvn3, .vietwareF, .vps, .viscii, .bkhcm1]
        for charset in VietnameseCharset.allCases {
            var lost: [String] = []
            for bare in Self.vietnameseLetters {
                // VIQR reads "?" or "." closing the text as punctuation, so test letters inside a word.
                let letter = charset == .viqr ? bare + "n" : bare
                let encoded = charset.encode(letter)
                let back = charset.decode(encoded)
                if back == letter { continue }
                if lossy.contains(charset), bare.uppercased() == bare { lost.append(letter); continue }
                XCTFail("\(charset): \(letter) -> \(encoded.unicodeScalars.map { String($0.value, radix: 16) }) -> \(back)")
            }
            if !lossy.contains(charset) { XCTAssertTrue(lost.isEmpty) }
        }
        // Whole sentences round-trip through every lossless encoding.
        for charset in VietnameseCharset.allCases where !lossy.contains(charset) {
            XCTAssertEqual(charset.decode(charset.encode(Self.sample)), Self.sample, "\(charset)")
        }
    }

    func testTCVN3UppercaseUsesLowercaseCodesLikeUniKey() {
        // "ÉP" used to pass through, and "É" (0xC9) is TCVN3's "ẫ".
        let encoded = T.unicodeToTCVN3("ÉP ĐẤT")
        XCTAssertFalse(encoded.contains("É"))
        XCTAssertEqual(T.tcvn3ToUnicode(encoded), "éP ĐấT")
        let caps = "CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM"
        XCTAssertEqual(T.tcvn3ToUnicode(T.unicodeToTCVN3(caps)).uppercased(), caps)
        XCTAssertEqual(T.tcvn3ToUnicode(T.unicodeToTCVN3(Self.sample.lowercased())), Self.sample.lowercased())
    }

    // MARK: Real legacy text

    func testDecodesRealLegacySamples() {
        XCTAssertEqual(T.tcvn3ToUnicode("Céng hßa x· héi chñ nghÜa ViÖt Nam"), "Cộng hòa xã hội chủ nghĩa Việt Nam")
        XCTAssertEqual(T.vniWindowsToUnicode("Coäng hoøa xaõ hoäi chuû nghóa Vieät Nam"), "Cộng hòa xã hội chủ nghĩa Việt Nam")
        XCTAssertEqual(T.vniWindowsToUnicode("ÑAÉK LAÉK"), "ĐẮK LẮK")
        XCTAssertEqual(T.unicodeToVNIWindows("Việt Nam"), "Vieät Nam")
        XCTAssertEqual(VietnameseCharset.utf8Literal.decode("Tiáº¿ng Viá»‡t"), "Tiếng Việt")
        XCTAssertEqual(VietnameseCharset.utf8Literal.encode("Tiếng Việt"), "Tiáº¿ng Viá»‡t")
        XCTAssertEqual(VietnameseCharset.ncrDecimal.decode("Vi&#7879;t &amp; &#x1EA1;"), "Việt &amp; ạ")
        XCTAssertEqual(VietnameseCharset.ncrHex.encode("Việt"), "Vi&#x1EC7;t")
        XCTAssertEqual(VietnameseCharset.cString.decode("Vi\\u1EC7t"), "Việt")
        XCTAssertEqual(VietnameseCharset.unicodeComposite.decode("Tiếng Việt".decomposedStringWithCanonicalMapping), "Tiếng Việt")
        // Unicode tổ hợp keeps hats and horns precomposed and puts only the tone after: ệ = ê + U+0323.
        XCTAssertEqual(Array(VietnameseCharset.unicodeComposite.encode("ệ").unicodeScalars).map(\.value), [0xEA, 0x323])
    }

    func testUTF8RepairKeepsGoodTextAndFixesDoubleMangling() {
        XCTAssertEqual(VietnameseCharset.utf8Literal.decode("Việt Nam café"), "Việt Nam café")
        let twice = VietnameseCharset.utf8Literal.encode(VietnameseCharset.utf8Literal.encode("Việt"))
        XCTAssertEqual(VietnameseCharset.utf8Literal.decode(twice), "Việt")
    }

    func testVIQR() {
        XCTAssertEqual(VIQR.decode("Vie^.t Nam ddi dda^u?"), "Việt Nam đi đâu?")
        XCTAssertEqual(VIQR.decode("Co' ai? Kho^ng."), "Có ai? Không.")
        XCTAssertEqual(VIQR.decode("ca? nha` vui ve? ne^`"), "cả nhà vui vẻ nề")
        XCTAssertEqual(VIQR.decode("xem http://vi.wikipedia.org/wiki/a? nhe'"), "xem http://vi.wikipedia.org/wiki/a? nhé")
        XCTAssertEqual(VIQR.decode("add a\\? ba\\'"), "add a? ba'")
        XCTAssertEqual(VIQR.encode("Việt Nam, đi đâu?"), "Vie^.t Nam, ddi dda^u\\?")
        XCTAssertEqual(VIQR.decode(VIQR.encode("Có ai? Ừ, ở đây.")), "Có ai? Ừ, ở đây.")
    }

    // MARK: Guards and detection

    func testDecodingRefusesTextThatIsAlreadyUnicode() {
        XCTAssertTrue(VietnameseCharset.containsUnicodeVietnamese("Tiếng Việt"))
        XCTAssertFalse(VietnameseCharset.containsUnicodeVietnamese("Céng hßa"))
        let pb = Self.scratchPasteboard()
        pb.setString("Tiếng Việt có dấu", forType: .string)
        XCTAssertEqual(T.applyToClipboard(.toUnicode(from: .tcvn3), pasteboard: pb), .alreadyUnicode)
        XCTAssertEqual(T.applyToClipboard(.toUnicode(from: .vniWindows), pasteboard: pb), .alreadyUnicode)
        XCTAssertEqual(T.applyToClipboard(.toUnicode(from: nil), pasteboard: pb), .alreadyUnicode)
        XCTAssertEqual(pb.string(forType: .string), "Tiếng Việt có dấu")
    }

    func testAutoDetectPicksTheRightEncoding() {
        let cases: [(String, VietnameseCharset)] = [
            (VietnameseCharset.tcvn3.encode(Self.sample.lowercased()), .tcvn3),
            (VietnameseCharset.vniWindows.encode(Self.sample), .vniWindows),
            (VietnameseCharset.utf8Literal.encode(Self.sample), .utf8Literal),
            (VietnameseCharset.ncrDecimal.encode(Self.sample), .ncrDecimal),
            (VietnameseCharset.cString.encode(Self.sample), .cString),
            (Self.sample.decomposedStringWithCanonicalMapping, .unicodeComposite),
            (VietnameseCharset.viqr.encode(Self.sample), .viqr),
            (VietnameseCharset.viscii.encode(Self.sample.lowercased()), .viscii),
        ]
        for (input, expected) in cases {
            let guess = VietnameseCharsetDetector.detect(input)
            XCTAssertEqual(guess?.charset, expected, "input: \(input)")
            XCTAssertEqual(guess?.text.lowercased(), Self.sample.lowercased(), "\(expected)")
        }
        // Short real-world snippets.
        let short: [(String, VietnameseCharset, String)] = [
            ("ViÖt Nam", .tcvn3, "Việt Nam"),
            ("Tr\u{AD}êng häc", .tcvn3, "Trường học"),
            ("Vieät Nam", .vniWindows, "Việt Nam"),
            ("Tröôøng hoïc", .vniWindows, "Trường học"),
            ("Viá»‡t Nam", .utf8Literal, "Việt Nam"),
            ("Ä\u{90}á»“ng Ã½", .utf8Literal, "Đồng ý"),
            ("Report: TiÕng ViÖt v\u{B5} English", .tcvn3, "Report: Tiếng Việt và English"),
        ]
        for (input, expected, text) in short {
            let guess = VietnameseCharsetDetector.detect(input)
            XCTAssertEqual(guess?.charset, expected, input)
            XCTAssertEqual(guess?.text, text, input)
        }
        XCTAssertNil(VietnameseCharsetDetector.detect("Hello world, how are you?"))
        XCTAssertNil(VietnameseCharsetDetector.detect("Café crème brûlée à la française"))
        XCTAssertNil(VietnameseCharsetDetector.detect(Self.sample))
    }

    func testSyllableChecker() {
        for word in ["Cộng", "hòa", "nghĩa", "Việt", "khuyến", "người", "gì", "quả", "xoong", "oai", "giường"] {
            XCTAssertTrue(VietnameseSyllable.isValid(word), word)
        }
        for word in ["hoứa", "hoọi", "hßa", "ViÖt", "xyz", "cáà"] {
            XCTAssertFalse(VietnameseSyllable.isValid(word), word)
        }
    }

    // MARK: Clipboard

    static func scratchPasteboard() -> NSPasteboard {
        let pb = NSPasteboard(name: NSPasteboard.Name("LeanKeysTests.\(UUID().uuidString)"))
        pb.clearContents()
        return pb
    }

    func testClipboardOutcomesAndUndo() {
        let pb = Self.scratchPasteboard()
        defer { pb.releaseGlobally() }
        XCTAssertEqual(T.applyToClipboard(.uppercase, pasteboard: pb), .emptyClipboard)
        XCTAssertEqual(T.undoLastClipboardChange(pasteboard: pb), .nothingToUndo)

        pb.setString("Céng hßa", forType: .string)
        let outcome = T.applyToClipboard(.toUnicode(from: nil), pasteboard: pb)
        XCTAssertEqual(outcome, .done("Nhận ra TCVN3, đã chuyển sang Unicode"))
        XCTAssertEqual(pb.string(forType: .string), "Cộng hòa")
        XCTAssertTrue(T.canUndo(pasteboard: pb))
        XCTAssertEqual(T.undoLastClipboardChange(pasteboard: pb), .undone)
        XCTAssertEqual(pb.string(forType: .string), "Céng hßa")
        XCTAssertFalse(T.canUndo(pasteboard: pb))

        pb.clearContents()
        pb.setString("abc", forType: .string)
        XCTAssertEqual(T.applyToClipboard(.lowercase, pasteboard: pb), .unchanged)

        // Copying something else after a run makes undo a no-op instead of overwriting the new copy.
        XCTAssertNotEqual(T.applyToClipboard(.uppercase, pasteboard: pb), .unchanged)
        pb.clearContents()
        pb.setString("mới copy", forType: .string)
        XCTAssertEqual(T.undoLastClipboardChange(pasteboard: pb), .nothingToUndo)
        XCTAssertEqual(pb.string(forType: .string), "mới copy")

        pb.clearContents()
        pb.setString("Hello world", forType: .string)
        XCTAssertEqual(T.applyToClipboard(.toUnicode(from: nil), pasteboard: pb), .notRecognized)
    }

    func testRichTextKeepsFormatting() throws {
        let pb = Self.scratchPasteboard()
        defer { pb.releaseGlobally() }
        let bold = NSFont.boldSystemFont(ofSize: 13)
        let regular = NSFont.systemFont(ofSize: 13)
        let source = NSMutableAttributedString(string: "chào ", attributes: [.font: regular])
        source.append(NSAttributedString(string: "việt nam", attributes: [.font: bold]))
        let rtf = try XCTUnwrap(source.rtf(from: NSRange(location: 0, length: source.length), documentAttributes: [:]))
        pb.setData(rtf, forType: .rtf)
        pb.setString(source.string, forType: .string)

        XCTAssertTrue(T.applyToClipboard(.titleCase, pasteboard: pb).succeeded)
        XCTAssertEqual(pb.string(forType: .string), "Chào Việt Nam")
        let out = try XCTUnwrap(pb.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) })
        XCTAssertEqual(out.string, "Chào Việt Nam")
        let font = try XCTUnwrap(out.attribute(.font, at: 6, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
        let first = try XCTUnwrap(out.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertFalse(first.fontDescriptor.symbolicTraits.contains(.bold))

        // Encoding conversions keep runs too.
        XCTAssertTrue(T.applyToClipboard(.fromUnicode(to: .vniWindows), pasteboard: pb).succeeded)
        XCTAssertEqual(pb.string(forType: .string), "Chaøo Vieät Nam")
        XCTAssertTrue(T.applyToClipboard(.toUnicode(from: .vniWindows), pasteboard: pb).succeeded)
        XCTAssertEqual(pb.string(forType: .string), "Chào Việt Nam")
    }

    func testRichTextUsedWhenAppsDifferOnLineEndings() throws {
        // Word/TextEdit often give RTF ending in a line break and CRLF plain text; formatting must still survive.
        let pb = Self.scratchPasteboard()
        defer { pb.releaseGlobally() }
        let italic = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 13), toHaveTrait: .italicFontMask)
        let source = NSMutableAttributedString(string: "ViÖt Nam\nhai\n", attributes: [.font: italic])
        let rtf = try XCTUnwrap(source.rtf(from: NSRange(location: 0, length: source.length), documentAttributes: [:]))
        pb.setData(rtf, forType: .rtf)
        pb.setString("ViÖt Nam\r\nhai", forType: .string)

        XCTAssertTrue(T.applyToClipboard(.toUnicode(from: .tcvn3), pasteboard: pb).succeeded)
        let out = try XCTUnwrap(pb.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) })
        XCTAssertEqual(out.string, "Việt Nam\nhai\n")
        let font = try XCTUnwrap(out.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertEqual(T.undoLastClipboardChange(pasteboard: pb), .undone)
        XCTAssertEqual(pb.string(forType: .string), "ViÖt Nam\r\nhai")
        XCTAssertNotNil(pb.data(forType: .rtf))
    }

    func testLargeClipboardStaysFast() {
        // About 1 MB of TCVN3 text: auto-detect tries every encoding, so keep an eye on the cost.
        let line = VietnameseCharset.tcvn3.encode(Self.sample.lowercased()) + "\n"
        let big = String(repeating: line, count: max(1, 1_000_000 / line.utf8.count))
        let pb = Self.scratchPasteboard()
        defer { pb.releaseGlobally() }
        pb.setString(big, forType: .string)
        let start = Date()
        XCTAssertTrue(T.applyToClipboard(.toUnicode(from: nil), pasteboard: pb).succeeded)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(pb.string(forType: .string), String(repeating: Self.sample.lowercased() + "\n", count: max(1, 1_000_000 / line.utf8.count)))
        print("[text-tools] auto-detect + convert on \(big.utf8.count / 1024) KB took \(Int(elapsed * 1000)) ms")
        XCTAssertLessThan(elapsed, 5, "debug build; release is several times faster")
    }

    // MARK: P0/P1/P2 Upgrades

    func testRichTextPreservesBoldAndItalicAcrossLegacyFontReplacement() throws {
        let pb = Self.scratchPasteboard()
        defer { pb.releaseGlobally() }
        let timesBold = NSFont(name: "Times New Roman Bold", size: 13) ?? NSFont.boldSystemFont(ofSize: 13)
        let timesItalic = NSFontManager.shared.convert(
            NSFont(name: "Times New Roman", size: 13) ?? NSFont.systemFont(ofSize: 13),
            toHaveTrait: .italicFontMask
        )
        // Simulate RTF runs whose legacy font names contain Bold / Italic / all-caps H suffixes.
        let src = NSMutableAttributedString(string: "Céng ", attributes: [.font: timesBold])
        src.append(NSAttributedString(string: "hßa", attributes: [.font: timesItalic]))
        let rtf = try XCTUnwrap(src.rtf(from: NSRange(location: 0, length: src.length), documentAttributes: [:]))
        pb.setData(rtf, forType: .rtf)
        pb.setString(src.string, forType: .string)

        XCTAssertTrue(T.applyToClipboard(.toUnicode(from: .tcvn3), pasteboard: pb).succeeded)
        let out = try XCTUnwrap(pb.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) })
        XCTAssertEqual(out.string, "Cộng hòa")

        let replacedBold = ClipboardTextTool.unicodeFont(replacing: ".VnTime-Bold", size: 13)
        XCTAssertTrue(replacedBold.fontDescriptor.symbolicTraits.contains(.bold))
        let replacedItalic = ClipboardTextTool.unicodeFont(replacing: "VNI-Times-Italic", size: 13)
        XCTAssertTrue(replacedItalic.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertTrue(ClipboardTextTool.isTCVN3AllCapsFontName(".VnTimeH-Bold"))
        XCTAssertTrue(ClipboardTextTool.isTCVN3AllCapsFontName(".vntimeh"))
        XCTAssertFalse(ClipboardTextTool.isTCVN3AllCapsFontName(".VnTime-Bold"))
    }

    func testClipboardRTFJoinsVNISplitAcrossRuns() throws {
        let pb = Self.scratchPasteboard()
        defer { pb.releaseGlobally() }
        let regular = NSFont.systemFont(ofSize: 13)
        let bold = NSFont.boldSystemFont(ofSize: 13)
        let src = NSMutableAttributedString(string: "Vie", attributes: [.font: regular])
        src.append(NSAttributedString(string: "ät Nam", attributes: [.font: bold]))
        let rtf = try XCTUnwrap(src.rtf(from: NSRange(location: 0, length: src.length), documentAttributes: [:]))
        pb.setData(rtf, forType: .rtf)
        pb.setString(src.string, forType: .string)

        XCTAssertTrue(T.applyToClipboard(.toUnicode(from: .vniWindows), pasteboard: pb).succeeded)
        XCTAssertEqual(pb.string(forType: .string), "Việt Nam")
        let out = try XCTUnwrap(pb.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) })
        XCTAssertEqual(out.string, "Việt Nam")
    }

    func testClipboardProtectsLatin1OnlyVietnameseAndConvertsMixedParagraphs() {
        let pb = Self.scratchPasteboard()
        defer { pb.releaseGlobally() }
        // Only Latin-1 accented vowels (no ă/đ/ơ/ư/1EA0..1EF9) must still be recognized as Unicode Vietnamese.
        pb.setString("Cà phê nóng quá", forType: .string)
        XCTAssertEqual(T.applyToClipboard(.toUnicode(from: .tcvn3), pasteboard: pb), .alreadyUnicode)
        XCTAssertEqual(pb.string(forType: .string), "Cà phê nóng quá")

        // Mixed Unicode paragraph + TCVN3 paragraph: converts only the TCVN3 paragraph.
        pb.clearContents()
        pb.setString("Báo cáo tháng\nCéng hßa x· héi", forType: .string)
        XCTAssertTrue(T.applyToClipboard(.toUnicode(from: .tcvn3), pasteboard: pb).succeeded)
        XCTAssertEqual(pb.string(forType: .string), "Báo cáo tháng\nCộng hòa xã hội")
    }

    func testSentenceCaseAndTitleCasePreserveURLsEmailsDomainsAndAbbreviations() {
        let input = "xem HTTPS://Example.Com/Path và an@Gmail.Com trên example.com hoặc file.txt, v.v. rồi ghi chú"
        XCTAssertEqual(
            T.sentenceCase(input),
            "Xem HTTPS://Example.Com/Path và an@Gmail.Com trên example.com hoặc file.txt, v.v. rồi ghi chú"
        )
        XCTAssertEqual(
            T.titleCase("mở https://github.com/anlvdt gửi an@gmail.com ngay"),
            "Mở https://github.com/anlvdt Gửi an@gmail.com Ngay"
        )
    }

    func testNormalizeToneModernAndOldRules() {
        let sample = "hòa bình, khỏe mạnh, thúy kiều, quý giá, toán học, của cải, qúa, gía"
        XCTAssertEqual(
            T.normalizeTone(sample, modern: true),
            "hoà bình, khoẻ mạnh, thuý kiều, quý giá, toán học, của cải, quá, giá"
        )
        XCTAssertEqual(
            T.normalizeTone("hoà bình, khoẻ mạnh, thuý kiều, quý giá, toán học", modern: false),
            "hòa bình, khỏe mạnh, thúy kiều, quý giá, toán học"
        )
        // NFD input is normalized to NFC as well.
        let nfd = "hoà".decomposedStringWithCanonicalMapping
        XCTAssertEqual(Array(T.normalizeTone(nfd, modern: true).unicodeScalars), Array("hoà".unicodeScalars))
    }

    func testCleanWhitespaceUnwrapsSoftLinesAndPreservesParagraphsAndLists() {
        let raw = "  Đây  là   dòng một  \n  bị   ngắt   dòng .\n\n-   Mục   một\n* Mục hai  \n\n\nXem https://a.b/c   nhé ! "
        XCTAssertEqual(
            T.cleanWhitespace(raw),
            "Đây là dòng một bị ngắt dòng.\n\n- Mục một\n* Mục hai\n\nXem https://a.b/c nhé!"
        )
    }

    func testSyllableCodaConstraintsRejectInvalidForms() {
        XCTAssertFalse(VietnameseSyllable.isValid("bă"))
        XCTAssertFalse(VietnameseSyllable.isValid("aing"))
        XCTAssertTrue(VietnameseSyllable.isValid("băn"))
        XCTAssertTrue(VietnameseSyllable.isValid("người"))
    }
}
