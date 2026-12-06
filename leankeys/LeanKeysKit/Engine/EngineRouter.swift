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
    /// The app's router: asks the focused field at Return ONLY when `strayEnter` is explicitly enabled.
    public static let shared = EngineRouter(fieldAllowsFixAtReturn: { FocusedField.allowsFixAtReturn() })

    private static let vniMethod = 1

    private let lock = NSRecursiveLock()
    private let defaults: UserDefaults
    private let settings: LeanSettings
    private let makeVikey: () -> TypingEngine?
    private let makeUndoLearning: () -> UndoLearning
    private var vikey: TypingEngine?
    /// `vikey` when it is the real engine, with the undo learner (spec 12.2) that drains its undo events.
    private var vikeyEngine: VikeyEngine?
    private var undoLearning: UndoLearning?
    /// Spec 17.1, with the real engine only: built the first time auto-capitalisation is on (`enabledCapitalizerLocked`),
    /// so a user who never turns it on never loads the proper-noun rules.
    private var capitalizer: AutoCapitalizer?
    /// The learned names `capitalizer` is built with; set with `undoLearning`.
    private var capitalizerNames: LearnedNameLookup?
    /// The word being typed began with a letter key the user typed as a capital (Shift or Caps Lock).
    private var wordStartsWithUserCapital = false
    /// The phrase text right after a ⌫ undo of a capitalisation: while it stands unchanged, the words it gave back
    /// are not capitalised again at the next break, whatever the rule book says (like Vikey's own undone word).
    private var restoredByUndo: String?
    /// Spec 17.2, with the real engine only (its switch lives on `undoLearning`).
    private var strayEnter = StrayEnterFilter()
    private let now: () -> TimeInterval
    private let frontmostBundleID: () -> String?
    private let fieldAllowsFixAtReturn: () -> Bool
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

    /// For the debug log, after the last Return/Enter with a word pending: whether Return could finish the word and
    /// why not ("returnFix=1", "returnFix=0 code-app", "returnFix=0 field"; see `FocusedField.lastNote`). nil after
    /// any other key. Holds no typed text.
    public var returnFixNote: String? {
        lock.withLock { _returnFixNote }
    }
    private var _returnFixNote: String?

    /// For the debug log: " lang→EN" / " lang→VN" when Vikey switched language by itself at the last key, else "".
    public var languageLog: String {
        lock.withLock { _languageLog }
    }
    private var _languageLog = ""

    /// `returnFixNote` with what the live field query saw, when it was asked. For the debug log only.
    public var returnFixLog: String? {
        lock.withLock {
            guard let note = _returnFixNote else { return nil }
            return note.hasSuffix("code-app") ? note : note + " " + FocusedField.lastNote
        }
    }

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

    /// `makeVikey` runs at most once, the first time Vikey is needed. `undoLearning` runs at most once too, and only
    /// when that engine is the real `VikeyEngine`: the default (`UndoLearning.shared`, which opens the saved rules)
    /// is never built for a stub engine or a router that never uses Vikey. `now` (seconds, monotonic) and
    /// `frontmostBundleID` serve the stray-key filter (spec 17.2); `frontmostBundleID` also keeps capitals out of
    /// terminals and code editors (spec 17.1). `fieldAllowsFixAtReturn` is asked at Return/Enter with a word pending
    /// ONLY when `strayEnter` is explicitly enabled, outside code apps.
    public init(defaults: UserDefaults = .standard, makeVikey: @escaping () -> TypingEngine? = { VikeyEngine() },
                undoLearning: @escaping () -> UndoLearning = { UndoLearning.shared },
                now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                frontmostBundleID: @escaping () -> String? = {
                    NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                },
                fieldAllowsFixAtReturn: @escaping () -> Bool = { false }) {
        self.defaults = defaults
        settings = LeanSettings(defaults: defaults)
        autoFixCached = settings.autoFix
        autoSwitchPreferred = settings.autoSwitch
        autoSwitch = settings.autoSwitch
        advancedTelexCached = settings.advancedTelex
        self.makeVikey = makeVikey
        makeUndoLearning = undoLearning
        self.now = now
        self.frontmostBundleID = frontmostBundleID
        self.fieldAllowsFixAtReturn = fieldAllowsFixAtReturn
        refreshLocked()
    }

    /// Stored under "LeanKeys.engine". Switching clears both engines' word state.
    public var selected: EngineKind {
        get { lock.withLock { settings.engine } }
        set {
            lock.withLock {
                guard newValue != settings.engine else { return }
                vikey?.resetContext()
                forgetWordLocked()
                settings.engine = newValue
                refreshLocked()
                vikey?.resetContext()
            }
        }
    }

    /// The master switch for automatic fixes, stored under "LeanKeys.autoFix" (on when never set). Off: Vikey types
    /// pure Telex, and the router skips the stray-key filter, capitals and name learning, and the Return query;
    /// gõ tắt still expands. The sub-switches are not touched. Applied to Vikey whenever it is built (`refresh`).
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
                forgetWordLocked()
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

    /// Whether `strayEnter` (and its Return-time `FocusedField` query) was explicitly opted into.
    /// Defaults OFF so Enter never burns synchronous AX IPC on the hot path.
    private var isStrayEnterExplicitlyEnabledLocked: Bool {
        guard let undoLearning, undoLearning.strayEnter else { return false }
        return defaults.object(forKey: UndoLearning.strayEnterKey) as? Bool == true
    }

    /// `ctrl` is ⌘ or ⌃. `option` is ⌥ (passed with `ctrl = false` and optional `char` for Option+key shortcuts so
    /// Vikey can expand Option shortcuts like `√√` → `✅` instead of swallowing them).
    public func intercept(keyCode: UInt16, caps: Bool, ctrl: Bool, shift: Bool,
                          option: Bool = false, char: Character? = nil) -> InterceptResult {
        lock.withLock {
            _languageLog = ""
            _returnFixNote = nil
            guard activeLocked == .vikey, let vikey else { return .passToGoNhanh }

            // Only the very next key may undo a capitalisation (spec 17.1.4).
            let capitalized = capitalizer?.last
            capitalizer?.last = nil

            // A Cmd/Ctrl chord is a shortcut, not typing: the word ends and the key goes through untouched.
            if ctrl {
                vikey.resetContext()
                mirror.discard()
                forgetWordLocked()
                return .handled(nil)
            }

            // Option+key (without Cmd/Ctrl) outside Return/Enter: bypass Telex transforms, still match shortcuts (e.g. √√ → ✅).
            if option, !Self.returnKeys.contains(keyCode) {
                return .handled(handleOptionKeyLocked(vikey: vikey, keyCode: keyCode, shift: shift, char: char))
            }

            let wordWasEmpty = mirror.currentWord.isEmpty
            let fixing = autoFixCached
            let result = (fixing ? dropStrayKeyLocked(vikey, keyCode: keyCode, caps: caps, shift: shift, option: option) : nil)
                ?? interceptVikeyLocked(vikey, keyCode: keyCode, caps: caps, shift: shift, capitalized: capitalized,
                                        fixing: fixing)
            if let restored = restoredByUndo, mirror.phraseText != restored { restoredByUndo = nil }
            if mirror.currentWord.isEmpty {
                wordStartsWithUserCapital = false
            } else if wordWasEmpty {
                wordStartsWithUserCapital = caps
                    && VikeyEngine.typedCharacter(keyCode: keyCode, shift: shift, caps: caps)?.isLetter == true
            }
            return .handled(result)
        }
    }

    private func handleOptionKeyLocked(vikey: TypingEngine, keyCode: UInt16, shift: Bool,
                                       char: Character?) -> (Int, [Character], Bool)? {
        vikey.resetContext()
        wordStartsWithUserCapital = false
        restoredByUndo = nil

        guard let char else {
            mirror.discard()
            forgetWordLocked()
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

    private func interceptVikeyLocked(_ vikey: TypingEngine, keyCode: UInt16, caps: Bool, shift: Bool,
                                      capitalized: AutoCapitalizer.Made?, fixing: Bool) -> (Int, [Character], Bool)? {
        if keyCode == Self.backspaceKey, let capitalized {
            return undoCapitalizationLocked(capitalized, vikey: vikey, keyCode: keyCode, caps: caps, shift: shift)
        }
        // Read before anything changes the mirror: the break key commits the word, and may end the phrase.
        let isSpace = keyCode == Self.spaceKey
        let committed = fixing && (isSpace || Self.triggersShortcut(keyCode, shift: shift)) ? committedWordLocked() : nil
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
        // Only query `FocusedField.allowsFixAtReturn()` on Enter when `strayEnter` is explicitly enabled (defaults OFF).
        // Avoids up to 198ms synchronous AX IPC stalls on Enter in browsers/Electron apps.
        if fixing, isStrayEnterExplicitlyEnabledLocked, Self.returnKeys.contains(keyCode), !mirror.currentWord.isEmpty {
            if CodeApps.contains(frontmostBundleID()) {
                _returnFixNote = "returnFix=0 code-app"
            } else if fieldAllowsFixAtReturn() {
                _returnFixNote = "returnFix=1"
                vikey.allowFixAtNextReturn()
            } else {
                _returnFixNote = "returnFix=0 field"
            }
        }
        // Only build the mirror's current word when Advanced Telex is on: `intercept` runs on every key.
        let effectiveKeyCode = advancedTelexCached && vietnamese
            ? AdvancedTelex.translatedKeyCode(keyCode: keyCode, currentWord: mirror.currentWord,
                                              vietnamese: vietnamese, enabled: true)
            : keyCode
        let processed = vikey.process(keyCode: effectiveKeyCode, caps: caps, shift: shift)
        if let vikeyEngine { undoLearning?.afterPress(engine: vikeyEngine) }
        guard let edit = processed else {
            if let committed {
                learnNameLocked(committed)
                if let result = capitalizeLocked(committed, keyCode: keyCode, shift: shift, caps: caps) { return result }
            }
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
                forgetWordLocked()
                return nil
            }
            capitalizer?.last = nil
            guard let edit = vikeyEngine.convertLastWord() else {
                mirror.discard()
                forgetWordLocked()
                return nil
            }
            undoLearning?.afterPress(engine: vikeyEngine)
            if edit.languageChanged { announceLanguageLocked(vikeyEngine.isVietnamese) }
            mirror.apply(deleteCount: edit.deleteCount, insert: edit.text)
            wordStartsWithUserCapital = false
            restoredByUndo = nil
            return (edit.deleteCount, edit.text, true)
        }
    }

    // MARK: Stray key at Enter (spec 17.2)

    /// A result that only swallows the key: consumed, nothing to delete or type (`.dropKey`).
    public static func swallowsKeyOnly(_ result: (Int, [Character], Bool)) -> Bool {
        result.0 == 0 && result.1.isEmpty && result.2
    }

    private func dropStrayKeyLocked(_ vikey: TypingEngine, keyCode: UInt16, caps: Bool, shift: Bool,
                                    option: Bool) -> (Int, [Character], Bool)? {
        guard isStrayEnterExplicitlyEnabledLocked else { return nil }
        let isEnter = StrayEnterFilter.enterKeys.contains(keyCode)
        let mayAct = isEnter || StrayEnterFilter.adjacentKeys[keyCode] != nil
        let decision = strayEnter.decide(keyCode: keyCode, shift: shift, otherModifiers: option, time: now(),
                                         lineBeforeCursor: isEnter ? mirror.typedTail : "",
                                         lineStartKnown: mirror.lineStartKnown,
                                         bundleID: mayAct ? frontmostBundleID() : nil,
                                         bracketTypesLetter: vikey.isVietnamese && _bracketShortcut)
        let result: (Int, [Character], Bool)
        switch decision {
        case .none: return nil
        case .deleteBeforeEnter:
            vikey.resetContext()
            result = (1, [], false)
        case .dropKey:
            result = (0, [], true)
        }
        observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: result)
        return result
    }

    // MARK: Capitalisation (spec 17.1)

    private struct CommittedWordContext {
        let word: String
        let phraseText: String
        let previous: String?
        let atSentenceStart: Bool
        let userCapital: Bool
    }

    /// The capitaliser while auto-capitalisation is on (building it the first time), else nil.
    private func enabledCapitalizerLocked() -> AutoCapitalizer? {
        guard let undoLearning, undoLearning.autoCapitalize, let capitalizerNames else { return nil }
        if capitalizer == nil { capitalizer = AutoCapitalizer(learned: capitalizerNames) }
        return capitalizer
    }

    /// Whether a capitaliser has been built. For tests.
    var hasBuiltCapitalizer: Bool { lock.withLock { capitalizer != nil } }

    /// The committed word's context, only while auto-capitalisation is on: both of its readers (`learnNameLocked`,
    /// `capitalizeLocked`) act only then, so every other word break skips the phrase scan.
    private func committedWordLocked() -> CommittedWordContext? {
        guard enabledCapitalizerLocked() != nil else { return nil }
        let word = mirror.currentWord
        guard !word.isEmpty, !mirror.currentWordFollowsBreak, let phraseText = mirror.phraseText else { return nil }
        let before = phraseText.dropLast(word.count)
        let atSentenceStart = mirror.atPhraseStart || AutoCapitalizer.startsSentence(after: before)
        let beforeWord = before.reversed().drop(while: { $0 == " " })
        let previous = beforeWord.first.map(TextMirror.isWordCharacter) == true
            ? String(beforeWord.prefix(while: TextMirror.isWordCharacter).reversed()).lowercased() : nil
        return CommittedWordContext(word: word, phraseText: phraseText, previous: previous,
                                    atSentenceStart: atSentenceStart, userCapital: wordStartsWithUserCapital)
    }

    private func learnNameLocked(_ committed: CommittedWordContext) {
        guard committed.userCapital, !committed.atSentenceStart, committed.word.first?.isUppercase == true else { return }
        undoLearning?.userCapitalized(committed.word, previous: committed.previous)
    }

    private func capitalizeLocked(_ committed: CommittedWordContext, keyCode: UInt16, shift: Bool,
                                  caps: Bool) -> (Int, [Character], Bool)? {
        guard committed.word.allSatisfy(TextMirror.isWordCharacter), committed.phraseText != restoredByUndo,
              let undoLearning, undoLearning.autoCapitalize, let capitalizer,
              let replacement = capitalizer.replacement(phraseText: committed.phraseText,
                                                        keepsLowercase: undoLearning.keepsLowercase),
              !CodeApps.contains(frontmostBundleID())
        else { return nil }
        if let name = capitalizer.learnedName(in: replacement) { undoLearning.learnedNames.markUsed(word: name) }
        vikeyEngine?.setLastWordCase(String(replacement.capitalized.reversed().prefix(while: TextMirror.isWordCharacter).reversed()))
        let isSpace = keyCode == Self.spaceKey
        let result = (replacement.original.count, Array(replacement.capitalized) + (isSpace ? [" "] : []), isSpace)
        observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: result)
        if !Self.returnKeys.contains(keyCode) {
            capitalizer.last = AutoCapitalizer.Made(replacement: replacement, breakLength: 1)
        }
        return result
    }

    private func undoCapitalizationLocked(_ made: AutoCapitalizer.Made, vikey: TypingEngine, keyCode: UInt16, caps: Bool,
                                          shift: Bool) -> (Int, [Character], Bool) {
        if vikey.process(keyCode: keyCode, caps: caps, shift: shift) != nil { vikey.resetContext() }
        if let vikeyEngine { undoLearning?.afterPress(engine: vikeyEngine) }
        let replacement = made.replacement
        undoLearning?.capitalizationUndone(replacement.rule, previous: replacement.previous,
                                           learnedName: capitalizer?.learnedName(in: replacement))
        let result = (replacement.capitalized.count + made.breakLength, Array(replacement.original), true)
        observeLocked(keyCode: keyCode, shift: shift, caps: caps, result: result)
        restoredByUndo = mirror.phraseText
        return result
    }

    private func forgetWordLocked() {
        strayEnter = StrayEnterFilter()
        capitalizer?.last = nil
        wordStartsWithUserCapital = false
        restoredByUndo = nil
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
            forgetWordLocked()
        }
    }

    /// Kept for backward compatibility while Predict/ tests are cleaned up on the parallel debloat branch.
    public func resetWordAfterPrediction(deleteCount: Int, inserted: [Character]) {
        lock.withLock {
            vikey?.resetContext()
            forgetWordLocked()
            mirror.apply(deleteCount: deleteCount, insert: inserted)
        }
    }

    /// Gõ Nhanh's input method: 0 = Telex, 1 = VNI.
    public func setMethod(_ method: Int) {
        lock.withLock {
            guard method != self.method else { return }
            self.method = method
            vikey?.resetContext()
            forgetWordLocked()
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
            forgetWordLocked()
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
                let learning = makeUndoLearning()
                undoLearning = learning
                learning.install()
                capitalizerNames = learning.activeLearnedNames
            }
            vikey?.setVietnamese(vietnamese)
            vikey?.setAutoSwitch(autoSwitch)
            vikey?.setModernTone(modernTone)
            vikey?.setPureTelex(!autoFixCached)
        }
        _fallbackReason = vikey == nil ? "vikey-init-failed" : nil
    }
}
