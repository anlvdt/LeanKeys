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

/// Picks the engine for each key. Vikey is the default (see `LeanSettings.engine`), except under VNI (Vikey here
/// is Telex only) or when Vikey fails to start, where Gõ Nhanh takes over; Gõ Nhanh when the user picks it.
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
    private let makeFixes: () -> VikeyFixes
    private var vikey: TypingEngine?
    /// `vikey` when it is the real engine (⌃⌫ convert and the shim's filters need it).
    private var vikeyEngine: VikeyEngine?
    private let frontmostBundleID: () -> String?
    private var vikeyAttempted = false
    private var method = 0
    private var vietnamese = true
    /// Vikey automatic language switching defaults OFF for deterministic bilingual typing.
    private var autoSwitchPreferred = false
    private var autoSwitch = false
    /// `settings.autoFix`, read once at init and kept by the setter: `intercept` runs on every key.
    private var autoFixCached = true
    /// `settings.advancedTelex`, read once at init and kept by the setter.
    private var advancedTelexCached = false
    private var modernTone = true

    // Mirrored engine settings (no silent drops across Vikey / GoNhanh).
    private var _skipWShortcut = false
    private var _bracketShortcut = true
    private var _freeTone = false
    private var _allowForeignConsonants = false
    private var _englishAutoRestore = true
    private var _autoCapitalizeSetting = false

    public var skipWShortcut: Bool { lock.withLock { _skipWShortcut } }
    public var bracketShortcut: Bool { lock.withLock { _bracketShortcut } }
    public var freeTone: Bool { lock.withLock { _freeTone } }
    public var allowForeignConsonants: Bool { lock.withLock { _allowForeignConsonants } }
    public var englishAutoRestore: Bool { lock.withLock { _englishAutoRestore } }
    public var autoCapitalizeSetting: Bool { lock.withLock { _autoCapitalizeSetting } }

    /// The language the user had before Vikey's first switch by itself since the user's last explicit choice;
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

    /// Whether Vikey's automatic switch is currently active (see `autoSwitchEnabled` and `setEnabled`).
    public var autoSwitchOn: Bool { lock.withLock { autoSwitch } }

    /// User preference for Vikey's automatic language switching (stored under `LeanKeys.autoSwitch`, default `false`).
    public var autoSwitchEnabled: Bool {
        get { lock.withLock { autoSwitchPreferred } }
        set {
            lock.withLock {
                settings.autoSwitch = newValue
                autoSwitchPreferred = newValue
                if vietnamese {
                    setAutoSwitchLocked(newValue)
                } else if !newValue {
                    setAutoSwitchLocked(false)
                }
            }
        }
    }

    /// Current effective Vietnamese/English state tracked on the event-tap thread.
    public var currentVietnamese: Bool { lock.withLock { vietnamese } }

    /// `makeVikey` runs at most once, the first time Vikey is needed. `fixes` runs at most once too, and only when
    /// that engine is the real `VikeyEngine`: the default (`VikeyFixes.shared`, which opens the pinned words) is never
    /// built for a stub engine or a router that never uses Vikey. `frontmostBundleID` keeps ⌃⌫ out of terminals and
    /// code editors.
    public init(defaults: UserDefaults = .standard, makeVikey: @escaping () -> TypingEngine? = { VikeyEngine() },
                fixes: @escaping () -> VikeyFixes = { VikeyFixes.shared },
                frontmostBundleID: @escaping () -> String? = {
                    NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                }) {
        self.defaults = defaults
        settings = LeanSettings(defaults: defaults)
        autoFixCached = settings.autoFix
        autoSwitchPreferred = settings.autoSwitch
        autoSwitch = settings.autoSwitch
        advancedTelexCached = settings.advancedTelex
        self.makeVikey = makeVikey
        makeFixes = fixes
        self.frontmostBundleID = frontmostBundleID
        refreshLocked()
    }

    /// Stored under "LeanKeys.engine". Switching clears both engines' word state.
    public var selected: EngineKind {
        get { lock.withLock { settings.engine } }
        set {
            lock.withLock {
                guard newValue != settings.engine else { return }
                vikey?.resetContext()
                settings.engine = newValue
                refreshLocked()
                vikey?.resetContext()
            }
        }
    }

    /// The master switch for automatic fixes, stored under "LeanKeys.autoFix" (on when never set). Off: Vikey types
    /// pure Telex and ⌃⌫ does nothing; gõ tắt still expands. The sub-switches are not touched. Applied to Vikey whenever it is built (`refresh`).
    public var autoFix: Bool {
        get { lock.withLock { autoFixCached } }
        set {
            var restoreLanguage: Bool?
            lock.withLock {
                settings.autoFix = newValue
                autoFixCached = newValue
                vikey?.setPureTelex(!newValue)
                if !newValue, let before = _languageBeforeAutoSwitch {
                    vietnamese = before
                    vikey?.setVietnamese(before)
                    _languageBeforeAutoSwitch = nil
                    restoreLanguage = before
                }
                vikey?.resetContext()
                mirror.discard()
            }
            if let before = restoreLanguage {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .leanKeysLanguageChanged, object: nil,
                                                    userInfo: ["vietnamese": before])
                }
            }
        }
    }

    /// Laban Key-style initial consonant doubling (`cc→ch`, etc.), stored under "LeanKeys.advancedTelex" (off by default).
    public var advancedTelex: Bool {
        get { lock.withLock { advancedTelexCached } }
        set {
            lock.withLock {
                settings.advancedTelex = newValue
                advancedTelexCached = newValue
            }
        }
    }

    /// `selected`, unless VNI or a failed Vikey start forces Gõ Nhanh.
    public var active: EngineKind {
        lock.withLock { activeLocked }
    }

    private var activeLocked: EngineKind {
        settings.engine == .vikey && _fallbackReason == nil ? .vikey : .gonhanh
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
                vikey.resetContext()
                mirror.discard()
                return .handled(nil)
            }

            // Option+key (without Cmd/Ctrl) outside Return/Enter: bypass Telex transforms, still match shortcuts (e.g. √√ → ✅).
            if option, !Self.returnKeys.contains(keyCode) {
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
        // Honor `skipWShortcut`: when standalone `w` starts a word and skip-w is enabled, let raw `w` pass through.
        if _skipWShortcut, vietnamese, keyCode == Self.wKey, mirror.currentWord.isEmpty {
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
        // Only build the mirror's current word when Advanced Telex is on: `intercept` runs on every key.
        let effectiveKeyCode = advancedTelexCached && vietnamese
            ? AdvancedTelex.translatedKeyCode(keyCode: keyCode, currentWord: mirror.currentWord,
                                              vietnamese: vietnamese, enabled: true)
            : keyCode
        guard let edit = vikey.process(keyCode: effectiveKeyCode, caps: caps, shift: shift) else {
            if effectiveKeyCode != keyCode,
               let mappedChar = VikeyEngine.typedCharacter(keyCode: effectiveKeyCode, shift: shift, caps: caps) {
                let res = (0, [mappedChar], true)
                observeLocked(keyCode: effectiveKeyCode, shift: shift, caps: caps, result: res)
                return res
            }
            observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: nil)
            return nil
        }
        if edit.languageChanged { announceLanguageLocked(vikey.isVietnamese) }
        let result = (edit.deleteCount, edit.text, !edit.keyPassesThrough)
        observeLocked(keyCode: effectiveKeyCode, shift: shift, caps: caps, result: result)
        return result
    }

    /// Vikey switched language by itself: log it, remember the user's own language the first time, and tell the app.
    private func announceLanguageLocked(_ on: Bool) {
        _languageLog = on ? " lang→VN" : " lang→EN"
        if _languageBeforeAutoSwitch == nil { _languageBeforeAutoSwitch = vietnamese }
        vietnamese = on
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .leanKeysLanguageChanged, object: nil, userInfo: ["vietnamese": on])
        }
    }

    /// The ⌃⌫ key (design 5.1): the last word between its Telex form and its raw keys.
    public func convertLastWord() -> (Int, [Character], Bool)? {
        lock.withLock {
            guard activeLocked == .vikey, let vikeyEngine else { return nil }
            guard autoFixCached, !CodeApps.contains(frontmostBundleID()),
                  vietnamese || autoSwitch || _languageBeforeAutoSwitch != nil else {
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
        case _ where Self.cursorKeys.contains(keyCode): mirror.reset()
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
    private static let cursorKeys: Set<UInt16> = [123, 124, 125, 126, 115, 119, 116, 121, 53]
    private static let breakKeys: Set<UInt16> = [48, 36, 76, 53, 123, 124, 125, 126, 47, 43, 44, 41, 39, 33, 30, 42, 27, 24, 50]
    private static let digitKeys: Set<UInt16> = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]

    private static let spaceKey: UInt16 = 49
    private static let returnKeys: Set<UInt16> = [36, 76]
    private static let shortcutBreakKeys = breakKeys.subtracting([48, 53, 123, 124, 125, 126])

    private static func triggersShortcut(_ keyCode: UInt16, shift: Bool) -> Bool {
        shortcutBreakKeys.contains(keyCode) || (shift && digitKeys.contains(keyCode))
    }

    private static func keyFollowsEdit(_ keyCode: UInt16, shift: Bool) -> Bool {
        breakKeys.contains(keyCode) || (shift && digitKeys.contains(keyCode))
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
            vikey?.resetContext()
            refreshLocked()
        }
    }

    /// The app's on/off state. On restores `autoSwitchPreferred` (default `false`); explicit off pauses autoSwitch.
    public func setEnabled(_ vietnamese: Bool, explicit: Bool = false) {
        lock.withLock {
            self.vietnamese = vietnamese
            vikey?.setVietnamese(vietnamese)
            if explicit { _languageBeforeAutoSwitch = nil }
            if vietnamese {
                setAutoSwitchLocked(autoSwitchPreferred)
            } else if explicit {
                setAutoSwitchLocked(false)
            }
        }
    }

    private func setAutoSwitchLocked(_ on: Bool) {
        autoSwitch = on
        vikey?.setAutoSwitch(on)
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

    public func setAllowForeignConsonants(_ enabled: Bool) {
        lock.withLock { _allowForeignConsonants = enabled }
    }

    public func setEnglishAutoRestore(_ enabled: Bool) {
        lock.withLock { _englishAutoRestore = enabled }
    }

    public func setAutoCapitalize(_ enabled: Bool) {
        lock.withLock { _autoCapitalizeSetting = enabled }
    }

    /// Every place the macOS app drops the word goes through `RustBridge.clearBuffer*` to here.
    public func clear() {
        lock.withLock {
            vikey?.resetContext()
            mirror.reset()
        }
    }

    /// Recomputes `fallbackReason`, building Vikey the first time it is needed.
    private func refreshLocked() {
        guard settings.engine == .vikey else { _fallbackReason = nil; return }
        if method == Self.vniMethod { _fallbackReason = "vni"; return }
        if !vikeyAttempted {
            vikeyAttempted = true
            vikey = makeVikey()
            if let engine = vikey as? VikeyEngine {
                vikeyEngine = engine
                makeFixes().install()
            }
            vikey?.setVietnamese(vietnamese)
            vikey?.setAutoSwitch(autoSwitch)
            vikey?.setModernTone(modernTone)
            vikey?.setPureTelex(!autoFixCached)
        }
        _fallbackReason = vikey == nil ? "vikey-init-failed" : nil
    }
}
