import Combine
import Foundation
import VikeyShim

public enum LearnEnableResult: Equatable {
    case enabled, disabled
    /// First time on: the explanation sheet must be confirmed before anything is learned.
    case needsConsent
}

/// Spec 12.2–12.3 on the Vikey path: the "keep as typed" filter the shim asks before Vikey fixes a word, learning
/// from the user's ⌫⌫ undos, and the switches ("Sửa lỗi bấm đúp phím dấu" on by default; automatic learning,
/// auto-capitalize, and stray-enter off by default; static Pinned Words always usable).
///
/// Threading: `install()`, the C filter and `afterPress` run on the key-handling (event-tap, main) thread, like the
/// engine; the switches and `rules` live on main too. The key path does no I/O: the filter is one `shouldKeep`
/// lookup, and `afterPress` hands records to a serial background queue (`UndoRuleBook.record` may be O(n) under its
/// lock). Learned rules apply everywhere; only learning skips Secure Input, password fields and excluded apps.
/// The key thread reads only the cheap context (`LearnContextReader.probe`: app, Secure Input, time) and decides
/// Secure Input and excluded apps from it; the secure-field check (AX IPC) runs on that background queue, which drops
/// the observation when the field is secure or the check fails (audit item 4). Typed text handed to the queue stays
/// in memory.
///
/// Spec 17.1 for the router: the "Tự viết hoa tên riêng" switch, the learned names, and capitalisation undos, which
/// go into the same rule book as "cap:" rules. Learning a name runs on the key-handling thread (ruling R4: its
/// dictionary check replays the engine); the count itself is recorded on the background queue, after the
/// secure-field check. Names are not learned in terminals and code editors (`CodeApps`: identifiers, commands).
/// Nothing typed is logged.
public final class UndoLearning: ObservableObject {
    public static let doubleKeyFixKey = "LeanKeys.doubleKeyFix", learningKey = "LeanKeys.undoLearning"
    /// Spec 17.3: "Tự viết hoa tên riêng".
    public static let autoCapitalizeKey = "LeanKeys.autoCapitalize"
    /// Spec 17.3: "Bỏ phím \ ] ' lỡ bấm cùng Enter".
    public static let strayEnterKey = "LeanKeys.strayEnter"
    /// Privacy (spec 2026-11-28-privacy-opt-in): "Nhớ từ bạn sửa" is off until the user agrees on the consent sheet.
    public static let learningConsentKey = "LeanKeys.undoLearning.consented"
    /// The one-time move of existing users to the off-by-default rule (phương án A) has run.
    public static let privacyAppliedKey = "LeanKeys.privacyDefaultsApplied"
    /// The popover's one-time card "LeanKeys giờ chỉ tự học khi bạn cho phép" is still to be shown.
    public static let privacyNoticeKey = "LeanKeys.privacyNoticePending"
    /// Bundle IDs the user excluded from automatic learning.
    public static let excludedAppsKey = "LeanKeys.learn.excludedApps"

    /// The app's instance: rules in `undo-rules.bin`, learned names in `learned-names.bin`, switches in
    /// `UserDefaults.standard`.
    public static let shared = UndoLearning(
        book: UndoRuleBook(store: KeychainEncryptedFileStore(url: storeURL, keychainService: keychainService)),
        defaults: .standard,
        probe: LearnContextReader.probe,
        secureField: LearnContextReader.isSecureField,
        names: .shared)

    static let keychainService = "io.github.anlvdt.leankeys.undo"
    static var storeURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LeanKeys/undo-rules.bin")
    }

    /// The rules worth showing (`UndoRuleBook.rules`), most recently used first.
    @Published public private(set) var rules: [UndoRule]

    /// The pinned words ("Thêm từ giữ nguyên…"), sorted, as pasted.
    @Published public private(set) var pinnedWords: [String]

    /// Spec 12.1: ⌫ right after a doubled key gives the Vietnamese word back.
    @Published public var doubleKeyFix: Bool {
        didSet {
            defaults.set(doubleKeyFix, forKey: Self.doubleKeyFixKey)
            VikeyEngine.setDoubleKeyFix(doubleKeyFix)
        }
    }

    /// Spec 12.2. Off: the filter keeps nothing and no undo is recorded; the rules stay. Off by default, and turned on
    /// only through `setLearning(true)` once the user has agreed (`confirmLearningConsent()`).
    @Published public internal(set) var learning: Bool {
        didSet { defaults.set(learning, forKey: Self.learningKey) }
    }

    /// The consent sheet for "Nhớ từ bạn sửa" is up, waiting for `confirmLearningConsent()` or
    /// `cancelLearningConsent()`.
    @Published public private(set) var learningConsentPending = false

    /// The popover shows its one-time card: learning was turned off by the privacy change while learned data exists.
    @Published public private(set) var privacyNoticePending: Bool

    /// Spec 17.1. Off: nothing is capitalised and no name is learned; learned names and rules stay.
    @Published public var autoCapitalize: Bool {
        didSet { defaults.set(autoCapitalize, forKey: Self.autoCapitalizeKey) }
    }

    /// Spec 17.2, read by the router on the key-handling thread. Off: no key next to Enter is deleted or dropped.
    @Published public var strayEnter: Bool {
        didSet { defaults.set(strayEnter, forKey: Self.strayEnterKey) }
    }

    /// Names learned from the user's own capitals (spec 17.1.3).
    public let learnedNames: LearnedNames

    /// Lookup for `AutoCapitalizer`: returns learned names only while `learning` is on (spec 2026-11-28-privacy-opt-in §1, §3).
    var activeLearnedNames: LearnedNameLookup { GatedLearnedNames(owner: self) }

    /// `learnedNames.names` for the settings card (spec 17.3), most recently used first; updated on main.
    @Published public private(set) var names: [LearnedName]

    private let book: UndoRuleBook
    private let defaults: UserDefaults
    private let ephemeralSuiteName: String?
    private let probe: () -> LearnContextProbe
    private let secureField: (LearnContextProbe) -> Bool
    private let recordQueue = DispatchQueue(label: "io.github.anlvdt.leankeys.undo-learning.record")
    private let onRecordQueue: (@escaping () -> Void) -> Void
    /// True when the privacy migration ran during this init for a user who had never explicitly set `learningKey`,
    /// so async disk loads finishing shortly after init can still raise the one-time notice if learned data exists.
    private var checkPrivacyNoticeOnLoad = false
    /// Bumped by "Xoá tất cả": a record queued under an older generation drops itself (ruling R17).
    private var generation = 0
    /// Guards `generation`, and is held while work is queued with it (re-review Minor 1). Recursive: an inline
    /// record queue (tests) runs the work, which reads the generation, while it is held.
    private let generationLock = NSRecursiveLock()

    /// The instance the C filter asks. Set by `install()`; read on the key-handling thread, which also installs.
    fileprivate static var installed: UndoLearning?

    /// - Parameters:
    ///   - probe: where the user is typing, without IPC; called on the key-handling thread, only when an undo
    ///     arrives or a word the user capitalised could be learned.
    ///   - secureField: whether the focused field of the probed app is a password field, or cannot be told; called
    ///     on the record queue only, once per observation that passed the key-thread checks.
    ///   - names: memory only unless given (only `shared` opens `learned-names.bin`).
    ///   - onRecordQueue: runs work on the serial record queue; nil for this instance's own background queue.
    init(book: UndoRuleBook, defaults: UserDefaults, probe: @escaping () -> LearnContextProbe,
         secureField: @escaping (LearnContextProbe) -> Bool, names: LearnedNames = UndoLearning.memoryNames(),
         onRecordQueue: ((@escaping () -> Void) -> Void)? = nil,
         ephemeralSuiteName: String? = nil) {
        self.book = book
        self.defaults = defaults
        self.ephemeralSuiteName = ephemeralSuiteName
        self.probe = probe
        self.secureField = secureField
        self.onRecordQueue = onRecordQueue ?? { [recordQueue] in recordQueue.async(execute: $0) }
        learnedNames = names
        self.names = names.names
        rules = book.rules
        pinnedWords = book.pinnedWords
        doubleKeyFix = defaults.object(forKey: Self.doubleKeyFixKey) as? Bool ?? true
        // Phương án A, once: a user who never set the switch follows the new default (off); one who set it keeps it,
        // and a stored "on" counts as consent. The card is shown only when there is learned data to come back to.
        if !defaults.bool(forKey: Self.privacyAppliedKey) {
            if let stored = defaults.object(forKey: Self.learningKey) as? Bool {
                if stored { defaults.set(true, forKey: Self.learningConsentKey) }
            } else if !book.rules.isEmpty || !book.pinnedWords.isEmpty || !names.names.isEmpty {
                defaults.set(true, forKey: Self.privacyNoticeKey)
            } else {
                checkPrivacyNoticeOnLoad = true
            }
            defaults.set(true, forKey: Self.privacyAppliedKey)
        }
        learning = (defaults.object(forKey: Self.learningKey) as? Bool ?? false)
            && defaults.bool(forKey: Self.learningConsentKey)
        privacyNoticePending = defaults.bool(forKey: Self.privacyNoticeKey)
        autoCapitalize = defaults.object(forKey: Self.autoCapitalizeKey) as? Bool ?? false
        strayEnter = defaults.object(forKey: Self.strayEnterKey) as? Bool ?? false
        book.onChange = { [weak self] in
            guard let self else { return }
            self.rules = self.book.rules
            self.pinnedWords = self.book.pinnedWords
            self.maybeRaisePrivacyNoticeAfterLoad()
        }
        names.onChange = { [weak self] in
            guard let self else { return }
            self.names = self.learnedNames.names
            self.maybeRaisePrivacyNoticeAfterLoad()
        }
    }

    deinit {
        if let suite = ephemeralSuiteName {
            defaults.removePersistentDomain(forName: suite)
        }
    }

    private func maybeRaisePrivacyNoticeAfterLoad() {
        guard checkPrivacyNoticeOnLoad else { return }
        guard !rules.isEmpty || !pinnedWords.isEmpty || !names.isEmpty else { return }
        checkPrivacyNoticeOnLoad = false
        guard !learning else { return }
        privacyNoticePending = true
        defaults.set(true, forKey: Self.privacyNoticeKey)
    }

    // MARK: Consent (spec 2026-11-28-privacy-opt-in §2)

    /// The "Nhớ từ bạn sửa" switch. On, the first time, returns `.needsConsent` and changes nothing yet.
    @discardableResult
    public func setLearning(_ on: Bool) -> LearnEnableResult {
        if on {
            guard defaults.bool(forKey: Self.learningConsentKey) else {
                learningConsentPending = true
                return .needsConsent
            }
            learning = true
            dismissPrivacyNotice()
            return .enabled
        }
        learningConsentPending = false
        learning = false
        return .disabled
    }

    /// The user agreed on the consent sheet: learning starts.
    public func confirmLearningConsent() {
        defaults.set(true, forKey: Self.learningConsentKey)
        learningConsentPending = false
        learning = true
        dismissPrivacyNotice()
    }

    /// The user closed the consent sheet without agreeing: learning stays off.
    public func cancelLearningConsent() {
        learningConsentPending = false
    }

    /// "Bật lại…" on the popover card: asks with the consent alert (the Settings card's text) and turns learning on
    /// if the user agrees. The card is answered either way.
    public func askConsentAndEnable(ask: (String, String, String, String) -> Bool) {
        dismissPrivacyNotice()
        if defaults.bool(forKey: Self.learningConsentKey) { learning = true; return }
        if ask(UndoLearningSection.consentTitle, UndoLearningSection.consentText,
               UndoLearningSection.consentConfirm, UndoLearningSection.consentCancel) {
            confirmLearningConsent()
        }
    }

    /// The popover's one-time card was answered ("Bật lại…" or "Để tắt").
    public func dismissPrivacyNotice() {
        checkPrivacyNoticeOnLoad = false
        privacyNoticePending = false
        defaults.set(false, forKey: Self.privacyNoticeKey)
    }

    /// Registers the C filter (answered by this instance) and applies the double-key switch to the shim. Idempotent.
    public func install() {
        Self.installed = self
        lk_vikey_set_fix_filter(undoFixFilter)
        lk_vikey_set_convert_filter(undoConvertFilter)
        VikeyEngine.setDoubleKeyFix(doubleKeyFix)
    }

    /// Unregisters the filter if this instance holds it. For tests.
    func uninstall() {
        guard Self.installed === self else { return }
        Self.installed = nil
        lk_vikey_set_fix_filter(nil)
        lk_vikey_set_convert_filter(nil)
    }

    /// What the C filter answers: keep `before` (typed after `previous`) as typed.
    /// Static pinned words ("Từ của tôi") always apply; automatic undo rules apply only while `learning` is on.
    func filterDecision(before: String, previous: String) -> Bool {
        if before.allSatisfy(\.isASCII) && book.isPinned(before.lowercased()) { return true }
        guard learning else { return false }
        return book.shouldKeep(before: before, previous: previous)
    }

    /// What the C convert filter answers: convert the raw keys `keys`, shown as `shown` (typed after `previous`), at
    /// the break key. Static pinned words ("Từ của tôi") always convert back to raw keys; automatic rules apply only
    /// while `learning` is on.
    func convertDecision(keys: String, shown: String, previous: String) -> Bool {
        let toRaw = shown.lowercased() != keys
        if toRaw && book.isPinned(keys) { return true }
        guard learning else { return false }
        return book.shouldConvert(keys: keys, previous: previous, toRaw: toRaw)
    }

    /// After each key Vikey handled: takes the shim's undo event, if any, and records it unless learning is off or
    /// the user is typing somewhere excluded. The event is always taken, so a skipped one never lingers.
    func afterPress(engine: VikeyEngine) {
        guard let undo = engine.takeUndo() else { return }
        guard learning, let probe = includedProbe() else { return }
        switch undo.kind {
        case 0:
            record(probe) { [book] in book.record(before: undo.before, previous: undo.previous, reverse: undo.reverse) }
        case 1, 2:
            // Kind 1: a ⌃⌫ convert of `before` into `after`. Kind 2: the undo of a rule's convert of `before` into
            // `after` (the shim queues the rule's own fix), so both say the direction the same way.
            guard !undo.keys.isEmpty else { return }
            let toRaw = undo.after.lowercased() == undo.keys
            record(probe) { [book] in
                book.recordConvert(keys: undo.keys, previous: undo.previous, toRaw: toRaw, reverse: undo.kind == 2)
            }
        default:
            return
        }
    }

    // MARK: Capitalisation (spec 17.1)

    /// Whether to leave the capitalisation rule text `text` ("cap:" + lowercased phrase) alone after `previous`:
    /// the 4C rule book, under the 4C switch, as `filterDecision`.
    func keepsLowercase(_ text: String, previous: String) -> Bool {
        learning && book.shouldKeep(before: text, previous: previous)
    }

    /// The user undid a capitalisation with ⌫: one undo of `text` after `previous` in the rule book (unless
    /// learning is off or the user is typing somewhere excluded), and one undo of `learnedName` when a learned
    /// name made it. Key-handling thread; the record runs on the background queue, as in `afterPress`.
    func capitalizationUndone(_ text: String, previous: String, learnedName: String?) {
        // On the queue, after any sighting of the name already there (review M1). It only removes data: no
        // secure-field check. Nothing runs when learning is off (spec 2026-11-28-privacy-opt-in).
        guard learning else { return }
        if let learnedName {
            onRecordQueueUnlessCleared { [learnedNames] in learnedNames.undone(word: learnedName) }
        }
        guard let probe = includedProbe() else { return }
        // A secret-shaped word before the phrase is never kept as its context (ruling R14).
        let previous = Exclusions.looksLikeSecret(previous) ? "" : previous
        record(probe) { [book] in book.record(before: text, previous: previous, reverse: false) }
    }

    /// A word the user typed with a capital mid-phrase, as the router saw it: learned unless capitalisation is off,
    /// the user is typing somewhere excluded, or in a terminal or code editor. Key-handling thread: the dictionary
    /// check stays here (ruling R4: it replays the engine), and the context is probed only for a word `LearnedNames`
    /// could count (ruling R14); the count is recorded on the queue.
    func userCapitalized(_ word: String, previous: String?) {
        guard autoCapitalize, learning, LearnedNames.looksLikeTypedName(word.precomposedStringWithCanonicalMapping),
              let probe = includedProbe(), !CodeApps.contains(probe.bundleID),
              let sighting = learnedNames.sighting(word: word, previous: previous) else { return }
        record(probe) { [learnedNames] in learnedNames.record(sighting) }
    }

    /// The context without IPC, or nil under Secure Input or in an excluded app. Key-handling thread.
    private func includedProbe() -> LearnContextProbe? {
        let probe = probe()
        return isExcluded(probe) ? nil : probe
    }

    /// Runs `work` on the record queue unless the probed app's focused field is a password field or cannot be told,
    /// or "Xoá tất cả" came after it was queued.
    private func record(_ probe: LearnContextProbe, _ work: @escaping () -> Void) {
        let secureField = secureField
        onRecordQueueUnlessCleared {
            guard !secureField(probe) else { return }
            work()
        }
    }

    /// Runs `work` on the record queue unless "Xoá tất cả" came after it was queued. The generation is read and the
    /// work queued in one critical section, as `removeAll` bumps it and queues its clear: work that holds the new
    /// generation is always queued behind that clear, so the clear never wipes it (re-review Minor 1).
    private func onRecordQueueUnlessCleared(_ work: @escaping () -> Void) {
        generationLock.withLock {
            let generation = generation
            onRecordQueue { [weak self] in
                guard self?.currentGeneration() == generation else { return }
                work()
            }
        }
    }

    private func currentGeneration() -> Int { generationLock.withLock { generation } }

    /// Learned names kept in memory only, with the real dictionary check and the bundled titles.
    static func memoryNames() -> LearnedNames {
        LearnedNames(store: nil, hmacKey: nil, titles: Set(ProperNounData.bundled.titles),
                     isDictionaryWord: LearnedNames.isDictionaryWord)
    }

    public func remove(_ rule: UndoRule) { book.remove(rule) }

    /// Pins pasted words, one per line (`UndoRuleBook.pin`): how many lines were added and skipped.
    @discardableResult
    public func pin(_ lines: [String]) -> (added: Int, skipped: Int) { book.pin(lines) }

    public func unpin(_ word: String) { book.unpin(word) }

    public func remove(_ name: LearnedName) { learnedNames.remove(name) }

    /// "Xoá tất cả" (spec 17.3): every rule, capitalisation rules included, and every learned name. Cleared now,
    /// so the list empties at once, and again on the record queue behind any work already there; that work drops
    /// itself as well (ruling R17), so nothing queued before brings a rule or a hidden count back. The bump and the
    /// queued clear happen together, after the clear here, so work queued after the bump is never cleared
    /// (re-review Minor 1).
    public func removeAll() {
        book.removeAll()
        learnedNames.removeAll()
        generationLock.withLock {
            generation += 1
            onRecordQueue { [book, learnedNames] in
                book.removeAll()
                learnedNames.removeAll()
            }
        }
    }

    /// Waits for queued records and the saves they started, for tests.
    func flush() {
        recordQueue.sync {}
        book.flush()
        learnedNames.flush()
    }

    /// Secure Input, unknown app (`bundleID == nil`), or an excluded app, from the key-thread probe;
    /// the password-field check comes on the queue. Fail closed when bundleID is unknown.
    private func isExcluded(_ context: LearnContextProbe) -> Bool {
        if context.secureInput { return true }
        guard let bundleID = context.bundleID else { return true }
        return Exclusions.isExcludedByDefault(bundleID)
            || (defaults.stringArray(forKey: Self.excludedAppsKey) ?? []).contains(bundleID)
    }
}

private final class GatedLearnedNames: LearnedNameLookup {
    private weak var owner: UndoLearning?
    init(owner: UndoLearning) { self.owner = owner }
    func name(after previous: String?, word: String) -> String? {
        guard let owner, owner.learning else { return nil }
        return owner.learnedNames.name(after: previous, word: word)
    }
}

public extension LearnedNames {
    /// The app's learned names, in `learned-names.bin` with their own Keychain item (spec 17.1.3).
    /// `hmacKey` is nil so the key file on disk is only created once the user consents and a name is recorded.
    static let shared: LearnedNames = {
        let store = KeychainEncryptedFileStore(url: namesURL, keychainService: "io.github.anlvdt.leankeys.names")
        return LearnedNames(store: store, hmacKey: nil, titles: Set(ProperNounData.bundled.titles),
                            isDictionaryWord: LearnedNames.isDictionaryWord)
    }()

    private static var namesURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LeanKeys/learned-names.bin")
    }
}

/// The shim's fix filter: 1 keeps the word as typed. Only builds the two words and asks the installed instance.
private let undoFixFilter: lk_fix_filter = { fix in
    guard let fix, let learning = UndoLearning.installed else { return 0 }
    let before = VikeyEngine.string(fix.pointee.before, fix.pointee.beforeLength)
    let previous = VikeyEngine.string(fix.pointee.previous, fix.pointee.previousLength)
    return learning.filterDecision(before: before, previous: previous) ? 1 : 0
}

/// The shim's convert filter, asked at a break key when Vikey made no fix: 1 converts the word. `after` is empty
/// when the conversion is the Telex form, which only renders once this says 1.
private let undoConvertFilter: lk_convert_filter = { fix in
    guard let fix, let learning = UndoLearning.installed else { return 0 }
    let keys = VikeyEngine.string(fix.pointee.keys, fix.pointee.keysLength)
    let shown = VikeyEngine.string(fix.pointee.before, fix.pointee.beforeLength)
    let previous = VikeyEngine.string(fix.pointee.previous, fix.pointee.previousLength)
    return learning.convertDecision(keys: keys, shown: shown, previous: previous) ? 1 : 0
}
