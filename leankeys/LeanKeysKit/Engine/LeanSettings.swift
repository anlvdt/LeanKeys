import Foundation

/// Which engine types Vietnamese: Vikey for Telex, Gõ Nhanh for VNI (see `EngineRouter.active`).
public enum EngineKind: String {
    case gonhanh, vikey
}

/// LeanKeys' own preferences, kept apart from Gõ Nhanh's under the "LeanKeys." prefix.
public struct LeanSettings {
    /// Kept from the old "Tự sửa khi gõ" switch, so a user who had turned it off starts with spell check off.
    public static let spellCheckKey = "LeanKeys.autoFix"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// "Kiểm tra chính tả": a word that cannot be Vietnamese gets its raw keys back. Nothing stored reads as on.
    public var spellCheck: Bool {
        get { defaults.object(forKey: Self.spellCheckKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.spellCheckKey) }
    }
}
