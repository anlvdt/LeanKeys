import Foundation

/// Strategy used to inject text replacements into an application.
public enum AppInjectionStrategy: String, Equatable, CaseIterable, Sendable {
    case fast
    case slow
    case charByChar
    case selection
    case axDirect
    case emptyCharPrefix
    case syncProxy
    case clipboard
    case passthrough
}

/// Complete declarative injection profile resolved from `AppCompatibilityRegistry`.
public struct AppInjectionProfile: Equatable, Sendable {
    public let strategy: AppInjectionStrategy
    public let delays: (UInt32, UInt32, UInt32)
    public let settle: UInt32
    public let name: String

    public init(strategy: AppInjectionStrategy, delays: (UInt32, UInt32, UInt32), settle: UInt32, name: String) {
        self.strategy = strategy
        self.delays = delays
        self.settle = settle
        self.name = name
    }

    public static func == (lhs: AppInjectionProfile, rhs: AppInjectionProfile) -> Bool {
        lhs.strategy == rhs.strategy
            && lhs.delays.0 == rhs.delays.0
            && lhs.delays.1 == rhs.delays.1
            && lhs.delays.2 == rhs.delays.2
            && lhs.settle == rhs.settle
            && lhs.name == rhs.name
    }
}

/// Single declarative source of truth for app compatibility, categorization, injection strategies, and delay tuning.
///
/// Consolidates the previously drifting app lists in `RustBridge.swift`, `CodeApps.swift`, `InjectionTuning.swift`,
/// and `KeyPassthrough.swift`.
public enum AppCompatibilityRegistry {
    // MARK: - App Categories

    /// Terminal emulators. Keys pass through by default unless the user opts in via `KeyPassthrough.vietnameseTerminals`.
    public static let terminals: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp-Preview",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "io.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
        "org.tabby",
        "com.raphaelamorim.rio",
        "com.termius-dmg.mac",
    ]

    /// Fast GPU/native terminals that work reliably with lower-latency tuned delays instead of 8/25/8+8 ms.
    public static let gpuTerminals: Set<String> = [
        "com.mitchellh.ghostty",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp-Preview",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "org.alacritty",
        "io.alacritty",
        "com.raphaelamorim.rio",
    ]

    /// Electron/SSH terminals needing moderate delays.
    public static let electronTerminals: Set<String> = [
        "co.zeit.hyper",
        "org.tabby",
        "com.termius-dmg.mac",
    ]

    /// VS Code-family & Electron/Monaco editors (fast tuned delays).
    public static let vsCodeFamilyEditors: Set<String> = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.visualstudio.code.oss",
        "com.vscodium",
        "com.todesktop.230313mzl4w4u92", // Cursor (actual Electron bundle ID — NOT Claude Desktop!)
        "com.todesktop.cursor",          // Cursor legacy ID
        "com.exafunction.windsurf",
        "com.google.antigravity",
        "com.google.antigravity-ide",
        "dev.kiro.desktop",
    ]

    /// Native / GPU-accelerated code editors (Zed, Xcode, Sublime, Nova, BBEdit).
    public static let nativeCodeEditors: Set<String> = [
        "dev.zed.Zed",
        "dev.zed.Zed-Preview",
        "com.apple.dt.Xcode",
        "com.sublimetext.4",
        "com.sublimetext.3",
        "com.panic.Nova",
        "com.barebones.bbedit",
    ]

    /// JetBrains-based IDEs (matched by prefix `com.jetbrains.` plus Android Studio).
    public static let jetBrainsPrefix = "com.jetbrains."
    public static let androidStudioBundleID = "com.google.android.studio"

    /// All code editors (non-terminal).
    public static let codeEditors: Set<String> = vsCodeFamilyEditors
        .union(nativeCodeEditors)
        .union([androidStudioBundleID])

    /// All code apps (terminals + code editors). Used by `CodeApps` and `Exclusions`.
    public static let codeAppBundleIDs: Set<String> = terminals.union(codeEditors)

    /// Remote-control clients and virtual machines. Pass through by default unless opted in via `vietnameseRemotes`.
    public static let remoteBundleIDs: Set<String> = [
        "com.carriez.rustdesk",              // RustDesk
        "com.philandro.anydesk",             // AnyDesk
        "com.teamviewer.TeamViewer",         // TeamViewer
        "dev.macviewer.app",                 // MacViewer (UltraViewer-compatible)
        "vn.ultraviewer.mac.launcher",       // UltraViewer for Mac
        "com.microsoft.rdc.macos",           // Windows App / Microsoft Remote Desktop
        "com.microsoft.rdc.mac",             // Microsoft Remote Desktop 8
        "tv.parsec.www",                     // Parsec
        "com.realvnc.vncviewer",             // RealVNC Viewer
        "com.p5sys.jump.mac.viewer",         // Jump Desktop
        "com.edovia.screens.mac",            // Screens 4
        "com.edovia.screens5.mac",           // Screens 5
        "com.apple.ScreenSharing",           // Screen Sharing
        "com.splashtop.Splashtop-Business",  // Splashtop Business
        "com.splashtop.Splashtop-Personal",  // Splashtop Personal
        "com.nomachine.nxplayer",            // NoMachine
        "com.vmware.fusion",                 // VMware Fusion
        "com.parallels.desktop.console",     // Parallels Desktop
        "com.utmapp.UTM",                    // UTM
        "org.virtualbox.app.VirtualBoxVM",   // VirtualBox
        "com.deskin.client",                 // DeskIn
        "com.citrix.receiver.icaviewer.mac", // Citrix Workspace session viewer
        "com.citrix.receiver.nomas",         // Citrix Workspace
        "com.vmware.horizon",                // VMware Horizon Client
        "com.omnissa.horizon.client.mac",    // Omnissa Horizon Client
        "com.lemonmojo.RoyalTSX.App",        // Royal TSX
        "com.moonlight-stream.Moonlight",    // Moonlight
        "org.tigervnc.tigervnc",             // TigerVNC
        "com.amazon.workspaces",             // AWS WorkSpaces
    ]

    /// Apps whose text views are AppKit's own, measured to take an edit with no waits (2026-12-06, 86-sentence corpus
    /// typed at 15 and 30 ms per key, output identical to the waited path, three repeats). They keep the `.fast`
    /// strategy: posting through the tap's proxy (`.syncProxy`) instead doubled and misplaced letters in TextEdit.
    public static let zeroWaitApps: Set<String> = [
        "com.apple.TextEdit",
    ]

    /// Safari browsers.
    public static let safariBrowsers: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
    ]

    /// Chromium browsers (Chrome measured with tuned 1/2/1 + 1 ms `emptyCharPrefix`; others share Chromium's pipeline).
    public static let chromiumBrowsers: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "com.google.Chrome.beta",
        "org.chromium.Chromium",
        "com.brave.Browser",
        "com.brave.Browser.beta",
        "com.brave.Browser.nightly",
        "com.microsoft.edgemac",
        "com.microsoft.edgemac.Beta",
        "com.microsoft.edgemac.Dev",
        "com.microsoft.edgemac.Canary",
        "com.vivaldi.Vivaldi",
        "com.vivaldi.Vivaldi.snapshot",
        "company.thebrowser.Browser",
        "company.thebrowser.Arc",
        "company.thebrowser.dia",
        "net.imput.helium",
        "ai.perplexity.comet",
        "com.openai.atlas",
    ]

    /// Non-Chromium, non-Safari browsers (Firefox, Opera, WebKit/Orion, etc.).
    public static let otherBrowsers: Set<String> = [
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly",
        "org.waterfoxproject.waterfox",
        "io.gitlab.librewolf-community.librewolf",
        "one.ablaze.floorp",
        "org.torproject.torbrowser",
        "net.mullvad.mullvadbrowser",
        "app.zen-browser.zen",
        "ru.yandex.desktop.yandex-browser",
        "com.opera.Opera",
        "com.operasoftware.Opera",
        "com.operasoftware.OperaGX",
        "com.operasoftware.OperaAir",
        "com.opera.OperaNext",
        "com.kagi.kagimacOS",
        "com.sigmaos.sigmaos.macos",
        "com.pushplaylabs.sidekick",
        "com.firstversionist.polypane",
        "com.duckduckgo.macos.browser",
    ]

    /// All non-Safari browsers (use `emptyCharPrefix` to preserve empirically verified Chrome 1.4% BS rate).
    public static let browsers: Set<String> = chromiumBrowsers.union(otherBrowsers)

    /// Discord desktop clients.
    public static let discordBundleIDs: Set<String> = [
        "com.hnc.Discord",
        "com.hnc.DiscordPTB",
        "com.hnc.DiscordCanary",
    ]

    /// Known Electron apps (avoids hot-path `FileManager.fileExists` filesystem probes).
    public static let knownElectronBundleIDs: Set<String> = vsCodeFamilyEditors
        .union(discordBundleIDs)
        .union(electronTerminals)
        .union([
            "com.anthropic.claudefordesktop",
            "com.tinyspeck.slackmacgap",
            "com.figma.Desktop",
            "md.obsidian",
            "com.linear",
            "com.microsoft.teams2",
            "notion.id",
            "com.vng.zalo",
            "com.openai.codex",
        ])

    /// Spotlight & overlay search panel prefixes.
    public static let spotlightPrefixes: [String] = [
        "com.apple.Spotlight",
        "com.apple.campo",
    ]

    // MARK: - Helpers

    public static func isJetBrains(_ bundleID: String) -> Bool {
        bundleID.hasPrefix(jetBrainsPrefix) || bundleID == androidStudioBundleID
    }

    public static func isCodeApp(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return codeAppBundleIDs.contains(bundleID)
            || bundleID.hasPrefix(jetBrainsPrefix)
            || remoteBundleIDs.contains(bundleID)
    }

    public static func isSpotlight(_ bundleID: String) -> Bool {
        bundleID == "com.apple.systemuiserver" || spotlightPrefixes.contains { bundleID.hasPrefix($0) }
    }

    /// Cached/bundle-ID-only check for Discord (replaces uncached synchronous AX IPC on every Enter).
    public static func isDiscord(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        if discordBundleIDs.contains(bundleID) { return true }
        return bundleID.lowercased().contains("discord")
    }

    // MARK: - Profile Resolution

    /// Resolves the canonical injection profile for `bundleID` and optional AX `role` / `isProseMirror` state.
    ///
    /// - Parameters:
    ///   - bundleID: Owning application's bundle identifier.
    ///   - role: Focused element's `kAXRoleAttribute` if available (nil when AX skipped or unavailable).
    ///   - isProseMirror: Whether the focused `AXTextArea` has `ProseMirror` in `AXDOMClassList`.
    ///   - isOptInRemote: Whether the user explicitly opted into Vietnamese for this remote-desktop client.
    ///   - browserEditorMethod: Configured strategy for ProseMirror editors (defaults to `.selection`).
    public static func profile(
        bundleID: String,
        role: String? = nil,
        isProseMirror: Bool = false,
        isOptInRemote: Bool = false,
        browserEditorMethod: BrowserEditorInjection.Method = .selection
    ) -> AppInjectionProfile {
        // 1. iPhone Mirroring — always passthrough.
        if bundleID == "com.apple.ScreenContinuity" {
            return AppInjectionProfile(strategy: .passthrough, delays: (0, 0, 0), settle: 0, name: "pass:iphone")
        }

        // 2. Opt-in Remote Desktop — safe network-RTT delays instead of falling through to fast.
        if isOptInRemote && remoteBundleIDs.contains(bundleID) {
            return AppInjectionProfile(strategy: .slow, delays: (5000, 15000, 5000), settle: 5000, name: "slow:remote")
        }

        // 3. Autocomplete UI controls.
        if role == "AXComboBox" {
            return AppInjectionProfile(strategy: .selection, delays: (0, 0, 0), settle: 5000, name: "sel:combo")
        }
        if role == "AXSearchField" {
            return AppInjectionProfile(strategy: .selection, delays: (0, 0, 0), settle: 5000, name: "sel:search")
        }

        // 4. Spotlight — AX direct manipulation.
        if isSpotlight(bundleID) {
            return AppInjectionProfile(strategy: .axDirect, delays: (0, 0, 0), settle: 5000, name: "ax:spotlight")
        }

        // 5. Safari — address bar uses emptyCharPrefix, content areas use charByChar.
        if safariBrowsers.contains(bundleID) {
            if role == "AXTextField" {
                return AppInjectionProfile(strategy: .emptyCharPrefix, delays: (3000, 8000, 3000), settle: 5000, name: "emptyChar:safari")
            }
            // Content areas: 1 + 3 + 1 ms and a 1 ms settle (2026-12-06 webbench: p95 92 → 67 ms, same accuracy; with
            // no waits a restored English word doubled, "useruser", 8 times in 40).
            return AppInjectionProfile(strategy: .charByChar, delays: (1000, 3000, 1000), settle: 1000, name: "char:safari")
        }

        // 6. ProseMirror editors (both browsers AND Electron apps respect BrowserEditorInjection.method() uniformly).
        if isProseMirror {
            switch browserEditorMethod {
            case .fast:
                return AppInjectionProfile(strategy: .fast, delays: (3000, 8000, 3000), settle: 1000, name: "fast:prosemirror")
            case .slow:
                return AppInjectionProfile(strategy: .slow, delays: (8000, 25000, 8000), settle: 8000, name: "slow:prosemirror")
            case .charByChar:
                return AppInjectionProfile(strategy: .charByChar, delays: (3000, 8000, 3000), settle: 5000, name: "char:prosemirror")
            case .selection:
                return AppInjectionProfile(strategy: .selection, delays: (0, 0, 0), settle: 2000, name: "sel:prosemirror")
            case .emptyCharPrefix:
                break // fall through to browser / app rule
            }
        }

        // 7. Chromium & other browsers — preserve empirically proven emptyCharPrefix.
        if bundleID == "com.google.Chrome" { // measured with no waits, see InjectionTuning.tuning(for:bundleID:)
            // Page text areas (textarea, contenteditable) have no inline autocomplete to break, so the U+202F prefix and
            // its extra backspace only add two events the page re-renders for (2026-12-07: typing felt heavy in web
            // apps). Text fields keep it: the omnibox and page <input> autocomplete are both AXTextField.
            if role == "AXTextArea" {
                return AppInjectionProfile(strategy: .fast, delays: (0, 0, 0), settle: 0, name: "fast:chrome-area")
            }
            return AppInjectionProfile(strategy: .emptyCharPrefix, delays: (0, 0, 0), settle: 0, name: "emptyChar:browser")
        }
        if chromiumBrowsers.contains(bundleID) {
            return AppInjectionProfile(strategy: .emptyCharPrefix, delays: (1000, 2000, 1000), settle: 1000, name: "emptyChar:browser")
        }
        if otherBrowsers.contains(bundleID) {
            return AppInjectionProfile(strategy: .emptyCharPrefix, delays: (3000, 8000, 3000), settle: 5000, name: "emptyChar:browser")
        }

        // 8. JetBrains IDEs & Android Studio.
        if isJetBrains(bundleID) {
            if role == "AXTextField" {
                return AppInjectionProfile(strategy: .selection, delays: (0, 0, 0), settle: 2000, name: "sel:jb")
            }
            return AppInjectionProfile(strategy: .slow, delays: (3000, 8000, 3000), settle: 3000, name: "slow:jb")
        }

        // 9. VS Code family (VS Code, Insiders, VSCodium, Cursor, Windsurf, Antigravity, Kiro): Monaco took every edit
        //    with no waits (2026-12-06: 40 typed sentences at 15 ms in VS Code, Cursor and Kiro, output identical to
        //    the 1 + 3 + 1 ms waits and 1 ms settle). Terminal.app was not measured and keeps them.
        if vsCodeFamilyEditors.contains(bundleID) {
            return AppInjectionProfile(strategy: .slow, delays: (0, 0, 0), settle: 0, name: "slow:monaco")
        }
        if bundleID == "com.apple.Terminal" {
            return AppInjectionProfile(strategy: .slow, delays: (1000, 3000, 1000), settle: 1000, name: "slow:code")
        }

        // 10. GPU / modern terminals (Ghostty, iTerm2, Warp, Kitty, WezTerm, Alacritty, Rio).
        if gpuTerminals.contains(bundleID) {
            return AppInjectionProfile(strategy: .slow, delays: (2000, 6000, 2000), settle: 2000, name: "slow:terminal")
        }

        // 11. Electron/SSH terminals (Hyper, Tabby, Termius).
        if electronTerminals.contains(bundleID) {
            return AppInjectionProfile(strategy: .slow, delays: (3000, 8000, 3000), settle: 3000, name: "slow:terminal")
        }

        // 12. Modern native code editors (Zed, Sublime, Nova, BBEdit, Xcode).
        if bundleID == "dev.zed.Zed" || bundleID == "dev.zed.Zed-Preview" {
            return AppInjectionProfile(strategy: .slow, delays: (1500, 4000, 1500), settle: 1500, name: "slow:code")
        }
        // Xcode took every edit with no waits (2026-12-06: 40 typed sentences at 15 ms, output identical to the waits).
        if bundleID == "com.apple.dt.Xcode" {
            return AppInjectionProfile(strategy: .fast, delays: (0, 0, 0), settle: 0, name: "fast:xcode")
        }
        if nativeCodeEditors.contains(bundleID) {
            return AppInjectionProfile(strategy: .fast, delays: (1000, 3000, 1500), settle: 1000, name: "fast:code")
        }

        // 13. Claude Desktop (actual bundle ID `com.anthropic.claudefordesktop`).
        if bundleID == "com.anthropic.claudefordesktop" {
            return AppInjectionProfile(strategy: .slow, delays: (3000, 8000, 3000), settle: 3000, name: "slow:claude")
        }

        // 14. Notion (tuned down from 12/25/12+8 ms).
        if bundleID == "notion.id" {
            return AppInjectionProfile(strategy: .slow, delays: (4000, 10000, 4000), settle: 3000, name: "slow:notion")
        }

        // 15. Modern Electron productivity & chat apps.
        switch bundleID {
        case "com.tinyspeck.slackmacgap":
            return AppInjectionProfile(strategy: .slow, delays: (2000, 5000, 2000), settle: 2000, name: "slow:slack")
        case "com.hnc.Discord", "com.hnc.DiscordPTB", "com.hnc.DiscordCanary":
            return AppInjectionProfile(strategy: .slow, delays: (2000, 5000, 2000), settle: 2000, name: "slow:discord")
        case "com.figma.Desktop":
            return AppInjectionProfile(strategy: .slow, delays: (3000, 8000, 3000), settle: 3000, name: "slow:figma")
        case "md.obsidian":
            return AppInjectionProfile(strategy: .slow, delays: (1500, 4000, 1500), settle: 1500, name: "slow:obsidian")
        case "com.linear":
            return AppInjectionProfile(strategy: .slow, delays: (2000, 5000, 2000), settle: 2000, name: "slow:linear")
        case "com.microsoft.teams2":
            return AppInjectionProfile(strategy: .slow, delays: (3000, 8000, 3000), settle: 3000, name: "slow:teams")
        case "com.vng.zalo":
            return AppInjectionProfile(strategy: .slow, delays: (2000, 5000, 2000), settle: 2000, name: "slow:zalo")
        default:
            break
        }

        // 16. Microsoft Office suite. Word and Excel took every edit with no waits (2026-12-07: 40 typed sentences at
        //     15 ms in a blank document / cell, same output as 3 + 8 + 3 ms); the rest was not measured.
        switch bundleID {
        case "com.microsoft.Excel":
            return AppInjectionProfile(strategy: .slow, delays: (0, 0, 0), settle: 0, name: "slow:excel")
        case "com.microsoft.Word":
            return AppInjectionProfile(strategy: .slow, delays: (0, 0, 0), settle: 0, name: "slow:word")
        case "com.microsoft.Powerpoint":
            return AppInjectionProfile(strategy: .slow, delays: (3000, 8000, 3000), settle: 3000, name: "slow:powerpoint")
        case "com.microsoft.onenote.mac":
            return AppInjectionProfile(strategy: .slow, delays: (3000, 8000, 3000), settle: 3000, name: "slow:onenote")
        case "com.microsoft.Outlook":
            return AppInjectionProfile(strategy: .slow, delays: (5000, 12000, 5000), settle: 4000, name: "slow:outlook")
        default:
            break
        }

        // 17. Specialized apps (LaTeX, Caudex, Foxit, Adobe, Games).
        if bundleID == "texstudio" {
            return AppInjectionProfile(strategy: .charByChar, delays: (3000, 8000, 3000), settle: 5000, name: "char:texstudio")
        }
        if bundleID == "com.caudex.dev" {
            return AppInjectionProfile(strategy: .charByChar, delays: (5000, 15000, 5000), settle: 5000, name: "char:caudex")
        }
        if bundleID == "com.foxit-software.Foxit.PDF.Reader" {
            return AppInjectionProfile(strategy: .charByChar, delays: (0, 0, 0), settle: 5000, name: "char:foxit")
        }
        if bundleID.hasPrefix("com.adobe.") {
            return AppInjectionProfile(strategy: .charByChar, delays: (3000, 8000, 3000), settle: 5000, name: "char:adobe")
        }
        if bundleID.hasPrefix("com.riotgames") {
            return AppInjectionProfile(strategy: .syncProxy, delays: (0, 0, 0), settle: 1000, name: "sync:game")
        }

        // 18. AppKit text views measured to need no waits between the backspaces, the text and the next key.
        if zeroWaitApps.contains(bundleID) {
            return AppInjectionProfile(strategy: .fast, delays: (0, 0, 0), settle: 0, name: "fast:appkit")
        }

        // 19. Default fast profile.
        return AppInjectionProfile(strategy: .fast, delays: (1000, 3000, 1500), settle: 1000, name: "default")
    }
}

// MARK: - Pure UTF-16 Text Manipulation Helpers (Testable)

/// Pure UTF-16 text replacement math for `TextInjector.injectViaAX`.
///
/// Fixes two bugs in upstream Gõ Nhanh:
/// 1. Mid-text edits with `selection == 0` previously dropped `bs` chars from the END of `fullText` instead of
///    before `cursorUTF16`, duplicating the trailing suffix.
/// 2. NFC normalization was applied after computing `prefix.utf16.count`, causing cursor drift when the field
///    contained NFD combining marks.
public enum AXTextReplacement {
    public struct Result: Equatable {
        public let newText: String
        public let newCursorUTF16: Int
    }

    public static func apply(
        fullText: String,
        cursorUTF16: Int,
        selectionUTF16: Int,
        backspace: Int,
        insert: String
    ) -> Result {
        let utf16 = fullText.utf16
        let clampedCursor = max(0, min(cursorUTF16, utf16.count))
        let clampedSelection = max(0, min(selectionUTF16, utf16.count - clampedCursor))
        let cursorIdx = utf16.index(utf16.startIndex, offsetBy: clampedCursor)
        let selectionEndIdx = utf16.index(utf16.startIndex, offsetBy: clampedCursor + clampedSelection)

        // Always slice beforeCursor up to cursorIdx (never from end of fullText).
        let beforeCursor = fullText[..<cursorIdx]
        let keepCount = max(0, beforeCursor.count - max(0, backspace))
        let prefixEndIdx = beforeCursor.index(beforeCursor.startIndex, offsetBy: keepCount)
        let prefix = String(beforeCursor[..<prefixEndIdx])

        // Trailing autocomplete selection (cursor + selection == end) is discarded; mid-text text after selection is kept.
        let suffix: String
        if clampedSelection > 0 && (clampedCursor + clampedSelection) == utf16.count {
            suffix = ""
        } else {
            suffix = String(fullText[selectionEndIdx...])
        }

        let newText = (prefix + insert + suffix).precomposedStringWithCanonicalMapping
        let newCursorUTF16 = (prefix + insert).precomposedStringWithCanonicalMapping.utf16.count
        return Result(newText: newText, newCursorUTF16: newCursorUTF16)
    }
}

/// Pure word-restore extraction on a bounded UTF-16 window ending at the cursor (max ~32 UTF-16 code units).
///
/// Used by `getWordToRestoreOnBackspace()` under GoNhanh so it never copies the full document via `kAXValueAttribute`
/// and never indexes `Array(text)` with a UTF-16 offset.
public enum WordRestoreWindow {
    /// Maximum UTF-16 code units requested before the cursor via `kAXStringForRangeParameterizedAttribute`.
    public static let maxWindowUTF16 = 32

    /// Computes the UTF-16 range `[location, location + length)` immediately preceding `cursorUTF16`.
    public static func queryRange(cursorUTF16: Int) -> (location: Int, length: Int)? {
        guard cursorUTF16 > 0 else { return nil }
        let length = min(cursorUTF16, maxWindowUTF16)
        return (location: cursorUTF16 - length, length: length)
    }

    /// Extracts the Vietnamese/ASCII word immediately before a single trailing space/punctuation in `windowText`.
    /// Returns nil unless `windowText` ends with exactly one whitespace/punctuation character preceded by a word.
    public static func extractWord(fromWindow windowText: String) -> String? {
        guard !windowText.isEmpty else { return nil }
        let chars = Array(windowText)
        let last = chars[chars.count - 1]
        guard last.isWhitespace || last.isPunctuation else { return nil }

        let wordEnd = chars.count - 1
        guard wordEnd > 0 else { return nil }
        // Only restore when deleting the LAST space/punctuation directly after the word.
        if chars[wordEnd - 1].isWhitespace || chars[wordEnd - 1].isPunctuation {
            return nil
        }

        var wordStart = wordEnd
        while wordStart > 0, !chars[wordStart - 1].isWhitespace, !chars[wordStart - 1].isPunctuation {
            wordStart -= 1
        }
        let word = String(chars[wordStart ..< wordEnd])
        guard !word.isEmpty else { return nil }

        let hasVietnameseDiacritics = word.contains { c in
            c.unicodeScalars.first.map { $0.value >= 0x00C0 && $0.value <= 0x1EF9 } ?? false
        }
        let isPureASCIILetters = word.allSatisfy { $0.isLetter && $0.isASCII }
        return (hasVietnameseDiacritics || isPureASCIILetters) ? word : nil
    }
}
