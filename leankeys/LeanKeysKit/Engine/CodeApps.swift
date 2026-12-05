import Foundation

/// Terminals and code editors: apps where typed text is code or a command.
/// Thin delegating wrapper over `AppCompatibilityRegistry` kept for backward compatibility with existing callers/tests.
public enum CodeApps {
    /// Terminals listed in `Exclusions.defaultBundleIDs` (every ID here has a display name in `Exclusions`).
    /// Full terminal detection (including Rio, Termius) lives in `AppCompatibilityRegistry.terminals`.
    public static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "dev.warp.Warp-Preview",
        "com.mitchellh.ghostty", "org.alacritty", "io.alacritty", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
        "co.zeit.hyper", "org.tabby",
    ]

    /// Code apps listed in `Exclusions.defaultBundleIDs` (subset of `AppCompatibilityRegistry.codeAppBundleIDs` with display names).
    public static let bundleIDs: Set<String> = terminals.union([
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92", "com.todesktop.cursor",
        "com.exafunction.windsurf", "dev.zed.Zed", "dev.zed.Zed-Preview", "com.apple.dt.Xcode", "com.sublimetext.4",
        "com.sublimetext.3", "com.panic.Nova", "com.barebones.bbedit", "com.google.android.studio",
    ])

    static var bundlePrefix: String { AppCompatibilityRegistry.jetBrainsPrefix }

    /// True for all terminals, code editors, JetBrains IDEs, and remote-control clients/VMs in `AppCompatibilityRegistry`.
    public static func contains(_ bundleID: String?) -> Bool {
        AppCompatibilityRegistry.isCodeApp(bundleID)
    }
}
