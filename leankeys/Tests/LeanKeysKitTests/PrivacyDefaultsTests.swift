import XCTest
@testable import LeanKeysKit

/// The release gate (spec 2026-11-28-privacy-opt-in §5): `sync/release.sh` refuses to publish unless these pass.
/// With nothing stored, nothing that writes down what the user types may be on, and switching it on needs consent.
final class PrivacyDefaultsTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "PrivacyDefaultsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeLearning(_ book: UndoRuleBook = UndoRuleBook(store: nil)) -> UndoLearning {
        UndoLearning(book: book, defaults: defaults, probe: {
            LearnContextProbe(bundleID: "com.apple.TextEdit", pid: nil, secureInput: false, now: Date())
        }, secureField: { _ in false }, onRecordQueue: { $0() })
    }

    // MARK: Release gate

    func testFreshInstallLearnsNothing() {
        let learning = makeLearning()
        XCTAssertFalse(learning.learning, "Nhớ từ bạn sửa is off until the user agrees")
        XCTAssertFalse(learning.privacyNoticePending, "a fresh install has nothing to tell")
        XCTAssertFalse(defaults.bool(forKey: ShortcutSuggestionsModel.enabledKey), "Gợi ý gõ tắt is off")
        XCTAssertFalse(defaults.bool(forKey: ShortcutSuggestionsModel.consentKey))
        XCTAssertFalse(defaults.bool(forKey: PredictionController.enabledKey), "Gợi ý từ & câu tiếp theo is off")
        XCTAssertFalse(defaults.bool(forKey: PredictionController.learnKey), "Học gợi ý câu is off until the user agrees")
        XCTAssertFalse(defaults.bool(forKey: PredictionController.learnConsentKey))
        XCTAssertFalse(LeanSettings(defaults: defaults).advancedTelex, "Telex nâng cao is off on fresh install")
    }

    func testDebugLogKeepFileIsNotShipped() {
        // The app never creates `debug.keep`; the build must not carry one either.
        let resources = Bundle(for: UndoLearning.self).bundleURL
        let found = FileManager.default.enumerator(at: resources, includingPropertiesForKeys: nil)?
            .contains { ($0 as? URL)?.lastPathComponent == "debug.keep" } ?? false
        XCTAssertFalse(found)
        XCTAssertFalse(DebugLog.settingsSubtitle.isEmpty)
        XCTAssertTrue(DebugLog.settingsSubtitle.contains("không gửi đi đâu"))
    }

    func testConsentCopySaysDataStaysOnTheMac() {
        XCTAssertTrue(UndoLearningSection.consentText.contains("Dữ liệu chỉ nằm trên máy này"))
        XCTAssertTrue(UndoLearningSection.consentText.contains("không bao giờ gửi đi đâu"))
        XCTAssertTrue(LearnSettingsSection.consentText.contains("không bao giờ gửi đi đâu"))
        XCTAssertTrue(PredictionSettingsSection.consentText.contains("Dữ liệu chỉ nằm trên máy này"))
        XCTAssertTrue(PredictionSettingsSection.consentText.contains("không bao giờ gửi đi đâu"))
        XCTAssertEqual(UndoLearningSection.consentTitle, "Cho LeanKeys nhớ từ bạn sửa?")
        XCTAssertEqual(UndoLearningSection.consentConfirm, "Cho phép")
        XCTAssertEqual(UndoLearningSection.consentCancel, "Không")
    }

    // MARK: Consent

    func testTurningOnNeedsConsent() {
        let learning = makeLearning()
        XCTAssertEqual(learning.setLearning(true), .needsConsent)
        XCTAssertFalse(learning.learning)
        XCTAssertTrue(learning.learningConsentPending)
        learning.cancelLearningConsent()
        XCTAssertFalse(learning.learning)
        XCTAssertFalse(defaults.bool(forKey: UndoLearning.learningConsentKey))

        _ = learning.setLearning(true)
        learning.confirmLearningConsent()
        XCTAssertTrue(learning.learning)
        XCTAssertTrue(defaults.bool(forKey: UndoLearning.learningConsentKey))
        XCTAssertEqual(learning.setLearning(false), .disabled)
        XCTAssertEqual(learning.setLearning(true), .enabled, "asked once")
    }

    func testNoNameLearnedWithoutConsent() {
        let learning = makeLearning()
        learning.userCapitalized("Orca", previous: "con")
        learning.userCapitalized("Orca", previous: "con")
        XCTAssertTrue(learning.learnedNames.names.isEmpty, "learning names needs Nhớ từ bạn sửa")
    }

    func testAskFromPopoverCard() {
        let learning = makeLearning()
        learning.askConsentAndEnable { _, _, _, _ in false }
        XCTAssertFalse(learning.learning)
        learning.askConsentAndEnable { title, _, _, _ in title == UndoLearningSection.consentTitle }
        XCTAssertTrue(learning.learning)
    }

    // MARK: Existing users (phương án A)

    func testUserWhoNeverSetTheSwitchIsTurnedOffAndTold() {
        let book = UndoRuleBook(store: nil)
        book.record(before: "cos", previous: "thich", reverse: false)
        let learning = makeLearning(book)
        XCTAssertFalse(learning.learning)
        XCTAssertTrue(learning.privacyNoticePending, "learned data exists: the popover card shows once")
        learning.dismissPrivacyNotice()
        XCTAssertFalse(makeLearning(book).privacyNoticePending, "answered once, never again")
        XCTAssertFalse(book.rules.isEmpty, "learned data is kept")
    }

    func testUserWhoTurnedItOnKeepsIt() {
        defaults.set(true, forKey: UndoLearning.learningKey)
        let learning = makeLearning()
        XCTAssertTrue(learning.learning)
        XCTAssertTrue(defaults.bool(forKey: UndoLearning.learningConsentKey))
        XCTAssertFalse(learning.privacyNoticePending)
    }

    func testUserWhoTurnedItOffKeepsItOff() {
        defaults.set(false, forKey: UndoLearning.learningKey)
        let learning = makeLearning()
        XCTAssertFalse(learning.learning)
        XCTAssertFalse(learning.privacyNoticePending)
    }

    // MARK: Audit regressions

    func testLearnedNamesDoNotApplyWhileLearningIsOff() {
        let names = LearnedNames(store: nil, hmacKey: nil, titles: Set(ProperNounData.bundled.titles),
                                 isDictionaryWord: { _ in false })
        names.observe(word: "Shopee", previous: nil)
        names.observe(word: "Shopee", previous: nil)
        XCTAssertEqual(names.names.map(\.form), ["Shopee"])

        let learning = UndoLearning(book: UndoRuleBook(store: nil), defaults: defaults, probe: {
            LearnContextProbe(bundleID: "com.apple.TextEdit", pid: nil, secureInput: false, now: Date())
        }, secureField: { _ in false }, names: names, onRecordQueue: { $0() })

        XCTAssertFalse(learning.learning)
        XCTAssertNil(learning.activeLearnedNames.name(after: nil, word: "shopee"),
                     "existing learned names must not apply while learning is off")

        _ = learning.setLearning(true)
        learning.confirmLearningConsent()
        XCTAssertEqual(learning.activeLearnedNames.name(after: nil, word: "shopee"), "Shopee")
    }

    func testFreshInstallWritesNoStoreOrKeyFilesBeforeConsent() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let undoURL = dir.appendingPathComponent("undo-rules.bin")
        let namesURL = dir.appendingPathComponent("learned-names.bin")
        let book = UndoRuleBook(store: KeychainEncryptedFileStore(url: undoURL, keychainService: "test.undo"))
        let namesStore = KeychainEncryptedFileStore(url: namesURL, keychainService: "test.names")
        let names = LearnedNames(store: namesStore, hmacKey: nil, titles: Set(ProperNounData.bundled.titles),
                                 isDictionaryWord: { _ in false })
        let learning = UndoLearning(book: book, defaults: defaults, probe: {
            LearnContextProbe(bundleID: "com.apple.TextEdit", pid: nil, secureInput: false, now: Date())
        }, secureField: { _ in false }, names: names, onRecordQueue: { $0() })

        learning.userCapitalized("Shopee", previous: nil)
        learning.capitalizationUndone("cap:shopee", previous: "", learnedName: nil)
        learning.flush()

        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(contents.isEmpty, "expected no files written before consent, found \(contents)")
    }

    func testNilBundleIDIsExcludedFromLearning() {
        defaults.set(true, forKey: UndoLearning.learningKey)
        let names = LearnedNames(store: nil, hmacKey: nil, titles: Set(ProperNounData.bundled.titles),
                                 isDictionaryWord: { _ in false })
        let learning = UndoLearning(book: UndoRuleBook(store: nil), defaults: defaults, probe: {
            LearnContextProbe(bundleID: nil, pid: nil, secureInput: false, now: Date())
        }, secureField: { _ in false }, names: names, onRecordQueue: { $0() })

        XCTAssertTrue(learning.learning)
        learning.userCapitalized("Shopee", previous: nil)
        learning.userCapitalized("Shopee", previous: nil)
        XCTAssertTrue(names.names.isEmpty, "unknown app (nil bundleID) must fail closed")
    }

    func testPredictionLearnRequiresConsentAndWritesNoFilesBeforeConsent() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("prediction.bin")
        let personal = PersonalPredictionModel(store: KeychainEncryptedFileStore(url: url, keychainService: "test.predict"))
        let controller = PredictionController(
            defaults: defaults,
            personal: personal,
            corpus: BuiltInPredictionCorpus(data: .bundled),
            dictionary: nil,
            onLearnerQueue: { $0() },
            onMain: { $0() }
        )

        XCTAssertFalse(controller.enabled)
        XCTAssertFalse(controller.learnEnabled)
        controller.phraseCommitted(CommittedPhrase(text: "Chào bạn hôm nay"))
        controller.phraseCommitted(CommittedPhrase(text: "Chào bạn hôm nay"))

        let beforeConsent = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(beforeConsent.isEmpty, "expected no prediction store or key files before consent, found \(beforeConsent)")

        XCTAssertEqual(controller.setLearnEnabled(true), .needsConsent)
        XCTAssertFalse(controller.learnEnabled)
        XCTAssertTrue(controller.learnConsentPending)

        controller.cancelLearnConsent()
        XCTAssertFalse(controller.learnEnabled)
        XCTAssertFalse(defaults.bool(forKey: PredictionController.learnConsentKey))

        _ = controller.setLearnEnabled(true)
        controller.confirmLearnConsent()
        XCTAssertTrue(controller.learnEnabled)
        XCTAssertTrue(defaults.bool(forKey: PredictionController.learnConsentKey))
    }

    func testPredictionLearnedDataStopsSurfacingWhenLearningTurnsOff() {
        let personal = PersonalPredictionModel(store: nil)
        let controller = PredictionController(
            defaults: defaults,
            personal: personal,
            corpus: BuiltInPredictionCorpus(data: .bundled),
            dictionary: nil,
            onLearnerQueue: { $0() },
            onMain: { $0() }
        )
        _ = controller.setLearnEnabled(true)
        controller.confirmLearnConsent()
        let ctx = LearnContext(bundleID: "com.apple.TextEdit", secureInput: false, secureField: false, now: Date())
        for _ in 0..<2 { personal.observe(CommittedPhrase(text: "Em gửi báo cáo xyzabc nhé"), context: ctx) }
        XCTAssertFalse(personal.phraseContinuations(after: ["Em", "gửi"]).isEmpty)
        XCTAssertFalse(personal.nextWordContinuations(after: ["báo", "cáo"]).isEmpty)
        XCTAssertFalse(personal.wordCompletions(matching: "xyz").isEmpty)

        _ = controller.setLearnEnabled(false)
        XCTAssertTrue(personal.phraseContinuations(after: ["Em", "gửi"]).isEmpty,
                      "learned phrases must not surface while learning is off")
        XCTAssertTrue(personal.nextWordContinuations(after: ["báo", "cáo"]).isEmpty)
        XCTAssertTrue(personal.wordCompletions(matching: "xyz").isEmpty)
    }

    /// "Gõ tiếng Việt khi điều khiển từ xa" is off on a fresh install: every remote-control client and virtual machine
    /// passes keys straight through, so a password typed into the other computer is never turned into Vietnamese.
    func testFreshInstallTypesNoVietnameseInRemoteApps() {
        XCTAssertTrue(KeyPassthrough.vietnameseRemotes(defaults: defaults).isEmpty)
        for app in KeyPassthrough.remoteBundleIDs {
            XCTAssertEqual(KeyPassthrough.reason(bundleID: app, focused: nil, defaults: defaults), "remote",
                           "\(app) types Vietnamese on a fresh install")
        }
    }

    /// "Gõ tiếng Việt trong terminal" is off on a fresh install: every terminal passes keys straight through, so a
    /// `sudo` or `ssh` password typed there is never turned into Vietnamese (README, "Không đụng tới mật khẩu").
    func testFreshInstallTypesNoVietnameseInTerminals() {
        XCTAssertTrue(KeyPassthrough.vietnameseTerminals(defaults: defaults).isEmpty)
        for terminal in CodeApps.terminals {
            XCTAssertEqual(KeyPassthrough.reason(bundleID: terminal, focused: nil, defaults: defaults), "terminal",
                           "\(terminal) types Vietnamese on a fresh install")
        }
    }

    // MARK: Spelling suggestions

    private struct FakeOracle: SpellingOracle {
        func isMisspelled(_ word: String, language: String) -> Bool { word.lowercased().hasPrefix("zz") }
        func guesses(_ word: String, language: String) -> [String] { ["đúng", "tốt"] }
    }

    private func fileCount(under url: URL) -> Int {
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else { return 0 }
        return e.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.count
    }

    func testSpellingSuggestionsOnAndStoreNothing() {
        let controller = PredictionController(
            defaults: defaults,
            personal: PersonalPredictionModel(store: nil),
            corpus: BuiltInPredictionCorpus(data: .bundled),
            dictionary: nil,
            onLearnerQueue: { $0() },
            onMain: { $0() }
        )
        XCTAssertTrue(controller.spellingEnabled, "Gợi ý sửa từ gõ sai is on by default")

        let appSupport = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LeanKeys")
        let learnDir = PersonalPredictionModel.defaultURL.deletingLastPathComponent()
        let before = (fileCount(under: appSupport), fileCount(under: learnDir))

        let checker = SpellingChecker(oracle: FakeOracle(), keepWord: { _ in false }, kept: SpellingKeptWords())
        let context = SpellingContext(preferVietnamese: true)
        for w in ["zzxa", "zzbo", "binh", "Zzlon"] { _ = checker.corrections(for: w, context: context) }
        let marks = SpellingScan.wrongWords(in: "xin chao zzxa va zzbo nua", offset: 0, caret: nil,
                                            checker: checker, context: context)
        XCTAssertEqual(marks.count, 2)

        XCTAssertEqual(fileCount(under: appSupport), before.0, "spelling writes no file")
        XCTAssertEqual(fileCount(under: learnDir), before.1, "spelling writes no file")
    }

    func testSpellingKeptWordsAreMemoryOnly() {
        let a = SpellingKeptWords()
        a.keep("zzxa")
        XCTAssertTrue(a.contains("zzxa"))
        XCTAssertFalse(SpellingKeptWords().contains("zzxa"), "a fresh instance starts empty: nothing is persisted")
    }

    func testSpellingLogLinesCarryNoText() {
        let line = SpellingOverlayController.logLine(words: 120, wrong: 3, ms: 6.2, role: "AXTextArea")
        XCTAssertNotNil(line.range(of: #"^\[spell\] scan words=\d+ wrong=\d+ ms=\d+\.\d role=[A-Za-z]+$"#, options: .regularExpression), line)
    }

    func testTurningSpellingOffClearsKeptWordsAndCache() {
        let controller = PredictionController(
            defaults: defaults,
            personal: PersonalPredictionModel(store: nil),
            corpus: BuiltInPredictionCorpus(data: .bundled),
            dictionary: nil,
            onLearnerQueue: { $0() },
            onMain: { $0() }
        )
        SpellingKeptWords.shared.keep("zzkeepme")
        controller.setSpellingEnabled(false)
        XCTAssertFalse(controller.spellingEnabled)
        XCTAssertFalse(SpellingKeptWords.shared.contains("zzkeepme"))
        XCTAssertFalse(defaults.bool(forKey: PredictionController.spellingEnabledKey))
    }
}
