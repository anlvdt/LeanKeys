import AppKit
import ApplicationServices
import Foundation

/// Where LeanKeys lets every key through untouched: no Vietnamese, no gõ tắt, no learning.
///
/// - **Remote control and virtual machines** (`AppCompatibilityRegistry.remoteBundleIDs`): pass through unless opted in
///   via `vietnameseRemotes`.
/// - **Terminals** (`AppCompatibilityRegistry.terminals`, ruling R22): pass through unless opted in via
///   `vietnameseTerminals`.
/// - **Password managers and macOS sign-in dialogs** (`credentialAppBundleIDs`): every field there.
/// - **Strict auth/secret fields**: `AXSecureTextField` and single-line fields explicitly labeled for passwords,
///   passcodes, OTP/2FA/TOTP codes, PINs, CVV/CVC, or secret keys — without falsely blocking ordinary email,
///   phone, or account fields in everyday apps.
public enum KeyPassthrough {
    /// Remote-control clients and virtual machines (delegated to `AppCompatibilityRegistry`).
    public static var remoteBundleIDs: Set<String> { AppCompatibilityRegistry.remoteBundleIDs }

    /// Password managers, and the macOS dialogs that ask for a user name and password (authorization prompts, the
    /// login window). Their user name, TOTP secret and recovery-code fields are plain text fields (MEDIUM-3).
    public static let credentialAppBundleIDs: Set<String> = Exclusions.passwordManagers.union([
        "com.apple.SecurityAgent",
        "com.apple.SecurityAgentHelper.arm64",
        "com.apple.SecurityAgentHelper.x86_64",
        "com.apple.loginwindow",
    ])

    /// Single-line fields only: an auth/secret box is never a text area.
    static let fieldRoles: Set<String> = ["AXTextField", "AXComboBox"]

    /// Words naming a strict authentication or secret field, matched as whole words (NFC, lowercased; identifiers split
    /// at camelCase and `_ - .`) in the field's placeholder, label, title, help, identifier or the text of its linked
    /// label. Overly broad everyday form words ("email", "account", "phone", "mobile", "tài khoản", "sđt") are
    /// deliberately excluded so Vietnamese typing works normally in mail, contacts, CRM, and search forms.
    static let credentialWords: [String] = [
        "password", "passwd", "passcode", "passphrase", "pin", "otp", "2fa", "totp",
        "username", "user name", "userid", "user id", "login", "log in", "sign in", "signin",
        "apple id", "identifier id", "verification code", "security code", "authenticator",
        "secret key", "api key", "cvv", "cvc",
        "mật khẩu", "mat khau", "mật mã", "mat ma",
        "tên đăng nhập", "ten dang nhap", "đăng nhập", "dang nhap",
        "mã xác nhận", "ma xac nhan", "mã otp", "ma otp",
        "mã xác thực", "ma xac thuc", "mã xác minh", "ma xac minh",
        "mã bảo mật", "ma bao mat", "mã kích hoạt", "ma kich hoat",
    ]

    /// Words also found inside an identifier written as one run ("userpassword", "loginid"). Only words long and
    /// specific enough not to sit inside ordinary words ("pin" is in "shipping", "otp" in "hotpot").
    static let identifierRunWords: [String] = [
        "password", "passwd", "passcode", "passphrase", "username", "userid", "login", "signin", "totp",
    ]

    static let axTimeout: Float = 0.025

    /// The attribute key `readAttributes` stores the text of the field's linked label under
    /// (`kAXTitleUIElementAttribute` → its `kAXValueAttribute`): native forms put "Mật khẩu:" in a separate static text.
    static let titleLabelKey = "AXTitleUIElement.value"

    private static let cacheLock = NSLock()
    private static var cachedTerminals: Set<String>?
    private static var cachedRemotes: Set<String>?
    private static let observeStandardDefaults: Void = {
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: nil
        ) { _ in
            cacheLock.withLock {
                cachedTerminals = nil
                cachedRemotes = nil
            }
        }
    }()

    /// The terminals the user chose to type Vietnamese in (Cài đặt › Nâng cao): bundle IDs, none by default.
    public static let terminalVietnameseKey = "LeanKeys.terminalVietnamese"

    /// The chosen terminals that are terminals (`AppCompatibilityRegistry.terminals`); anything else stored there is ignored.
    public static func vietnameseTerminals(defaults: UserDefaults = .standard) -> Set<String> {
        if defaults === UserDefaults.standard {
            _ = observeStandardDefaults
            if let cached = cacheLock.withLock({ cachedTerminals }) { return cached }
            let resolved = Set(defaults.stringArray(forKey: terminalVietnameseKey) ?? [])
                .intersection(AppCompatibilityRegistry.terminals)
            cacheLock.withLock { cachedTerminals = resolved }
            return resolved
        }
        return Set(defaults.stringArray(forKey: terminalVietnameseKey) ?? []).intersection(AppCompatibilityRegistry.terminals)
    }

    /// Chooses (or no longer chooses) a terminal for Vietnamese typing.
    public static func setVietnamese(_ on: Bool, terminal bundleID: String, defaults: UserDefaults = .standard) {
        var chosen = Set(defaults.stringArray(forKey: terminalVietnameseKey) ?? [])
        if on { chosen.insert(bundleID) } else { chosen.remove(bundleID) }
        defaults.set(chosen.sorted(), forKey: terminalVietnameseKey)
        if defaults === UserDefaults.standard {
            let resolved = chosen.intersection(AppCompatibilityRegistry.terminals)
            cacheLock.withLock { cachedTerminals = resolved }
        }
    }

    /// The remote-control clients and virtual machines the user chose to type Vietnamese in (Cài đặt › Nâng cao):
    /// bundle IDs, none by default. LeanKeys then composes on this Mac and sends the finished letters.
    public static let remoteVietnameseKey = "LeanKeys.remoteVietnamese"

    /// The chosen apps that are remote-control clients (`remoteBundleIDs`); anything else stored there is ignored.
    public static func vietnameseRemotes(defaults: UserDefaults = .standard) -> Set<String> {
        if defaults === UserDefaults.standard {
            _ = observeStandardDefaults
            if let cached = cacheLock.withLock({ cachedRemotes }) { return cached }
            let resolved = Set(defaults.stringArray(forKey: remoteVietnameseKey) ?? []).intersection(remoteBundleIDs)
            cacheLock.withLock { cachedRemotes = resolved }
            return resolved
        }
        return Set(defaults.stringArray(forKey: remoteVietnameseKey) ?? []).intersection(remoteBundleIDs)
    }

    /// Chooses (or no longer chooses) a remote-control client for Vietnamese typing.
    public static func setVietnamese(_ on: Bool, remote bundleID: String, defaults: UserDefaults = .standard) {
        var chosen = Set(defaults.stringArray(forKey: remoteVietnameseKey) ?? [])
        if on { chosen.insert(bundleID) } else { chosen.remove(bundleID) }
        defaults.set(chosen.sorted(), forKey: remoteVietnameseKey)
        if defaults === UserDefaults.standard {
            let resolved = chosen.intersection(remoteBundleIDs)
            cacheLock.withLock { cachedRemotes = resolved }
        }
    }

    /// "remote", "terminal", "credential-app", "credential", or nil to type normally. A terminal or remote-control
    /// client the user chose for Vietnamese types normally (its sign-in fields still pass through); both stay in
    /// `CodeApps.contains`, so nothing typed there is learned or capitalised.
    public static func reason(bundleID: String?, focused: AXUIElement?,
                              defaults: UserDefaults = .standard) -> String? {
        reasonWithAXStatus(bundleID: bundleID, focused: focused, defaults: defaults).reason
    }

    /// Same decision as `reason(bundleID:focused:defaults:)`, plus `axFailed` when `focused` was queried and
    /// timed out / errored so callers can feed `AXCircuitBreaker`.
    public static func reasonWithAXStatus(bundleID: String?, focused: AXUIElement?,
                                          defaults: UserDefaults = .standard) -> (reason: String?, axFailed: Bool) {
        if let bundleID, remoteBundleIDs.contains(bundleID),
           !vietnameseRemotes(defaults: defaults).contains(bundleID) { return ("remote", false) }
        if let bundleID, AppCompatibilityRegistry.terminals.contains(bundleID),
           !vietnameseTerminals(defaults: defaults).contains(bundleID) { return ("terminal", false) }
        if let bundleID, credentialAppBundleIDs.contains(bundleID) { return ("credential-app", false) }
        guard let focused else { return (nil, false) }
        // An error or timeout reads as "not a credential field": typing must not stall or stop on a busy app.
        guard let attrs = readAttributes(focused) else { return (nil, true) }
        return (isCredentialField(attributes: attrs) ? "credential" : nil, false)
    }

    /// Pure decision on the focused element's attributes (AX attribute name → string value).
    static func isCredentialField(attributes a: [String: String]) -> Bool {
        if a[kAXSubroleAttribute as String] == "AXSecureTextField" { return true }
        guard let role = a[kAXRoleAttribute as String], fieldRoles.contains(role) else { return false }
        let labels = [kAXPlaceholderValueAttribute as String, kAXDescriptionAttribute as String,
                      kAXTitleAttribute as String, kAXHelpAttribute as String, titleLabelKey]
            .compactMap { a[$0] }.flatMap { [normalized($0), normalized($0, splitWords: false)] }
        let identifiers = [kAXIdentifierAttribute as String, "AXDOMIdentifier"].compactMap { a[$0] }
        if (labels + identifiers.map { normalized($0) }).contains(where: { text in
            credentialWords.contains { containsWord(text, $0) }
        }) { return true }
        return identifiers.map { normalized($0, splitWords: false) }.contains { id in
            identifierRunWords.contains { id.contains($0) }
        }
    }

    /// NFC, lowercased; with `splitWords`, a space at each lowercase→uppercase step ("txtPassword" → "txt password")
    /// and in place of `_ - .`.
    static func normalized(_ text: String, splitWords: Bool = true) -> String {
        let nfc = text.precomposedStringWithCanonicalMapping
        guard splitWords else { return nfc.lowercased() }
        var out = ""
        var previous: Character?
        for c in nfc {
            if let p = previous, p.isLowercase, c.isUppercase { out.append(" ") }
            out.append("_-.".contains(c) ? " " : c)
            previous = c
        }
        return out.lowercased()
    }

    /// `phrase` appears in `text` with no letter or digit right before or after it ("pin" is not in "shopping").
    static func containsWord(_ text: String, _ phrase: String) -> Bool {
        var start = text.startIndex
        while let r = text.range(of: phrase, range: start..<text.endIndex) {
            let before = r.lowerBound == text.startIndex ? nil : text[text.index(before: r.lowerBound)]
            let after = r.upperBound == text.endIndex ? nil : text[r.upperBound]
            let edge: (Character?) -> Bool = { c in c.map { !($0.isLetter || $0.isNumber) } ?? true }
            if edge(before) && edge(after) { return true }
            start = text.index(after: r.lowerBound)
        }
        return false
    }

    /// One AX round trip for the attributes, capped at `axTimeout` on this element only, plus one more for the
    /// linked label's text when the role is a field role. Missing attributes read as absent. nil when the element
    /// could not be asked (timeout or another error): typing reads that as an ordinary field, learning as a secure one.
    static func readAttributes(_ element: AXUIElement) -> [String: String]? {
        AXUIElementSetMessagingTimeout(element, axTimeout)
        let names: [String] = [kAXRoleAttribute, kAXSubroleAttribute, kAXPlaceholderValueAttribute,
                               kAXDescriptionAttribute, kAXTitleAttribute, kAXIdentifierAttribute, "AXDOMIdentifier",
                               kAXHelpAttribute, kAXTitleUIElementAttribute]
        var values: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(),
                                                            &values)
        // An element that answers but has none of these: an ordinary element, not an unknown one.
        if [.noValue, .attributeUnsupported, .notImplemented].contains(result) { return [:] }
        guard result == .success, let list = values as? [Any] else { return nil }
        var out: [String: String] = [:]
        var label: AXUIElement?
        for (name, value) in zip(names, list) {
            if let s = value as? String, !s.isEmpty { out[name] = s }
            if name == kAXTitleUIElementAttribute, CFGetTypeID(value as CFTypeRef) == AXUIElementGetTypeID() {
                label = (value as! AXUIElement)
            }
        }
        if let label, let role = out[kAXRoleAttribute], fieldRoles.contains(role) {
            AXUIElementSetMessagingTimeout(label, axTimeout)
            var text: CFTypeRef?
            if AXUIElementCopyAttributeValue(label, kAXValueAttribute as CFString, &text) == .success,
               let s = text as? String, !s.isEmpty { out[titleLabelKey] = s }
        }
        return out
    }
}
