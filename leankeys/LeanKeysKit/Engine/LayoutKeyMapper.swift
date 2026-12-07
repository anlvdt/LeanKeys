import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Translates physical virtual keycodes on non-US-QWERTY Latin layouts (AZERTY, QWERTZ, Dvorak, Colemak, etc.)
/// into the US ANSI virtual keycodes expected by Vikey and GoNhanh.
///
/// Performance:
/// - On standard US/ABC QWERTY layouts, `isUSQWERTY` is `true` and `translateToUSANSI` returns `keyCode` immediately
///   in O(1) with zero syscalls and zero allocations.
/// - On non-US Latin layouts, a physical→US-ANSI table is built once via `UCKeyTranslate` when the keyboard input
///   source changes (`InputSourceObserver`), making hot-path translation a single dictionary lookup.
public final class LayoutKeyMapper {
    public static let shared = LayoutKeyMapper()

    /// Input source IDs guaranteed to share the standard US ANSI QWERTY letter/bracket positions.
    public static let usQWERTYInputSourceIDs: Set<String> = [
        "com.apple.keylayout.US",
        "com.apple.keylayout.ABC",
        "com.apple.keylayout.British",
        "com.apple.keylayout.Australian",
        "com.apple.keylayout.Canadian",
        "com.apple.keylayout.Irish",
        "com.apple.keylayout.USInternational-PC",
    ]

    /// Standard US ANSI virtual keycodes for lowercase ASCII letters, digits, and punctuation/brackets.
    public static let ansiKeyCodeByASCII: [Character: UInt16] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
        "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
        "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18,
        "9": 0x19, "7": 0x1A, "-": 0x1B, "8": 0x1C, "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20,
        "[": 0x21, "i": 0x22, "p": 0x23, "l": 0x25, "j": 0x26, "'": 0x27, "k": 0x28, ";": 0x29,
        "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E, ".": 0x2F, "`": 0x32,
    ]

    /// US ANSI physical keycodes that produce letters (`a`-`z`) or Telex brackets (`[`, `]`).
    /// If a non-QWERTY layout places punctuation on any of these physical positions (e.g. Dvorak `'`/` ,`/`.` on Q/W/E,
    /// AZERTY `,` on M), it must be remapped to its US ANSI punctuation keycode so Telex doesn't treat it as a letter/bracket.
    private static let usLetterAndBracketPhysicalKeys: Set<UInt16> = [
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09,
        0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x1E, 0x1F, 0x20,
        0x21, 0x22, 0x23, 0x25, 0x26, 0x28, 0x2D, 0x2E,
    ]

    /// Physical ANSI alphanumeric/punctuation keycodes probed when building a layout table via `UCKeyTranslate`.
    public static let mappablePhysicalKeyCodes: [UInt16] = [
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09,
        0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14,
        0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E,
        0x1F, 0x20, 0x21, 0x22, 0x23, 0x25, 0x26, 0x27, 0x28, 0x29,
        0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F, 0x32,
    ]

    private struct Snapshot {
        var inputSourceID: String
        var isUSQWERTY: Bool
        var physicalToANSI: [UInt16: UInt16]
    }

    private let lock = NSLock()
    private var snapshot = Snapshot(inputSourceID: "com.apple.keylayout.US", isUSQWERTY: true, physicalToANSI: [:])

    public init() {}

    /// Whether the active keyboard layout is US/ABC QWERTY (fast-path bypass).
    public var isUSQWERTY: Bool {
        lock.withLock { snapshot.isUSQWERTY }
    }

    /// Currently tracked input source ID.
    public var currentInputSourceID: String {
        lock.withLock { snapshot.inputSourceID }
    }

    /// Maps an ASCII letter/digit/bracket character to its US ANSI virtual keycode.
    public static func ansiKeyCode(forLogicalCharacter char: Character) -> UInt16? {
        guard let scalar = char.unicodeScalars.first, char.unicodeScalars.count == 1, scalar.isASCII else {
            return nil
        }
        let lower = Character(String(char).lowercased())
        return ansiKeyCodeByASCII[lower]
    }

    /// Builds a physical→US-ANSI keycode table given a function that returns the unshifted character produced by a
    /// physical virtual keycode on the target layout (nil for dead keys or non-character keys).
    /// Only entries that differ from US ANSI are stored in the table.
    public static func buildTable(unshiftedCharacter: (UInt16) -> Character?) -> [UInt16: UInt16] {
        var table: [UInt16: UInt16] = [:]
        for physical in mappablePhysicalKeyCodes {
            guard let ch = unshiftedCharacter(physical),
                  let ansi = ansiKeyCode(forLogicalCharacter: ch),
                  ansi != physical else { continue }
            // Remap all ASCII letters (a-z) plus any punctuation sitting on a US letter/bracket key position
            // (so Dvorak W/E → ,/. or AZERTY M → , don't fire Telex w/e/m transforms).
            if (ch.isASCII && ch.isLetter) || usLetterAndBracketPhysicalKeys.contains(physical) {
                table[physical] = ansi
            }
        }
        return table
    }

    /// Replaces the cached layout snapshot directly (useful for unit tests and custom layouts).
    public func configure(inputSourceID: String, table: [UInt16: UInt16]) {
        let isUS = Self.usQWERTYInputSourceIDs.contains(inputSourceID) || table.isEmpty
        lock.withLock {
            snapshot = Snapshot(inputSourceID: inputSourceID, isUSQWERTY: isUS, physicalToANSI: isUS ? [:] : table)
        }
    }

    /// Rebuilds the cached translation table from the active `TISInputSource` using `UCKeyTranslate`.
    /// Call on input source switch (never on the keystroke hot path).
    public func update(inputSource: TISInputSource, id: String) {
        if Self.usQWERTYInputSourceIDs.contains(id) {
            lock.withLock {
                snapshot = Snapshot(inputSourceID: id, isUSQWERTY: true, physicalToANSI: [:])
            }
            return
        }

        guard let layoutDataRef = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            lock.withLock {
                snapshot = Snapshot(inputSourceID: id, isUSQWERTY: true, physicalToANSI: [:])
            }
            return
        }

        let layoutData = Unmanaged<CFData>.fromOpaque(layoutDataRef).takeUnretainedValue() as Data
        let keyboardType = UInt32(LMGetKbdType())

        let table: [UInt16: UInt16] = layoutData.withUnsafeBytes { rawBuffer in
            guard let layoutPtr = rawBuffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
                return [:]
            }
            return Self.buildTable { physical in
                var deadKeyState: UInt32 = 0
                var chars = [UniChar](repeating: 0, count: 4)
                var length = 0
                let status = UCKeyTranslate(
                    layoutPtr,
                    physical,
                    UInt16(kUCKeyActionDown),
                    0, // unshifted logical character
                    keyboardType,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    chars.count,
                    &length,
                    &chars
                )
                guard status == noErr, deadKeyState == 0, length == 1 else { return nil }
                return Unicode.Scalar(chars[0]).map(Character.init)
            }
        }

        configure(inputSourceID: id, table: table)
    }

    /// Translates `keyCode` to the corresponding US ANSI virtual keycode for the active layout.
    /// On US/ABC QWERTY, returns `keyCode` immediately without touching `event`.
    public func translateToUSANSI(keyCode: UInt16, event: CGEvent?) -> UInt16 {
        let snap = lock.withLock { snapshot }
        if snap.isUSQWERTY { return keyCode }
        if let mapped = snap.physicalToANSI[keyCode] {
            return mapped
        }
        // Fallback: inspect event's logical Unicode character if present and ASCII letter (or punctuation on a US letter/bracket key).
        if let event, let ch = Self.logicalASCII(from: event),
           (ch.isLetter || Self.usLetterAndBracketPhysicalKeys.contains(keyCode)),
           let ansi = Self.ansiKeyCode(forLogicalCharacter: ch) {
            return ansi
        }
        return keyCode
    }

    /// Pure overload for testing without constructing a `CGEvent`.
    public func translateToUSANSI(keyCode: UInt16, logicalCharacter: Character? = nil) -> UInt16 {
        let snap = lock.withLock { snapshot }
        if snap.isUSQWERTY { return keyCode }
        if let mapped = snap.physicalToANSI[keyCode] {
            return mapped
        }
        if let ch = logicalCharacter, ch.isASCII,
           (ch.isLetter || Self.usLetterAndBracketPhysicalKeys.contains(keyCode)),
           let ansi = Self.ansiKeyCode(forLogicalCharacter: ch) {
            return ansi
        }
        return keyCode
    }

    /// Returns the physical virtual keycode that produces logical ASCII `char` (e.g. `"v"` for Cmd+V) under the active layout.
    public func physicalKeyCode(forLogicalASCII char: Character) -> UInt16? {
        guard let ansi = Self.ansiKeyCode(forLogicalCharacter: char) else { return nil }
        let snap = lock.withLock { snapshot }
        if snap.isUSQWERTY { return ansi }
        if let physical = snap.physicalToANSI.first(where: { $0.value == ansi })?.key {
            return physical
        }
        return ansi
    }

    private static func logicalASCII(from event: CGEvent) -> Character? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        guard length == 1, let scalar = Unicode.Scalar(chars[0]), scalar.isASCII else { return nil }
        return Character(scalar)
    }
}
