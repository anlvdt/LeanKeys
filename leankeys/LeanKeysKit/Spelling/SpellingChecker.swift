import AppKit
import Foundation
import VikeyShim

/// The spell checker behind `SpellingChecker`, so tests do not depend on this Mac's dictionaries.
/// Language codes in use: "vi" and "en".
public protocol SpellingOracle {
    func isMisspelled(_ word: String, language: String) -> Bool
    func guesses(_ word: String, language: String) -> [String]
    /// Whether the Vietnamese dictionary exists. Without it every Vietnamese word reads as wrong, so the checker
    /// reports nothing at all.
    var hasVietnamese: Bool { get }
}

extension SpellingOracle {
    public var hasVietnamese: Bool { true }
}

/// The macOS spell checker. NSSpellChecker is not thread-safe: `SpellingChecker` serialises every call.
public final class SystemSpellingOracle: SpellingOracle {
    public init() {}

    /// True when this Mac has a Vietnamese dictionary. Without it every Vietnamese word would read as wrong.
    public static var hasVietnamese: Bool { available }

    /// Computed once (the answer does not change while the app runs).
    private static let available: Bool =
        NSSpellChecker.shared.availableLanguages.contains { $0 == "vi" || $0.hasPrefix("vi_") || $0.hasPrefix("vi-") }

    public var hasVietnamese: Bool { Self.available }

    public func isMisspelled(_ word: String, language: String) -> Bool {
        let checker = NSSpellChecker.shared
        return checker.checkSpelling(of: word, startingAt: 0, language: language, wrap: false,
                                     inSpellDocumentWithTag: 0, wordCount: nil).location != NSNotFound
    }

    public func guesses(_ word: String, language: String) -> [String] {
        let checker = NSSpellChecker.shared
        let range = NSRange(location: 0, length: (word as NSString).length)
        return checker.guesses(forWordRange: range, in: word, language: language, inSpellDocumentWithTag: 0) ?? []
    }
}

public struct SpellingContext {
    /// The language being typed: its guesses come first for a word without Vietnamese-only letters.
    public var preferVietnamese: Bool
    /// Learned names and the user's shorthand; the caller supplies it.
    public var extraAllowed: (String) -> Bool

    public init(preferVietnamese: Bool, extraAllowed: @escaping (String) -> Bool = { _ in false }) {
        self.preferVietnamese = preferVietnamese
        self.extraAllowed = extraAllowed
    }
}

/// Decides whether a word is misspelled and what to suggest (spec A). Thread-safe: one lock covers the oracle and cache.
public final class SpellingChecker {
    public static let maxCorrections = 3
    static let cacheLimit = 2000

    /// Vikey's KeepWords list (unaccented lowercase words people really type).
    public static let vikeyKeepWord: (String) -> Bool = { word in
        let folded = word.lowercased().replacingOccurrences(of: "đ", with: "d")
            .folding(options: .diacriticInsensitive, locale: nil)
        guard folded.unicodeScalars.allSatisfy({ $0.isASCII }) else { return false }
        return lk_vikey_is_keep_word(folded) != 0
    }

    /// Every word of the bundled proper-noun lists, lowercase.
    static let properNouns: Set<String> = {
        let d = ProperNounData.bundled
        let phrases = d.places + d.ambiguousPlaces + d.surnames + d.sureSurnames + d.middleNames + d.givenNames
            + d.titles + d.singleWords
        return Set(phrases.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
    }()

    private struct Verdict {
        var wrong: Bool
        var vi: [String]
        var en: [String]
    }

    private let oracle: SpellingOracle
    private let keepWord: (String) -> Bool
    private let kept: SpellingKeptWords
    /// False when the Vietnamese dictionary is missing: the checker then answers nil for every word. Unknown (nil)
    /// until the first background lookup asks the oracle, so building the checker costs the main thread nothing.
    private var available: Bool?
    private let lock = NSLock()
    private var cache: [String: Verdict] = [:]

    public init(oracle: SpellingOracle = SystemSpellingOracle(),
                keepWord: @escaping (String) -> Bool = SpellingChecker.vikeyKeepWord,
                kept: SpellingKeptWords = .shared) {
        self.oracle = oracle
        self.keepWord = keepWord
        self.kept = kept
    }

    /// What the cache alone knows about a word, without ever calling the oracle or waiting for the lock.
    public enum CachedLookup: Equatable {
        /// Known: nil when the word is not wrong, else the corrections.
        case hit([String]?)
        /// Not cached (or the checker is busy): ask `corrections` off the main thread.
        case miss
    }

    /// Spec A rules 1–2: letters only, 2 or more, not all caps, no capital after the first letter.
    public static func isCandidateToken(_ word: String) -> Bool {
        guard word.count >= 2, word.allSatisfy({ $0.isLetter }) else { return false }
        return !word.dropFirst().contains { $0.isUppercase }
    }

    public func clearCache() {
        lock.lock(); defer { lock.unlock() }
        cache.removeAll()
    }

    /// nil when the word is not wrong; the corrections (up to 3, possibly none) when it is. May call the oracle and
    /// wait for the lock: not for the main thread (use `cachedCorrections` there).
    public func corrections(for word: String, context: SpellingContext) -> [String]? {
        lock.lock()
        let isAvailable = available ?? oracle.hasVietnamese
        available = isAvailable
        lock.unlock()
        guard !isSkipped(word, context: context, available: isAvailable) else { return nil }
        return build(word, verdict: lookup(word), context: context)
    }

    /// Main-thread variant: never calls the oracle, and a held lock counts as a miss.
    public func cachedCorrections(for word: String, context: SpellingContext) -> CachedLookup {
        guard lock.try() else { return .miss }
        let isAvailable = available
        let verdict = cache[word]
        lock.unlock()
        // Availability unknown yet: the first background lookup finds out.
        guard let isAvailable else { return .miss }
        guard !isSkipped(word, context: context, available: isAvailable) else { return .hit(nil) }
        guard let verdict else { return .miss }
        return .hit(build(word, verdict: verdict, context: context))
    }

    /// Words that are never checked: not a candidate token, no dictionary, or allowed by a list.
    private func isSkipped(_ word: String, context: SpellingContext, available: Bool) -> Bool {
        guard available, Self.isCandidateToken(word) else { return true }
        return keepWord(word) || Self.properNouns.contains(word.lowercased()) || kept.contains(word)
            || context.extraAllowed(word)
    }

    private func build(_ word: String, verdict: Verdict, context: SpellingContext) -> [String]? {
        guard verdict.wrong else { return nil }
        let lower = word.lowercased()
        let viOnly = Self.hasVietnameseOnlyLetter(lower)
        let ordered: [String]
        if viOnly {
            ordered = verdict.vi
        } else {
            let (first, second) = context.preferVietnamese ? (verdict.vi, verdict.en) : (verdict.en, verdict.vi)
            ordered = Self.interleave(first, second)
        }
        var seen: Set<String> = [lower]
        var out: [String] = []
        for g in ordered {
            let cased = Self.matchCase(g, to: word)
            guard !cased.isEmpty, seen.insert(cased.lowercased()).inserted else { continue }
            out.append(cased)
            if out.count == Self.maxCorrections { break }
        }
        return out
    }

    private func lookup(_ word: String) -> Verdict {
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[word] { return hit }
        var verdict = Verdict(wrong: false, vi: [], en: [])
        if oracle.isMisspelled(word, language: "vi"), oracle.isMisspelled(word, language: "en") {
            verdict = Verdict(wrong: true, vi: oracle.guesses(word, language: "vi"),
                              en: oracle.guesses(word, language: "en"))
        }
        if cache.count >= Self.cacheLimit { cache.removeAll() }
        cache[word] = verdict
        return verdict
    }

    /// Letters only Vietnamese has: tone marks, ă â ê ô ơ ư (combining marks once decomposed) and đ.
    static func hasVietnameseOnlyLetter(_ lower: String) -> Bool {
        lower.decomposedStringWithCanonicalMapping.unicodeScalars.contains {
            $0 == "đ" || (0x300...0x36F).contains($0.value)
        }
    }

    private static func interleave(_ a: [String], _ b: [String]) -> [String] {
        var out: [String] = []
        for i in 0..<max(a.count, b.count) {
            if i < a.count { out.append(a[i]) }
            if i < b.count { out.append(b[i]) }
        }
        return out
    }

    /// Capitalised typed word gives a capitalised correction; anything else a lowercase one.
    private static func matchCase(_ guess: String, to typed: String) -> String {
        guard typed.first?.isUppercase == true, let head = guess.first else { return guess.lowercased() }
        return head.uppercased() + guess.dropFirst().lowercased()
    }
}
