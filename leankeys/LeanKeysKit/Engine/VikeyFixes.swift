import Combine
import Foundation
import VikeyShim

/// The two hand-set switches over Vikey's own fixes, with nothing learned from typing:
/// - "Sửa lỗi bấm đúp phím dấu" (spec 12.1, on by default): ⌫ right after a doubled key gives the Vietnamese word back.
/// - "Từ giữ nguyên": words the user typed in, which Vikey leaves as typed (the shim's fix filter) and turns back into
///   raw keys at the break key (its convert filter).
///
/// The ⌫⌫ learner, learned names, auto-capitalisation and the stray-Enter filter were removed on 2026-12-06 (the
/// "không tự động hoá" guiding principle). Threading: `install()` and the C filters run on the key-handling thread;
/// a filter is one locked dictionary lookup, no I/O.
public final class VikeyFixes: ObservableObject {
    public static let doubleKeyFixKey = "LeanKeys.doubleKeyFix"

    /// The app's instance: pins in `undo-rules.bin`, the switch in `UserDefaults.standard`.
    public static let shared = VikeyFixes(
        pins: PinnedWordBook(store: KeychainEncryptedFileStore(url: storeURL, keychainService: keychainService)),
        defaults: .standard)

    static let keychainService = "io.github.anlvdt.leankeys.undo"
    static var storeURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LeanKeys/undo-rules.bin")
    }

    /// The pinned words as typed, sorted; updated on main.
    @Published public private(set) var pinnedWords: [String]

    @Published public var doubleKeyFix: Bool {
        didSet {
            defaults.set(doubleKeyFix, forKey: Self.doubleKeyFixKey)
            VikeyEngine.setDoubleKeyFix(doubleKeyFix)
        }
    }

    private let pins: PinnedWordBook
    private let defaults: UserDefaults

    /// The instance the C filters ask. Set by `install()`.
    fileprivate static var installed: VikeyFixes?

    init(pins: PinnedWordBook, defaults: UserDefaults) {
        self.pins = pins
        self.defaults = defaults
        pinnedWords = pins.words
        doubleKeyFix = defaults.object(forKey: Self.doubleKeyFixKey) as? Bool ?? true
        pins.onChange = { [weak self] in
            guard let self else { return }
            self.pinnedWords = self.pins.words
        }
    }

    /// Memory-only pins and a throwaway defaults suite: previews, snapshots and tests.
    static func inMemory(pinned: [String] = [], defaults: UserDefaults? = nil) -> VikeyFixes {
        let book = PinnedWordBook(store: nil)
        book.pin(pinned)
        let suite = defaults ?? UserDefaults(suiteName: "LeanKeys.fixes.\(UUID().uuidString)")!
        return VikeyFixes(pins: book, defaults: suite)
    }

    /// Registers the shim's filters (answered by this instance) and applies the double-key switch. Idempotent.
    public func install() {
        Self.installed = self
        lk_vikey_set_fix_filter(pinnedFixFilter)
        lk_vikey_set_convert_filter(pinnedConvertFilter)
        VikeyEngine.setDoubleKeyFix(doubleKeyFix)
    }

    /// Unregisters the filters if this instance holds them. For tests.
    func uninstall() {
        guard Self.installed === self else { return }
        Self.installed = nil
        lk_vikey_set_fix_filter(nil)
        lk_vikey_set_convert_filter(nil)
    }

    /// The fix filter: keep `before` as typed when it is a pinned word.
    func keepsAsTyped(_ before: String) -> Bool {
        before.allSatisfy(\.isASCII) && pins.contains(before)
    }

    /// The convert filter: turn `keys`, shown as `shown`, back into raw keys when they are a pinned word.
    func convertsToRaw(keys: String, shown: String) -> Bool {
        shown.lowercased() != keys && pins.contains(keys)
    }

    /// Pins words, one per entry: how many were added and skipped.
    @discardableResult
    public func pin(_ lines: [String]) -> (added: Int, skipped: Int) { pins.pin(lines) }

    public func unpin(_ word: String) { pins.unpin(word) }

    /// "Đã thêm N từ, bỏ M dòng."
    public static func pinResultLine(added: Int, skipped: Int) -> String { "Đã thêm \(added) từ, bỏ \(skipped) dòng." }

    /// Waits for the pins' load and saves. For tests.
    func flush() { pins.flush() }
}

/// The shim's fix filter: 1 keeps the word as typed.
private let pinnedFixFilter: lk_fix_filter = { fix in
    guard let fix, let fixes = VikeyFixes.installed else { return 0 }
    return fixes.keepsAsTyped(VikeyEngine.string(fix.pointee.before, fix.pointee.beforeLength)) ? 1 : 0
}

/// The shim's convert filter, asked at a break key when Vikey made no fix: 1 converts the word.
private let pinnedConvertFilter: lk_convert_filter = { fix in
    guard let fix, let fixes = VikeyFixes.installed else { return 0 }
    let keys = VikeyEngine.string(fix.pointee.keys, fix.pointee.keysLength)
    let shown = VikeyEngine.string(fix.pointee.before, fix.pointee.beforeLength)
    return fixes.convertsToRaw(keys: keys, shown: shown) ? 1 : 0
}
