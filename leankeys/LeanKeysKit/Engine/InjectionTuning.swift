import AppKit
import ApplicationServices
import Foundation

/// How long the event-tap callback waits after posting an edit (backspaces + replacement) before it returns.
///
/// Thin delegating wrapper over `AppCompatibilityRegistry` plus UserDefaults overrides and latency modeling.
public enum InjectionTuning {
    public enum SettleClass {
        /// `InjectionMethod.fast`: the default for most apps.
        case fast
        /// `InjectionMethod.slow`: terminals, VS Code-likes, JetBrains, Office, Notion.
        case slow
        /// Every other method (browsers' emptyCharPrefix, selection, charByChar, axDirect, syncProxy, clipboard).
        case other
    }

    public static let fastOverrideKey = "LeanKeys.settleMicros.fast"
    public static let slowOverrideKey = "LeanKeys.settleMicros.slow"
    public static let otherOverrideKey = "LeanKeys.settleMicros.other"
    public static let maxSettleMicros: UInt32 = 30000

    /// Gõ Nhanh v1.0.165's settle for each class, kept for reference and the latency harness.
    public static func upstreamSettleMicros(_ c: SettleClass) -> UInt32 {
        c == .slow ? 20000 : 5000
    }

    public static func defaultSettleMicros(_ c: SettleClass) -> UInt32 {
        switch c {
        case .fast: return 1000
        case .slow: return 8000
        case .other: return 5000
        }
    }

    /// Delays and settle LeanKeys uses instead of Gõ Nhanh's for one detection, only in the apps listed.
    public struct Tuned {
        public let delays: (UInt32, UInt32, UInt32)
        public let settle: UInt32
        public let apps: Set<String>
    }

    /// Chromium browsers (delegated to `AppCompatibilityRegistry`).
    static var chromiumBrowsers: Set<String> { AppCompatibilityRegistry.chromiumBrowsers }

    /// Detections with tuned low-latency delays and settles backed by `AppCompatibilityRegistry`.
    public static let tuned: [String: Tuned] = [
        "emptyChar:browser": Tuned(
            delays: (1000, 2000, 1000),
            settle: 1000,
            apps: AppCompatibilityRegistry.chromiumBrowsers
        ),
        "slow:code": Tuned(
            delays: (1000, 3000, 1000),
            settle: 1000,
            apps: AppCompatibilityRegistry.vsCodeFamilyEditors.union(["com.apple.Terminal"])
        ),
        "fast:xcode": Tuned(
            delays: (0, 0, 0),
            settle: 0,
            apps: ["com.apple.dt.Xcode"]
        ),
        "char:safari": Tuned(
            delays: (1000, 3000, 1000),
            settle: 1000,
            apps: AppCompatibilityRegistry.safariBrowsers
        ),
        "slow:monaco": Tuned(
            delays: (0, 0, 0),
            settle: 0,
            apps: AppCompatibilityRegistry.vsCodeFamilyEditors
        ),
        "slow:terminal": Tuned(
            delays: (2000, 6000, 2000),
            settle: 2000,
            apps: AppCompatibilityRegistry.gpuTerminals
        ),
        "slow:notion": Tuned(
            delays: (4000, 10000, 4000),
            settle: 3000,
            apps: ["notion.id"]
        ),
        "slow:claude": Tuned(
            delays: (3000, 8000, 3000),
            settle: 3000,
            apps: ["com.anthropic.claudefordesktop"]
        ),
        "slow:slack": Tuned(
            delays: (2000, 5000, 2000),
            settle: 2000,
            apps: ["com.tinyspeck.slackmacgap"]
        ),
        "slow:discord": Tuned(
            delays: (2000, 5000, 2000),
            settle: 2000,
            apps: AppCompatibilityRegistry.discordBundleIDs
        ),
        "slow:obsidian": Tuned(
            delays: (1500, 4000, 1500),
            settle: 1500,
            apps: ["md.obsidian"]
        ),
        "slow:linear": Tuned(
            delays: (2000, 5000, 2000),
            settle: 2000,
            apps: ["com.linear"]
        ),
        "slow:zalo": Tuned(
            delays: (2000, 5000, 2000),
            settle: 2000,
            apps: ["com.vng.zalo"]
        ),
        "slow:figma": Tuned(
            delays: (3000, 8000, 3000),
            settle: 3000,
            apps: ["com.figma.Desktop"]
        ),
        "slow:teams": Tuned(
            delays: (3000, 8000, 3000),
            settle: 3000,
            apps: ["com.microsoft.teams2"]
        ),
        "slow:remote": Tuned(
            delays: (5000, 15000, 5000),
            settle: 5000,
            apps: AppCompatibilityRegistry.remoteBundleIDs
        ),
    ]

    /// The tuning for detection `name` in app `bundleID`, or nil when either is not tuned.
    public static func tuning(for name: String?, bundleID: String?) -> Tuned? {
        guard let name, let bundleID else { return nil }
        // Chrome measured with no waits (2026-12-07): webbench input/textarea/contenteditable/ProseMirror and the
        // omnibox (40 typed sentences at 15 ms) gave the same output. Other Chromium browsers keep the tuned waits.
        if name == "fast:chrome-area", bundleID == "com.google.Chrome" {
            return Tuned(delays: (0, 0, 0), settle: 0, apps: [bundleID])
        }
        if name == "emptyChar:browser", bundleID == "com.google.Chrome" {
            return Tuned(delays: (0, 0, 0), settle: 0, apps: [bundleID])
        }
        if let t = tuned[name], t.apps.contains(bundleID) { return t }
        // Prefix/special rules from AppCompatibilityRegistry: JetBrains + Android Studio, Zed, GPU terminals under legacy "slow:code".
        if name == "slow:jb", AppCompatibilityRegistry.isJetBrains(bundleID) {
            return Tuned(delays: (3000, 8000, 3000), settle: 3000, apps: [bundleID])
        }
        if name == "slow:code", bundleID == "dev.zed.Zed" || bundleID == "dev.zed.Zed-Preview" {
            return Tuned(delays: (1500, 4000, 1500), settle: 1500, apps: [bundleID])
        }
        if name == "slow:code", AppCompatibilityRegistry.gpuTerminals.contains(bundleID) {
            return Tuned(delays: (2000, 6000, 2000), settle: 2000, apps: [bundleID])
        }
        if name == "slow:word" && bundleID == "com.microsoft.Word" || name == "slow:excel" && bundleID == "com.microsoft.Excel" {
            return Tuned(delays: (0, 0, 0), settle: 0, apps: [bundleID])
        }
        if name == "slow:excel" || name == "slow:word" || name == "slow:powerpoint" || name == "slow:onenote" {
            return Tuned(delays: (3000, 8000, 3000), settle: 3000, apps: [bundleID])
        }
        if name == "slow:outlook", bundleID == "com.microsoft.Outlook" {
            return Tuned(delays: (5000, 12000, 5000), settle: 4000, apps: [bundleID])
        }
        if name == "fast:appkit", AppCompatibilityRegistry.zeroWaitApps.contains(bundleID) {
            return Tuned(delays: (0, 0, 0), settle: 0, apps: [bundleID])
        }
        if name == "sel:prosemirror" { // no waits at all, see selectionWaits
            return Tuned(delays: (0, 0, 0), settle: 0, apps: [bundleID])
        }
        if name == "sel:jb" {
            return Tuned(delays: (0, 0, 0), settle: 2000, apps: [bundleID])
        }
        return nil
    }

    private static let cacheLock = NSLock()
    private static var standardSettleOverrides: [SettleClass: UInt32?] = [:]
    private static let observeStandardDefaults: Void = {
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: nil
        ) { _ in
            cacheLock.withLock { standardSettleOverrides.removeAll(keepingCapacity: true) }
        }
    }()

    private static func cachedSettleOverride(_ c: SettleClass) -> UInt32? {
        _ = observeStandardDefaults
        if let cached = cacheLock.withLock({ standardSettleOverrides[c] }) {
            return cached
        }
        let key: String
        switch c {
        case .fast: key = fastOverrideKey
        case .slow: key = slowOverrideKey
        case .other: key = otherOverrideKey
        }
        let parsed: UInt32? = (UserDefaults.standard.object(forKey: key) as? NSNumber).map {
            UInt32(min(max($0.intValue, 0), Int(maxSettleMicros)))
        }
        cacheLock.withLock { standardSettleOverrides[c] = parsed }
        return parsed
    }

    /// The settle for `c` after an edit made under detection `name` in `bundleID`: the user's class override
    /// (`defaults write <bundle id> LeanKeys.settleMicros.fast -int N`, clamped to 0…30000) if set, else the tuned
    /// settle, else the class default. A missing or non-numeric override means no override.
    public static func settleMicros(_ c: SettleClass, name: String?, bundleID: String?,
                                    defaults: UserDefaults = .standard) -> UInt32 {
        if defaults === UserDefaults.standard {
            if let override = cachedSettleOverride(c) { return override }
            return tuning(for: name, bundleID: bundleID)?.settle ?? defaultSettleMicros(c)
        }
        let key: String
        switch c {
        case .fast: key = fastOverrideKey
        case .slow: key = slowOverrideKey
        case .other: key = otherOverrideKey
        }
        if defaults.object(forKey: key) == nil, let t = tuning(for: name, bundleID: bundleID) { return t.settle }
        return settleMicros(c, defaults: defaults)
    }

    /// The default for `c`, or the user's override (`defaults write <bundle id> LeanKeys.settleMicros.fast -int N`)
    /// clamped to 0…30000. A missing or non-numeric value means no override.
    public static func settleMicros(_ c: SettleClass, defaults: UserDefaults = .standard) -> UInt32 {
        if defaults === UserDefaults.standard {
            return cachedSettleOverride(c) ?? defaultSettleMicros(c)
        }
        let key: String
        switch c {
        case .fast: key = fastOverrideKey
        case .slow: key = slowOverrideKey
        case .other: key = otherOverrideKey
        }
        // object(forKey:), not integer(forKey:): a missing key must not read as an override of 0.
        guard let n = (defaults.object(forKey: key) as? NSNumber)?.intValue else { return defaultSettleMicros(c) }
        return UInt32(min(max(n, 0), Int(maxSettleMicros)))
    }

    /// Prefix of the hidden per-method delay override: `LeanKeys.delays.<name>` = "backspace,wait,text" in µs, where
    /// `<name>` is the detection's name as the debug log prints it (`emptyChar:browser`, `slow:code`, `default`, ...).
    public static let delaysOverridePrefix = "LeanKeys.delays."

    /// The user's override for `methodName` (each value clamped to 0…30000; any app), else the tuned delays for
    /// `bundleID`, else `detected`. Anything other than three comma-separated integers means no override. Read once
    /// per detection (at most every 200 ms), not per key.
    public static func delays(for methodName: String, bundleID: String?, _ detected: (UInt32, UInt32, UInt32),
                              defaults: UserDefaults = .standard) -> (UInt32, UInt32, UInt32) {
        let fallback = tuning(for: methodName, bundleID: bundleID)?.delays ?? detected
        guard let text = defaults.string(forKey: delaysOverridePrefix + methodName) else { return fallback }
        let parts = text.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 3, parts.allSatisfy({ $0 != nil }) else { return fallback }
        let v = parts.map { UInt32(min(max($0!, 0), Int(maxSettleMicros))) }
        return (v[0], v[1], v[2])
    }

    /// Detections whose selection edit really waits zero where its delays say 0. Every other selection detection
    /// (combo boxes, search fields, JetBrains) reads 0 as Gõ Nhanh's 1 + 3 + 2 ms.
    public static let zeroWaitSelections: Set<String> = ["sel:prosemirror"]

    /// The waits `TextInjector.injectViaSelection` uses: after each Shift+Left, after the selection, per text chunk.
    public static func selectionWaits(name: String?, _ delays: (UInt32, UInt32, UInt32)) -> (UInt32, UInt32, UInt32) {
        if let name, zeroWaitSelections.contains(name) { return delays }
        return (delays.0 > 0 ? delays.0 : 1000, delays.1 > 0 ? delays.1 : 3000, delays.2 > 0 ? delays.2 : 2000)
    }

    /// Microseconds `injectSync` sleeps for one backspace-method edit (fast, slow, charByChar, emptyCharPrefix):
    /// a sleep after each backspace, one wait after the backspaces, one per text chunk, then the settle. It mirrors
    /// `TextInjector.injectViaBackspace` in the app; the event posts themselves are not counted.
    /// `charByChar` sends one UTF-16 unit per chunk, otherwise 20. `emptyCharPrefix` adds one sleep and one backspace.
    public static func blockingMicros(bs: Int, textUTF16: Int, delays: (UInt32, UInt32, UInt32), settle: UInt32,
                                      charByChar: Bool = false, emptyCharPrefix: Bool = false) -> UInt64 {
        var bs = UInt64(max(bs, 0))
        var total: UInt64 = 0
        if emptyCharPrefix {
            total += UInt64(delays.0 > 0 ? delays.0 : 1000)
            bs += 1
        }
        total += bs * UInt64(delays.0)
        if bs > 0 { total += UInt64(delays.1) }
        let chunkSize = charByChar ? 1 : 20
        let chunks = (max(textUTF16, 0) + chunkSize - 1) / chunkSize
        total += UInt64(chunks) * UInt64(delays.2)
        return total + UInt64(settle)
    }
}

/// How an edit is sent into a ProseMirror editor (Claude, Tiptap and many web apps), in a browser or an Electron app.
public enum BrowserEditorInjection {
    public enum Method: String { case fast, slow, charByChar, emptyCharPrefix, selection }

    /// Hidden setting for measuring (`defaults write io.github.anlvdt.leankeys LeanKeys.browserEditorMethod fast`).
    public static let overrideKey = "LeanKeys.browserEditorMethod"
    public static let defaultMethod: Method = .selection

    private static let methodCacheLock = NSLock()
    private static var cachedStandardMethod: Method?
    private static let observeStandardDefaults: Void = {
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: nil
        ) { _ in
            methodCacheLock.withLock { cachedStandardMethod = nil }
        }
    }()

    public static func method(defaults: UserDefaults = .standard) -> Method {
        if defaults === UserDefaults.standard {
            _ = observeStandardDefaults
            if let cached = methodCacheLock.withLock({ cachedStandardMethod }) { return cached }
            let resolved = defaults.string(forKey: overrideKey).flatMap(Method.init(rawValue:)) ?? defaultMethod
            methodCacheLock.withLock { cachedStandardMethod = resolved }
            return resolved
        }
        return defaults.string(forKey: overrideKey).flatMap(Method.init(rawValue:)) ?? defaultMethod
    }
}

extension BrowserEditorInjection {
    /// A ProseMirror editor: an AXTextArea whose DOM class list (Chromium and Electron expose `AXDOMClassList`)
    /// has "ProseMirror".
    public static func isProseMirror(role: String?, domClasses: [String]) -> Bool {
        role == "AXTextArea" && domClasses.contains("ProseMirror")
    }

    /// The element's DOM classes, read with a 25 ms cap; empty when the app does not expose them or does not answer.
    public static func domClasses(of element: AXUIElement) -> [String] {
        domClassesWithStatus(of: element).classes
    }

    /// Same as `domClasses(of:)`, plus `axFailed` when AX failed with a responsiveness error (cannotComplete / apiDisabled).
    public static func domClassesWithStatus(of element: AXUIElement) -> (classes: [String], axFailed: Bool) {
        AXUIElementSetMessagingTimeout(element, 0.025)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, "AXDOMClassList" as CFString, &value)
        if status == .cannotComplete || status == .apiDisabled {
            return ([], true)
        }
        guard status == .success else { return ([], false) }
        return ((value as? [String]) ?? [], false)
    }
}

extension BrowserEditorInjection {
    private static let electronLock = NSLock()
    private static var electronApps: [String: Bool] = [:]
    private static let probeQueue = DispatchQueue(label: "io.github.anlvdt.leankeys.electron-probe", qos: .utility)

    /// Prefetches whether `bundleID` ships Electron asynchronously off the hot path (call on app switch).
    public static func prefetchElectronApp(bundleID: String, bundleURL: URL? = nil) {
        if AppCompatibilityRegistry.knownElectronBundleIDs.contains(bundleID) {
            electronLock.withLock { electronApps[bundleID] = true }
            return
        }
        let alreadyKnown = electronLock.withLock { electronApps[bundleID] != nil }
        guard !alreadyKnown else { return }
        probeQueue.async {
            let resolvedURL = bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            var electron = false
            if let url = resolvedURL {
                let framework = url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework")
                electron = FileManager.default.fileExists(atPath: framework.path)
            }
            electronLock.withLock { electronApps[bundleID] = electron }
        }
    }

    /// Hot-path-safe Electron check: pure in-memory lookup (never touches disk or LaunchServices on the tap thread).
    /// Unknown apps trigger an asynchronous background probe and return `false` until cached.
    public static func isElectronAppCached(bundleID: String) -> Bool {
        if AppCompatibilityRegistry.knownElectronBundleIDs.contains(bundleID) { return true }
        if let known = electronLock.withLock({ electronApps[bundleID] }) { return known }
        prefetchElectronApp(bundleID: bundleID)
        return false
    }

    /// Backward-compatible lookup. Known Electron apps return immediately from memory; unknown apps check cache
    /// first and otherwise probe off-hot-path via `isElectronAppCached` (zero synchronous disk I/O on keystrokes).
    public static func isElectronApp(bundleID: String) -> Bool {
        isElectronAppCached(bundleID: bundleID)
    }
}
