@testable import LeanKeysKit
import XCTest

final class LayoutKeyMapperTests: XCTestCase {
    func testUSQWERTYFastPathBypass() {
        let mapper = LayoutKeyMapper()
        for id in ["com.apple.keylayout.US", "com.apple.keylayout.ABC", "com.apple.keylayout.British"] {
            mapper.configure(inputSourceID: id, table: [0x0C: 0x00]) // table ignored for US QWERTY IDs
            XCTAssertTrue(mapper.isUSQWERTY, id)
            XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x0C, logicalCharacter: "a"), 0x0C, id)
        }
    }

    func testAZERTYLayoutMapping() {
        // French AZERTY swaps Q↔A, W↔Z, and puts M on physical ';' (0x29).
        let azertyChars: [UInt16: Character] = [
            0x0C: "a", // physical Q → 'a'
            0x0D: "z", // physical W → 'z'
            0x00: "q", // physical A → 'q'
            0x06: "w", // physical Z → 'w'
            0x29: "m", // physical ; → 'm'
            0x0E: "e", // unchanged
        ]
        let table = LayoutKeyMapper.buildTable { azertyChars[$0] }
        let mapper = LayoutKeyMapper()
        mapper.configure(inputSourceID: "com.apple.keylayout.French", table: table)

        XCTAssertFalse(mapper.isUSQWERTY)
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x0C), 0x00) // 'a'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x0D), 0x06) // 'z'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x00), 0x0C) // 'q'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x06), 0x0D) // 'w'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x29), 0x2E) // 'm'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x0E), 0x0E) // 'e' unchanged
    }

    func testQWERTZLayoutMapping() {
        // German QWERTZ swaps Y (0x10) and Z (0x06).
        let qwertzChars: [UInt16: Character] = [
            0x10: "z",
            0x06: "y",
            0x00: "a",
        ]
        let table = LayoutKeyMapper.buildTable { qwertzChars[$0] }
        let mapper = LayoutKeyMapper()
        mapper.configure(inputSourceID: "com.apple.keylayout.German", table: table)

        XCTAssertFalse(mapper.isUSQWERTY)
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x10), 0x06) // physical Y → ANSI Z
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x06), 0x10) // physical Z → ANSI Y
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x00), 0x00)
    }

    func testDvorakAndColemakMappings() {
        // Dvorak: physical 's' (0x01) → 'o', physical 'd' (0x02) → 'e', physical 'f' (0x03) → 'u'.
        let dvorakChars: [UInt16: Character] = [0x01: "o", 0x02: "e", 0x03: "u"]
        let mapper = LayoutKeyMapper()
        mapper.configure(inputSourceID: "com.apple.keylayout.Dvorak", table: LayoutKeyMapper.buildTable { dvorakChars[$0] })
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x01), 0x1F) // 'o'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x02), 0x0E) // 'e'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x03), 0x20) // 'u'

        // Colemak: physical 'e' (0x0E) → 'f', physical 'r' (0x0F) → 'p', physical 't' (0x11) → 'g'.
        let colemakChars: [UInt16: Character] = [0x0E: "f", 0x0F: "p", 0x11: "g"]
        mapper.configure(inputSourceID: "com.apple.keylayout.Colemak", table: LayoutKeyMapper.buildTable { colemakChars[$0] })
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x0E), 0x03) // 'f'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x0F), 0x23) // 'p'
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x11), 0x05) // 'g'
    }

    func testLogicalCharacterFallbackAndNonASCIIHandling() {
        let mapper = LayoutKeyMapper()
        mapper.configure(inputSourceID: "com.custom.layout", table: [0x0C: 0x00])
        // Key not in table falls back to logicalCharacter when ASCII letter.
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x1F, logicalCharacter: "S"), 0x01)
        // Non-ASCII character leaves physical keycode untouched.
        XCTAssertEqual(mapper.translateToUSANSI(keyCode: 0x27, logicalCharacter: "é"), 0x27)
        XCTAssertNil(LayoutKeyMapper.ansiKeyCode(forLogicalCharacter: "é"))
    }

    func testNonQWERTYPunctuationOnLetterPositionsIsRemapped() {
        // AZERTY: physical 'm' (0x2E) produces ','; physical ';' (0x29) produces 'm'.
        let azertyTable = LayoutKeyMapper.buildTable { [0x2E: ",", 0x29: "m"][$0] }
        let azerty = LayoutKeyMapper()
        azerty.configure(inputSourceID: "com.apple.keylayout.French", table: azertyTable)
        XCTAssertEqual(azerty.translateToUSANSI(keyCode: 0x2E), 0x2B, "AZERTY comma maps to ANSI comma, not Telex 'm'")
        XCTAssertEqual(azerty.translateToUSANSI(keyCode: 0x29), 0x2E)

        // Dvorak: physical 'q' (0x0C) → "'", 'w' (0x0D) → ',', 'e' (0x0E) → '.', '.' (0x2F) → 'v'.
        let dvorakTable = LayoutKeyMapper.buildTable { [0x0C: "'", 0x0D: ",", 0x0E: ".", 0x2F: "v"][$0] }
        let dvorak = LayoutKeyMapper()
        dvorak.configure(inputSourceID: "com.apple.keylayout.Dvorak", table: dvorakTable)
        XCTAssertEqual(dvorak.translateToUSANSI(keyCode: 0x0D), 0x2B, "Dvorak comma must not fire Telex 'w'")
        XCTAssertEqual(dvorak.translateToUSANSI(keyCode: 0x0E), 0x2F, "Dvorak period must not fire Telex 'e'")
        XCTAssertEqual(dvorak.translateToUSANSI(keyCode: 0x0C), 0x27, "Dvorak apostrophe maps to ANSI quote")
        XCTAssertEqual(dvorak.physicalKeyCode(forLogicalASCII: "v"), 0x2F, "Cmd+V on Dvorak uses physical '.' key")

        let us = LayoutKeyMapper()
        XCTAssertEqual(us.physicalKeyCode(forLogicalASCII: "v"), 0x09)
    }
}
