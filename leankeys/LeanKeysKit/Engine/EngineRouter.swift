import AppKit
import Foundation

/// What the router did with a key. `.handled` carries `RustBridge.processKey`'s return value as is; its third
/// element (keyConsumed) is false when the key itself must still be typed after the edit.
/// Not Equatable (it holds a tuple): match it with `if case`.
public enum InterceptResult {
    /// Gõ Nhanh's own engine decides.
    case passToGoNhanh
    /// Vikey decided: (backspaces, text, handled), or nil to let the key through.
    case handled((Int, [Character], Bool)?)
}

public extension Notification.Name {
    /// Vikey switched language by itself (its own hotkey). userInfo["vietnamese": Bool].
    static let leanKeysLanguageChanged = Notification.Name("LeanKeys.languageChanged")
}

/// Picks the engine for each key: Vikey for Telex, Gõ Nhanh under VNI (Vikey here is Telex only) or when Vikey fails
/// to start. There is no automatic fix and no automatic language switch; the one option is spell check.
///
/// Thread-safe via `NSRecursiveLock` so the dedicated `CGEventTap` thread and Main Thread UI/settings observers
/// never race on engine state.
public final class EngineRouter {
    /// The app's router.
    public static let shared = EngineRouter()

    private static let vniMethod = 1

    private let lock = NSRecursiveLock()
    private let defaults: UserDefaults
    private let settings: LeanSettings
    private let makeVikey: () -> TypingEngine?
    private var vikey: TypingEngine?
    /// `vikey` when it is the real engine (⌃⌫ convert and the shim's filters need it).
    private var vikeyEngine: VikeyEngine?
    private let frontmostBundleID: () -> String?
    private var vikeyAttempted = false
    private var method = 0
    private var vietnamese = true
    /// `settings.spellCheck`, read once at init and kept by the setter.
    private var spellCheckCached = true
    private var modernTone = true

    // Mirrored engine settings (no silent drops across Vikey / GoNhanh).
    private var _skipWShortcut = false
    private var _bracketShortcut = true
    private var _freeTone = false
    private var _autoCapitalizeSetting = false
    /// When `_skipWShortcut` is on and a word starts with raw `w`, keep passing subsequent keys of that word
    /// through untouched until a word break/backspace-to-empty/reset so Vikey doesn't compose `ork` into `ỏk`.
    private var skippingLeadingWWord = false

    public var skipWShortcut: Bool { lock.withLock { _skipWShortcut } }
    public var bracketShortcut: Bool { lock.withLock { _bracketShortcut } }
    public var freeTone: Bool { lock.withLock { _freeTone } }
    public var autoCapitalizeSetting: Bool { lock.withLock { _autoCapitalizeSetting } }

    /// The language the user had before Vikey changed it (⌃⌫ on a word) since the user's last explicit choice;
    /// nil when no automatic switch happened since. The app stores this, not the switched state, when it
    /// remembers a language for a newly seen app: automatic switches are never remembered.
    public var languageBeforeAutoSwitch: Bool? {
        lock.withLock { _languageBeforeAutoSwitch }
    }
    private var _languageBeforeAutoSwitch: Bool?

    public var fallbackReason: String? {
        lock.withLock { _fallbackReason }
    }
    private var _fallbackReason: String?

    /// For the debug log: " lang→EN" / " lang→VN" when Vikey switched language by itself at the last key, else "".
    public var languageLog: String {
        lock.withLock { _languageLog }
    }
    private var _languageLog = ""

    /// What was just typed, from either engine (see `observeGoNhanh`). Memory only.
    public let mirror = TextMirror()

    /// Current effective Vietnamese/English state tracked on the event-tap thread.
    public var currentVietnamese: Bool { lock.withLock { vietnamese } }

    /// `makeVikey` runs at most once, the first time Vikey is needed. `frontmostBundleID` keeps ⌃⌫ out of terminals
    /// and code editors.
    public init(defaults: UserDefaults = .standard, makeVikey: @escaping () -> TypingEngine? = { VikeyEngine() },
                frontmostBundleID: @escaping () -> String? = {
                    NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                }) {
        self.defaults = defaults
        settings = LeanSettings(defaults: defaults)
        spellCheckCached = settings.spellCheck
        self.makeVikey = makeVikey
        self.frontmostBundleID = frontmostBundleID
        refreshLocked()
    }

    /// "Kiểm tra chính tả", stored under "LeanKeys.autoFix" (on when never set): a word that cannot be Vietnamese
    /// gets its raw keys back. Off: plain Telex. Gõ tắt and ⌃⌫ work either way. Applied to Vikey whenever it is built.
    public var spellCheck: Bool {
        get { lock.withLock { spellCheckCached } }
        set {
            lock.withLock {
                settings.spellCheck = newValue
                spellCheckCached = newValue
                vikey?.setSpellCheck(newValue)
                mirror.discard()
            }
        }
    }

    /// Vikey, unless VNI or a failed Vikey start forces Gõ Nhanh.
    public var active: EngineKind {
        lock.withLock { activeLocked }
    }

    private var activeLocked: EngineKind {
        _fallbackReason == nil ? .vikey : .gonhanh
    }

    /// `ctrl` is ⌘ or ⌃. `option` is ⌥ (passed with `ctrl = false` and optional `char` for Option+key shortcuts so
    /// Vikey can expand Option shortcuts like `√√` → `✅` instead of swallowing them).
    public func intercept(keyCode: UInt16, caps: Bool, ctrl: Bool, shift: Bool,
                          option: Bool = false, char: Character? = nil) -> InterceptResult {
        lock.withLock {
            _languageLog = ""
            guard activeLocked == .vikey, let vikey else { return .passToGoNhanh }

            // A Cmd/Ctrl chord is a shortcut, not typing: the word ends and the key goes through untouched.
            if ctrl {
                skippingLeadingWWord = false
                vikey.resetContext()
                mirror.discard()
                return .handled(nil)
            }

            // Option+key (without Cmd/Ctrl) outside Return/Enter: bypass Telex transforms, still match shortcuts (e.g. √√ → ✅).
            if option, !Self.isReturnKey(keyCode) {
                skippingLeadingWWord = false
                return .handled(handleOptionKeyLocked(vikey: vikey, keyCode: keyCode, shift: shift, char: char))
            }

            return .handled(interceptVikeyLocked(vikey, keyCode: keyCode, caps: caps, shift: shift))
        }
    }

    private func handleOptionKeyLocked(vikey: TypingEngine, keyCode: UInt16, shift: Bool,
                                       char: Character?) -> (Int, [Character], Bool)? {
        vikey.resetContext()

        guard let char else {
            mirror.discard()
            return nil
        }

        // Immediate symbol/Option shortcut match (e.g. Option+V twice: √√ → ✅).
        if let immediate = matchImmediateSymbolShortcutLocked(appending: char) {
            mirror.apply(deleteCount: immediate.0, insert: immediate.1)
            return immediate
        }

        // Word-break Option character: try standard word shortcut before letting character through.
        if char.isWhitespace || Self.triggersShortcut(keyCode, shift: shift),
           !shortcuts.isEmpty, !mirror.currentWordFollowsBreak {
            let word = mirror.currentWord
            if let replacement = shortcuts.expand(word: word) {
                let isSpace = char == " "
                let result = (word.count, Array(replacement) + (isSpace ? [" "] : []), isSpace)
                mirror.apply(deleteCount: result.0, insert: result.1)
                if !isSpace { mirror.typed(char) }
                return result
            }
        }

        mirror.typed(char)
        return nil
    }

    private func interceptVikeyLocked(_ vikey: TypingEngine, keyCode: UInt16, caps: Bool,
                                      shift: Bool) -> (Int, [Character], Bool)? {
        if skippingLeadingWWord {
            if keyCode == Self.backspaceKey {
                mirror.apply(deleteCount: 1, insert: [])
                if mirror.isCurrentWordEmpty { skippingLeadingWWord = false }
                return nil
            }
            if keyCode == Self.spaceKey || Self.keyFollowsEdit(keyCode, shift: shift) || Self.isCursorKey(keyCode) {
                skippingLeadingWWord = false
                if let result = expandShortcutLocked(keyCode: keyCode, shift: shift) {
                    vikey.resetContext()
                    observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: result)
                    return result
                }
                observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: nil)
                return nil
            }
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: nil)
            return nil
        }
        if let result = expandShortcutLocked(keyCode: keyCode, shift: shift) {
            vikey.resetContext()
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: result)
            return result
        }
        // Immediate non-alphanumeric symbol shortcuts (e.g. `->` → `→`, `=>` → `⇒`).
        if !immediateSymbolShortcuts.isEmpty,
           let typedChar = VikeyEngine.typedCharacter(keyCode: keyCode, shift: shift, caps: caps),
           !(typedChar.isLetter || typedChar.isNumber || typedChar.isWhitespace),
           let immediate = matchImmediateSymbolShortcutLocked(appending: typedChar) {
            vikey.resetContext()
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: immediate)
            return immediate
        }
        // Honor `skipWShortcut`: when standalone `w` starts a word and skip-w is enabled, let raw `w` and the rest
        // of that word pass through without feeding Vikey mid-word.
        if _skipWShortcut, vietnamese, keyCode == Self.wKey, mirror.isCurrentWordEmpty {
            skippingLeadingWWord = true
            vikey.resetContext()
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: nil)
            return nil
        }
        // Honor `bracketShortcut`: when disabled via `setBracketShortcut(false)`, `[` and `]` stay literal brackets.
        if !_bracketShortcut, vietnamese, keyCode == Self.lbracketKey || keyCode == Self.rbracketKey {
            vikey.resetContext()
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: nil)
            return nil
        }
        guard let edit = vikey.process(keyCode: keyCode, caps: caps, shift: shift) else {
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: nil)
            return nil
        }
        if edit.languageChanged { announceLanguageLocked(vikey.isVietnamese) }
        let result = (edit.deleteCount, edit.text, !edit.keyPassesThrough)
        observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: result)
        return result
    }

    /// Vikey changed the language (⌃⌫ on a word): log it, remember the user's own language the first time, and tell the app.
    private func announceLanguageLocked(_ on: Bool) {
        _languageLog = on ? " lang→VN" : " lang→EN"
        if _languageBeforeAutoSwitch == nil { _languageBeforeAutoSwitch = vietnamese }
        vietnamese = on
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .leanKeysLanguageChanged, object: nil, userInfo: ["vietnamese": on])
        }
    }

    /// The ⌃⌫ key (design 5.1): the last word between its Telex form and its raw keys.
    /// Pass `frontmostBundleID` when calling off the main thread so AppKit `NSWorkspace` is never queried there.
    public func convertLastWord(frontmostBundleID bundleIDOverride: String? = nil) -> (Int, [Character], Bool)? {
        lock.withLock {
            skippingLeadingWWord = false
            guard activeLocked == .vikey, let vikeyEngine else { return nil }
            let bundleID = bundleIDOverride ?? frontmostBundleID()
            guard !CodeApps.contains(bundleID),
                  vietnamese || _languageBeforeAutoSwitch != nil else {
                vikeyEngine.resetContext()
                mirror.discard()
                return nil
            }
            guard let edit = vikeyEngine.convertLastWord() else {
                mirror.discard()
                return nil
            }
            if edit.languageChanged { announceLanguageLocked(vikeyEngine.isVietnamese) }
            mirror.apply(deleteCount: edit.deleteCount, insert: edit.text)
            return (edit.deleteCount, edit.text, true)
        }
    }

    /// A result that only swallows the key: consumed, nothing to delete or type.
    public static func swallowsKeyOnly(_ result: (Int, [Character], Bool)) -> Bool {
        result.0 == 0 && result.1.isEmpty && result.2
    }

    // MARK: Shortcuts (Gõ tắt)

    /// The user's gõ tắt, for Vikey only: Gõ Nhanh expands its own copy (`RustBridge.syncShortcuts`).
    public func setShortcuts(_ items: [(trigger: String, replacement: String)]) {
        lock.withLock {
            shortcuts = ShortcutExpander(items)
            var immediate: [String: String] = [:]
            var maxLen = 0
            for (trigger, replacement) in items where !trigger.isEmpty && !replacement.isEmpty {
                let isPureSymbol = trigger.count >= 2 && trigger.allSatisfy { !($0.isLetter || $0.isNumber || $0.isWhitespace) }
                if isPureSymbol {
                    immediate[trigger] = replacement
                    if trigger.count > maxLen { maxLen = trigger.count }
                }
            }
            immediateSymbolShortcuts = immediate
            maxImmediateTriggerLen = maxLen
        }
    }

    private var shortcuts = ShortcutExpander()
    private var immediateSymbolShortcuts: [String: String] = [:]
    private var maxImmediateTriggerLen = 0

    private func matchImmediateSymbolShortcutLocked(appending char: Character) -> (Int, [Character], Bool)? {
        guard maxImmediateTriggerLen >= 2 else { return nil }
        let candidate = mirror.typedTail + String(char)
        let chars = Array(candidate)
        let upper = min(maxImmediateTriggerLen, chars.count)
        guard upper >= 2 else { return nil }
        // Longest suffix match first.
        for len in stride(from: upper, through: 2, by: -1) {
            let suffix = String(chars[(chars.count - len)...])
            if let replacement = immediateSymbolShortcuts[suffix] {
                return (len - 1, Array(replacement), true)
            }
        }
        return nil
    }

    private func expandShortcutLocked(keyCode: UInt16, shift: Bool) -> (Int, [Character], Bool)? {
        guard !shortcuts.isEmpty else { return nil }
        let isSpace = keyCode == Self.spaceKey
        guard isSpace || Self.triggersShortcut(keyCode, shift: shift) else { return nil }
        guard !mirror.currentWordFollowsBreak else { return nil }
        let word = mirror.currentWord
        guard let replacement = shortcuts.expand(word: word) else { return nil }
        return (word.count, Array(replacement) + (isSpace ? [" "] : []), isSpace)
    }

    /// Gõ Nhanh's result for a key (`RustBridge.processKey`, nil = the key goes through), fed to `mirror` by the
    /// same rules as Vikey's. Ctrl chords are not passed here: the caller calls `discardPending()` for those.
    public func observeGoNhanh(keyCode: UInt16, shift: Bool, caps: Bool, result: (Int, [Character], Bool)?) {
        lock.withLock {
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: result)
        }
    }

    private func observeLocked(keyCode: UInt16, shift: Bool, caps: Bool, result: (Int, [Character], Bool)?) {
        if let (deleteCount, text, consumed) = result {
            mirror.apply(deleteCount: deleteCount, insert: text)
            guard !consumed, Self.keyFollowsEdit(keyCode, shift: shift) else { return }
        }
        switch keyCode {
        case Self.backspaceKey: mirror.apply(deleteCount: 1, insert: [])
        case Self.tabKey: mirror.typed("\t")
        case _ where Self.isCursorKey(keyCode): mirror.reset()
        default:
            if let c = VikeyEngine.typedCharacter(keyCode: keyCode, shift: shift, caps: caps) {
                mirror.typed(c)
            } else {
                mirror.discard()
            }
        }
    }

    private static let wKey: UInt16 = 13
    private static let lbracketKey: UInt16 = 33
    private static let rbracketKey: UInt16 = 30
    private static let backspaceKey: UInt16 = 51
    private static let tabKey: UInt16 = 48
    private static let spaceKey: UInt16 = 49

    @inline(__always)
    private static func isCursorKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 53, 115, 116, 119, 121, 123, 124, 125, 126: return true
        default: return false
        }
    }

    @inline(__always)
    private static func isReturnKey(_ keyCode: UInt16) -> Bool {
        keyCode == 36 || keyCode == 76
    }

    @inline(__always)
    private static func isDigitKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 18, 19, 20, 21, 22, 23, 25, 26, 28, 29: return true
        default: return false
        }
    }

    @inline(__always)
    private static func isBreakKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 24, 27, 30, 33, 36, 39, 41, 42, 43, 44, 47, 48, 50, 53, 76, 123, 124, 125, 126:
            return true
        default:
            return false
        }
    }

    @inline(__always)
    private static func isShortcutBreakKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 24, 27, 30, 33, 36, 39, 41, 42, 43, 44, 47, 50, 76:
            return true
        default:
            return false
        }
    }

    @inline(__always)
    private static func triggersShortcut(_ keyCode: UInt16, shift: Bool) -> Bool {
        isShortcutBreakKey(keyCode) || (shift && isDigitKey(keyCode))
    }

    @inline(__always)
    private static func keyFollowsEdit(_ keyCode: UInt16, shift: Bool) -> Bool {
        isBreakKey(keyCode) || (shift && isDigitKey(keyCode))
    }

    /// Drops the mirror's pending word and phrase without emitting them.
    public func discardPending() {
        lock.withLock {
            mirror.discard()
        }
    }

    /// Gõ Nhanh's input method: 0 = Telex, 1 = VNI.
    public func setMethod(_ method: Int) {
        lock.withLock {
            guard method != self.method else { return }
            self.method = method
            skippingLeadingWWord = false
            vikey?.resetContext()
            refreshLocked()
        }
    }

    /// The app's on/off state. `explicit`: the user chose it, so a language Vikey changed is forgotten.
    public func setEnabled(_ vietnamese: Bool, explicit: Bool = false) {
        lock.withLock {
            self.vietnamese = vietnamese
            skippingLeadingWWord = false
            vikey?.setVietnamese(vietnamese)
            if explicit { _languageBeforeAutoSwitch = nil }
        }
    }

    /// Gõ Nhanh's modern-tone setting, forwarded to Vikey (spec §3.5).
    public func setModernTone(_ modern: Bool) {
        lock.withLock {
            modernTone = modern
            vikey?.setModernTone(modern)
        }
    }

    // MARK: Mirrored Engine Settings (Parity across Vikey & GoNhanh)

    public func setSkipWShortcut(_ skip: Bool) {
        lock.withLock { _skipWShortcut = skip }
    }

    public func setBracketShortcut(_ enabled: Bool) {
        lock.withLock { _bracketShortcut = enabled }
    }

    public func setFreeTone(_ enabled: Bool) {
        lock.withLock { _freeTone = enabled }
    }

    public func setAutoCapitalize(_ enabled: Bool) {
        lock.withLock { _autoCapitalizeSetting = enabled }
    }

    /// Every place the macOS app drops the word goes through `RustBridge.clearBuffer*` to here.
    public func clear() {
        lock.withLock {
            skippingLeadingWWord = false
            vikey?.resetContext()
            mirror.reset()
        }
    }

    /// Recomputes `fallbackReason`, building Vikey the first time it is needed.
    private func refreshLocked() {
        if method == Self.vniMethod { _fallbackReason = "vni"; return }
        if !vikeyAttempted {
            vikeyAttempted = true
            vikey = makeVikey()
            vikeyEngine = vikey as? VikeyEngine
            vikey?.setVietnamese(vietnamese)
            vikey?.setModernTone(modernTone)
            vikey?.setSpellCheck(spellCheckCached)
        }
        _fallbackReason = vikey == nil ? "vikey-init-failed" : nil
    }
}
