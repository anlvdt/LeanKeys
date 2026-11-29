import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

/// Coordinates 4A+ Laban Key-style next-word, phrase, and sentence predictions, personal encrypted learning,
/// and the non-activating floating candidate bar.
///
/// Privacy (spec 2026-11-28-privacy-opt-in & 2026-11-28-prediction-4a):
/// - Both `enabled` (showing suggestions) and `learnEnabled` (recording personal phrases/n-grams) are OFF by default.
/// - Turning `learnEnabled` ON for the first time returns `.needsConsent` and explains data stays encrypted locally.
/// - Zero files are created until `learnEnabled` is consented AND valid non-sensitive typing is observed.
public final class PredictionController: ObservableObject {
    public static let enabledKey = "LeanKeys.predict.enabled"
    public static let learnKey = "LeanKeys.predict.learn"
    public static let learnConsentKey = "LeanKeys.predict.learnConsented"
    /// "Gợi ý sửa lỗi chính tả" (correction rows in this list); on unless the user turned it off.
    public static let spellingEnabledKey = "LeanKeys.spelling.enabled"

    @Published public private(set) var enabled: Bool
    @Published public private(set) var spellingEnabled: Bool
    @Published public private(set) var learnEnabled: Bool
    @Published public private(set) var learnConsentPending = false
    @Published public private(set) var learnedBigramCount = 0
    @Published public private(set) var learnedPhraseCount = 0

    /// Cached on main for fast check inside keyboard event tap.
    public private(set) var currentCandidates: [PredictionCandidate] = []
    public var isVisible: Bool { panel.isVisible && !currentCandidates.isEmpty }

    public func containsScreenPoint(_ point: CGPoint) -> Bool {
        isVisible && panel.containsScreenPoint(point)
    }

    public var ownBundleID: String? = Bundle.main.bundleIdentifier
    public var excludedBundleIDs: Set<String> {
        Exclusions.defaultBundleIDs.union(defaults.stringArray(forKey: ShortcutSuggestionsModel.excludedAppsKey) ?? [])
    }

    private let defaults: UserDefaults
    private let personal: PersonalPredictionModel
    private let engine: PredictionEngine
    private let panel: CandidatePanelController
    private let onLearnerQueue: (@escaping () -> Void) -> Void
    private let onMain: (@escaping () -> Void) -> Void
    private let quickType: AsyncPredictionSource?
    private let spelling: SpellingChecker?
    /// Runs a spelling lookup that missed the cache, off the main thread (serial; tests swap it).
    private let spellLookupQueue: DispatchQueue
    /// Whether a lowercased word is a name the user taught LeanKeys (read-only).
    private let isLearnedName: (String) -> Bool
    /// How long a refresh waits for QuickType before showing our rows alone (a late answer still merges in).
    static let quickTypeWait: TimeInterval = 0.025

    private weak var router: EngineRouter?
    private var shortcutsProvider: () -> [(trigger: String, replacement: String)] = { [] }
    private var injectText: (_ deleteCount: Int, _ chars: [Character]) -> Void = { _, _ in }
    private var contextProbe: () -> LearnContextProbe = LearnContextReader.probe
    private var secureField: (LearnContextProbe) -> Bool = LearnContextReader.isSecureField
    var caretAnchor: () -> CaretLocator.CaretAnchor? = { CaretLocator.currentAnchor() }

    private var appSwitchObserver: NSObjectProtocol?
    private let axQueue = DispatchQueue(label: "io.github.anlvdt.leankeys.predict.ax", qos: .userInteractive)
    private var lastAnchor: CaretLocator.CaretAnchor?
    private var lastAnchorTime: CFAbsoluteTime = 0
    private var pendingRefresh: DispatchWorkItem?
    private var refreshToken: UInt64 = 0
    /// Bumped by every key, accept and hide: a spelling lookup that returns after any of them is dropped.
    private var spellGeneration: UInt64 = 0
    /// Test aid: how many refreshes got past the guards.
    private(set) var refreshRunCount = 0
    private var cachedTriggers: (at: CFAbsoluteTime, set: Set<String>)?
    private var navigator = SuggestionListNavigator()
    private var trace = PredictionTrace()

    /// One refresh waiting for its caret anchor and QuickType's answer (main thread only).
    private struct Pending {
        let token: UInt64
        let query: PredictionQuery
        let phase: PredictionPhase
        let ours: [PredictionCandidate]
        var quickType: [String]?
        var waitedOut = false
        var anchor: CaretLocator.CaretAnchor?
        var shown: [String]?
        var askedQuickType = false
        /// `SuggestionPause`: the list waits until then unless its rows skip the wait; nil shows at once.
        var pauseDue: CFAbsoluteTime?
        var pauseScheduled = false
    }
    private var pending: Pending?
    private var pause = SuggestionPause()
    private var now: () -> CFAbsoluteTime = CFAbsoluteTimeGetCurrent

    public init(
        defaults: UserDefaults = .standard,
        personal: PersonalPredictionModel,
        corpus: BuiltInPredictionCorpus = .shared,
        dictionary: DictionaryCompleting? = VikeyDictionaryCompleter.shared,
        panel: CandidatePanelController = CandidatePanelController(),
        onLearnerQueue: @escaping (@escaping () -> Void) -> Void,
        onMain: @escaping (@escaping () -> Void) -> Void,
        quickType: AsyncPredictionSource? = nil,
        spelling: SpellingChecker? = SpellingChecker(),
        spellLookupQueue: DispatchQueue = DispatchQueue(label: "io.github.anlvdt.leankeys.predict.spell", qos: .userInitiated),
        isLearnedName: @escaping (String) -> Bool = { LearnedNames.shared.name(after: nil, word: $0) != nil }
    ) {
        self.quickType = quickType
        self.spelling = spelling
        self.spellLookupQueue = spellLookupQueue
        self.isLearnedName = isLearnedName
        self.defaults = defaults
        self.personal = personal
        // Google-style rows: a word grows into the phrase the user typed before (learned phrases only).
        self.engine = PredictionEngine(corpus: corpus, personal: personal, dictionary: dictionary,
                                       phraseExtension: .replace, minExtensionContext: 2, lookAhead: true)
        self.panel = panel
        self.onLearnerQueue = onLearnerQueue
        self.onMain = onMain

        self.enabled = defaults.bool(forKey: Self.enabledKey)
        self.spellingEnabled = defaults.object(forKey: Self.spellingEnabledKey) as? Bool ?? true
        self.learnEnabled = defaults.bool(forKey: Self.learnKey) && defaults.bool(forKey: Self.learnConsentKey)
        if learnEnabled {
            onLearnerQueue { [weak self] in
                self?.personal.enabled = true
                self?.refreshStatsOnQueue()
            }
        }
    }

    // MARK: - Settings & Privacy Opt-In

    public func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        defaults.set(on, forKey: Self.enabledKey)
        if !on { hide() }
    }

    public func setSpellingEnabled(_ on: Bool) {
        guard on != spellingEnabled else { return }
        spellingEnabled = on
        defaults.set(on, forKey: Self.spellingEnabledKey)
        if !on && currentCandidates.contains(where: { $0.kind == .correction }) { hide() }
        SpellingOverlayController.shared.setEnabled(on)
        if !on {
            SpellingKeptWords.shared.removeAll()
            spelling?.clearCache()
        }
    }

    /// The key hook refreshes the list when either the predictions or the spelling corrections are on.
    public var wantsRefresh: Bool { enabled || spellingEnabled }

    @discardableResult
    public func setLearnEnabled(_ on: Bool) -> LearnEnableResult {
        if on {
            guard defaults.bool(forKey: Self.learnConsentKey) else {
                learnConsentPending = true
                return .needsConsent
            }
            if !learnEnabled { applyLearn(true) }
            return .enabled
        }
        learnConsentPending = false
        if learnEnabled { applyLearn(false) }
        return .disabled
    }

    public func confirmLearnConsent() {
        defaults.set(true, forKey: Self.learnConsentKey)
        learnConsentPending = false
        if !learnEnabled { applyLearn(true) }
    }

    public func cancelLearnConsent() {
        learnConsentPending = false
    }

    public func eraseLearnedData() {
        onLearnerQueue { [weak self] in
            guard let self else { return }
            self.personal.eraseAll()
            self.refreshStatsOnQueue()
        }
    }

    private func applyLearn(_ on: Bool) {
        learnEnabled = on
        defaults.set(on, forKey: Self.learnKey)
        onLearnerQueue { [weak self] in
            guard let self else { return }
            self.personal.enabled = on
            self.refreshStatsOnQueue()
        }
    }

    private func refreshStatsOnQueue() {
        let st = personal.stats
        onMain { [weak self] in
            self?.learnedBigramCount = st.bigramCount
            self?.learnedPhraseCount = st.phraseCount
        }
    }

    // MARK: - Lifecycle Wiring

    public func start(
        router: EngineRouter,
        shortcuts: @escaping () -> [(trigger: String, replacement: String)],
        inject: @escaping (_ deleteCount: Int, _ chars: [Character]) -> Void
    ) {
        self.router = router
        self.shortcutsProvider = shortcuts
        self.injectText = inject
        SpellingOverlayController.shared.start(router: router, inject: inject)
        router.mirror.addPhraseObserver { [weak self] phrase in
            self?.phraseCommitted(phrase)
        }
        if appSwitchObserver == nil {
            appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.lastAnchor = nil
                self?.hide()
            }
        }
    }

    func phraseCommitted(_ phrase: CommittedPhrase) {
        guard learnEnabled else { return }
        let probe = contextProbe()
        guard !probe.secureInput, let bundleID = probe.bundleID,
              bundleID != ownBundleID,
              !excludedBundleIDs.contains(bundleID),
              !Exclusions.isExcludedByDefault(bundleID) else { return }
        let secureField = self.secureField
        onLearnerQueue { [weak self] in
            guard let self, self.personal.enabled, !secureField(probe) else { return }
            self.personal.observe(phrase, context: probe.context(secureField: false))
            self.refreshStatsOnQueue()
        }
    }

    // MARK: - Keystroke Handling & Display

    /// Schedules candidate bar update asynchronously so the CGEventTap callback returns immediately.
    public func scheduleRefresh(router: EngineRouter, bundleID: String?, isVietnamese: Bool, atWordStartAfterSpace: Bool) {
        guard wantsRefresh else {
            hideIfShown()
            return
        }
        pendingRefresh?.cancel()
        refreshToken &+= 1
        spellGeneration &+= 1
        clearSelection()
        trace.scheduled()
        let item = DispatchWorkItem { [weak self] in
            self?.refreshNow(router: router, bundleID: bundleID, isVietnamese: isVietnamese,
                             atWordStartAfterSpace: atWordStartAfterSpace)
        }
        pendingRefresh = item
        DispatchQueue.main.async(execute: item)
    }

    func refreshNow(router: EngineRouter, bundleID: String?, isVietnamese: Bool, atWordStartAfterSpace: Bool,
                    retryOnSpellMiss: Bool = true) {
        guard wantsRefresh,
              !IsSecureEventInputEnabled(),
              let bundleID,
              !isFixedExclusion(bundleID),
              !Spreadsheets.hidesList(bundleID: bundleID) else {
            hideIfShown()
            return
        }

        refreshRunCount += 1
        trace.refreshStarted()
        let currentWord = router.mirror.currentWord
        let previousWords = router.mirror.recentWordsBeforeCurrent
        let followsBreak = router.mirror.currentWordFollowsBreak

        let onMiss: (() -> Void)? = retryOnSpellMiss ? { [weak self] in
            // The lookup finished after a miss: run this refresh again (once) with the answer cached.
            self?.refreshNow(router: router, bundleID: bundleID, isVietnamese: isVietnamese,
                             atWordStartAfterSpace: atWordStartAfterSpace, retryOnSpellMiss: false)
        } : nil
        let fixes = correctionRows(router: router, isVietnamese: isVietnamese, onMiss: onMiss)
        if fixes.isEmpty {
            // No correction to show: the list is the predictions' (or nothing when they are off).
            guard enabled else {
                hideIfShown()
                return
            }
            if currentWord.isEmpty && (!atWordStartAfterSpace || previousWords.isEmpty) {
                hideIfShown()
                return
            }
            if !currentWord.isEmpty && currentWord.count < engine.minPrefix {
                hideIfShown()
                return
            }
        }

        let query = PredictionQuery(
            previousWords: previousWords,
            currentWord: currentWord,
            followsNonSpaceBreak: followsBreak,
            atWordStartAfterSpace: atWordStartAfterSpace,
            isVietnamese: isVietnamese,
            shortcuts: shortcutsProvider()
        )
        // A wrong word's corrections replace the predictions and the QuickType request.
        let candidates = fixes.isEmpty ? engine.predict(query) : fixes
        trace.predicted()
        // QuickType only where its rows can pass `SuggestionGate`: completing the word being typed.
        let askQuickType = fixes.isEmpty && quickType != nil && engine.accepts(query)
            && query.currentWord.count >= SuggestionGate.minTypedLetters
        guard !candidates.isEmpty || askQuickType else {
            hideNow()
            return
        }

        refreshToken &+= 1
        let token = refreshToken
        let phase = engine.phase(of: query)
        pending = Pending(token: token, query: query, phase: phase, ours: candidates)
        pending?.askedQuickType = askQuickType
        pause.fixedDelay = SuggestionPause.fixedDelay(from: defaults)
        pending?.pauseDue = pause.due

        if askQuickType, let quickType {
            let text = PredictionEngine.quickTypeText(for: query, phase: phase)
            quickType.request(text: text, vietnamese: isVietnamese) { [weak self] words in
                DispatchQueue.main.async { self?.quickTypeArrived(words, token: token) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.quickTypeWait) { [weak self] in
                guard let self, self.pending?.token == token else { return }
                self.pending?.waitedOut = true
                self.presentPending()
            }
        }

        let now = CFAbsoluteTimeGetCurrent()
        if let cached = lastAnchor, now - lastAnchorTime < 0.08 {
            trace.axCacheHit()
            pending?.anchor = cached
            presentPending()
            return
        }

        let locate = caretAnchor
        axQueue.async { [weak self] in
            let axStart = CFAbsoluteTimeGetCurrent()
            let resolved = locate()
            let axMs = (CFAbsoluteTimeGetCurrent() - axStart) * 1000
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.wantsRefresh, self.refreshToken == token else { self.trace.axDropped(); return }
                self.trace.axResolved(ms: axMs)
                self.lastAnchor = resolved
                self.lastAnchorTime = CFAbsoluteTimeGetCurrent()
                // No believable caret (CaretLocator rejects bogus rects and tall fields): hide, never show it far away.
                guard let resolved else {
                    self.pending = nil
                    self.panel.hide()
                    self.currentCandidates = []
                    return
                }
                self.pending?.anchor = resolved
                self.presentPending()
            }
        }
    }

    /// Apps no suggestion or underline is ever shown in: LeanKeys itself, code editors, remote desktops, credential
    /// apps, password managers. The user's own excluded list is `excludedBundleIDs`.
    func isFixedExclusion(_ bundleID: String) -> Bool {
        bundleID == ownBundleID
            || CodeApps.contains(bundleID)
            || KeyPassthrough.remoteBundleIDs.contains(bundleID)
            || KeyPassthrough.credentialAppBundleIDs.contains(bundleID)
            || Exclusions.passwordManagers.contains(bundleID)
    }

    /// Whether the red underlines stay off in this app: `isFixedExclusion` plus the user's excluded apps.
    func isSpellingExcluded(_ bundleID: String?) -> Bool {
        guard let bundleID else { return true }
        return isFixedExclusion(bundleID) || excludedBundleIDs.contains(bundleID)
    }

    /// The checker the correction rows and the underlines share (nil when spelling is not available).
    var spellingChecker: SpellingChecker? { spelling }

    /// Shortcut triggers and learned names are never wrong. The trigger set is cached for a second (main thread
    /// only: every caller is on main), the learned lookup is thread-safe (`LearnedNames`), so the returned context
    /// may be used off the main thread.
    func spellingContext(isVietnamese: Bool) -> SpellingContext {
        let nowTime = CFAbsoluteTimeGetCurrent()
        let triggers: Set<String>
        if let cached = cachedTriggers, nowTime - cached.at < 1 {
            triggers = cached.set
        } else {
            triggers = Set(shortcutsProvider().map { $0.trigger.lowercased() })
            cachedTriggers = (nowTime, triggers)
        }
        let learned = isLearnedName
        return SpellingContext(preferVietnamese: isVietnamese) { word in
            let lower = word.lowercased()
            return triggers.contains(lower) || learned(lower)
        }
    }

    /// Correction rows for the word at the caret; empty when spelling is off, the word is fine, has no guesses, or
    /// its verdict is not cached yet. Main thread, never asks NSSpellChecker: a cache miss runs the real lookup on
    /// `spellLookupQueue` and then calls `onMiss` on main if no key, accept or hide happened meanwhile. Until then the
    /// word counts as not wrong (predictions are unaffected).
    private func correctionRows(router: EngineRouter, isVietnamese: Bool, onMiss: (() -> Void)?) -> [PredictionCandidate] {
        guard spellingEnabled, let spelling, !router.mirror.currentWordFollowsBreak,
              let found = SpellingCaretWord.find(currentWord: router.mirror.currentWord,
                                                 typedTail: router.mirror.typedTail) else { return [] }
        let context = spellingContext(isVietnamese: isVietnamese)
        switch spelling.cachedCorrections(for: found.word, context: context) {
        case .hit(let fixes):
            guard let fixes else { return [] }
            return fixes.map { c in
                PredictionCandidate(id: "fix:\(c)", display: c, insertion: c + found.trailing,
                                    deleteCount: found.word.count + found.trailing.count, kind: .correction, score: 0)
            }
        case .miss:
            guard let onMiss else { return [] }
            let generation = spellGeneration
            let word = found.word
            spellLookupQueue.async { [weak self] in
                // A correct word needs no rerun: predictions stay exactly as the first pass made them.
                guard spelling.corrections(for: word, context: context) != nil else { return }
                DispatchQueue.main.async {
                    guard let self, self.spellGeneration == generation else { return }
                    onMiss()
                }
            }
            return []
        }
    }

    func quickTypeArrived(_ words: [String], token: UInt64) {
        guard pending?.token == token else { return }
        trace.quickTypeArrived()
        pending?.quickType = words
        presentPending()
    }

    /// Shows the pending refresh once its anchor is known and QuickType answered or `quickTypeWait` ran out, through
    /// `SuggestionGate`, then `SuggestionPause`: rows wait for the typist to stop, and a QuickType answer that lands
    /// during that wait still merges in. Shown once: an answer after the show is dropped, never redrawn (stable rows).
    private func presentPending() {
        guard var p = pending, p.token == refreshToken, let anchor = p.anchor, p.shown == nil else { return }
        let ready = !p.askedQuickType || p.quickType != nil || p.waitedOut
        guard ready else { return }
        let merged = p.quickType.map { PredictionEngine.merge(ours: p.ours, quickType: $0, phase: p.phase, query: p.query) } ?? p.ours
        let rows = SuggestionGate.apply(merged, phase: p.phase, query: p.query)
        if !rows.isEmpty, !SuggestionPause.showsAtOnce(rows), let due = p.pauseDue, now() < due {
            // The previous key's rows are stale: hide them while this key waits for its pause.
            if panel.isVisible || !currentCandidates.isEmpty { hideKeepingPending() }
            guard !p.pauseScheduled else { return }
            p.pauseScheduled = true
            pending = p
            let token = p.token
            DispatchQueue.main.asyncAfter(deadline: .now() + (due - now())) { [weak self] in
                guard let self, self.pending?.token == token else { return }
                self.pending?.pauseDue = nil
                self.presentPending()
            }
            return
        }
        p.shown = rows.map(\.display)
        pending = p
        guard !rows.isEmpty else {
            hideKeepingPending()
            return
        }
        trace.paused(waitedMs: p.pauseScheduled ? pause.delay * 1000 : nil)
        present(candidates: rows, anchor: anchor, token: p.token)
    }

    private func hideKeepingPending() {
        currentCandidates = []
        navigator.listChanged(count: 0, at: now())
        panel.hide()
    }

    func present(candidates: [PredictionCandidate], anchor: CaretLocator.CaretAnchor, token: UInt64) {
        guard wantsRefresh, token == refreshToken else { return }
        if candidates.map(\.display) != currentCandidates.map(\.display) || !panel.isVisible {
            let settle = candidates.contains { $0.kind == .correction }
                ? SuggestionListNavigator.correctionTabSettle : SuggestionListNavigator.tabSettle
            navigator.listChanged(count: candidates.count, at: now(), tabSettle: settle)
        }
        currentCandidates = candidates
        // The caret list belongs to typing: the hover list gives way to it.
        if !candidates.isEmpty { SpellingOverlayController.shared.caretListShown() }
        let showStart = CFAbsoluteTimeGetCurrent()
        panel.show(candidates: candidates, anchor: anchor, selectedIndex: navigator.selectedIndex) { [weak self] idx in
            self?.acceptFromClick(at: idx)
        }
        trace.shown(showMs: (CFAbsoluteTimeGetCurrent() - showStart) * 1000, rows: candidates.count)
    }

    /// Event-tap hook: a key reached the tap now. Feeds `SuggestionPause` (the typist's rhythm, timestamps only) and
    /// the debug-log timing.
    public func noteKeyEvent() {
        pause.keyPressed(at: now())
        SpellingOverlayController.shared.keyPressed(pauseDelay: pause.delay)
        trace.keyEvent()
    }

    /// Test hook: shows `candidates` as if a refresh had just resolved the caret.
    func presentForTesting(_ candidates: [PredictionCandidate], anchor: CaretLocator.CaretAnchor,
                           clock: @escaping () -> CFAbsoluteTime) {
        now = clock
        present(candidates: candidates, anchor: anchor, token: refreshToken)
    }

    /// ↓ / ↑ / Tab / Enter / Esc while the list shows (spec 2026-11-28-prediction-dropdown). `.accept(i)` is left
    /// to the caller (`acceptCandidate`), which owns the injection; every other effect is applied here.
    public func handleListKey(_ key: SuggestionListKey) -> SuggestionListAction {
        guard isVisible else { return .pass }
        let action = navigator.handle(key, now: now())
        switch action {
        case .swallow:
            panel.setSelectedIndex(navigator.selectedIndex)
        case .passAndHide, .dismiss:
            hide()
        case .pass, .accept:
            break
        }
        return action
    }

    /// ↓ ↑ Tab Return Enter(keypad) Esc: every other key clears the selection before the event tap handles it.
    public static let listKeyCodes: Set<UInt16> = [0x7D, 0x7E, 0x30, 0x24, 0x4C, 0x35]

    /// Any key but a list key reached the tap: whatever path it takes next, a row picked before it is void.
    public func clearSelection() {
        guard navigator.selectedIndex != nil else { return }
        navigator.typing()
        panel.setSelectedIndex(nil)
    }

    /// Row the user moved to with ↓/↑, if any.
    public var selectedIndex: Int? { isVisible ? navigator.selectedIndex : nil }

    /// Accepts candidate `index` (from Tab / ⌥1–⌥3 in the event tap). Returns the edit for `RustBridge` to inject.
    public func acceptCandidate(at index: Int, router: EngineRouter, isVietnamese: Bool) -> (Int, [Character])? {
        guard isVisible, index >= 0, index < currentCandidates.count else { return nil }
        let candidate = currentCandidates[index]
        let chars = Array(candidate.insertion)
        router.resetWordAfterPrediction(deleteCount: candidate.deleteCount, inserted: chars)
        pendingRefresh?.cancel()
        pendingRefresh = nil
        refreshToken &+= 1
        spellGeneration &+= 1
        currentCandidates = []
        navigator.listChanged(count: 0, at: now())
        lastAnchor = nil
        panel.hide()

        // Chain the next suggestion when the inserted text ends cleanly with whitespace.
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if candidate.insertion.last == " " {
            let item = DispatchWorkItem { [weak self] in
                self?.refreshNow(router: router, bundleID: bundleID, isVietnamese: isVietnamese,
                                 atWordStartAfterSpace: true)
            }
            pendingRefresh = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: item)
        }
        return (candidate.deleteCount, chars)
    }

    private func acceptFromClick(at index: Int) {
        guard let router else { return }
        guard let (bs, chars) = acceptCandidate(at: index, router: router, isVietnamese: router.currentVietnamese) else { return }
        injectText(bs, chars)
    }

    public func dismiss() {
        hide()
    }

    /// `hide()` only when something is on screen or waiting: a refresh with nothing shown does no panel work.
    private func hideIfShown() {
        if panel.isVisible || !currentCandidates.isEmpty || pending != nil { hideNow() }
    }

    public func hide() {
        spellGeneration &+= 1
        hideNow()
    }

    /// `hide` for the refresh's own paths: it keeps `spellGeneration`, so a lookup in flight for this key still lands.
    private func hideNow() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        pending = nil
        refreshToken &+= 1
        currentCandidates = []
        navigator.listChanged(count: 0, at: now())
        panel.hide()
    }
}

extension PredictionController {
    public static let shared: PredictionController = {
        let queue = DispatchQueue(label: "io.github.anlvdt.leankeys.predict", qos: .utility)
        let store = KeychainEncryptedFileStore(
            url: PersonalPredictionModel.defaultURL,
            keychainService: "io.github.anlvdt.leankeys.predict"
        )
        let personal = PersonalPredictionModel(store: store, saveDelay: 2)
        return PredictionController(
            personal: personal,
            onLearnerQueue: { queue.async(execute: $0) },
            onMain: { DispatchQueue.main.async(execute: $0) },
            quickType: QuickTypeSource.shared
        )
    }()
}
