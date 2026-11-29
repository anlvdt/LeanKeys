import AppKit
import Foundation

/// Terminals and code editors: apps where typed text is code or a command. There `\` before Enter is meant
/// (spec 17.2), and case matters (a branch, a path, an identifier), so nothing is capitalised (spec 17.1, ruling R12).
/// The one list both features read. JetBrains IDEs match by prefix.
public enum CodeApps {
    /// Terminals. `KeyPassthrough` passes every key through there (ruling R22) and `Exclusions.defaultBundleIDs`
    /// reads the whole list (passwords are typed there without a secure field), so the lists never drift apart.
    public static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "dev.warp.Warp-Preview",
        "com.mitchellh.ghostty", "org.alacritty", "io.alacritty", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
        "co.zeit.hyper", "org.tabby",
    ]
    public static let bundleIDs: Set<String> = terminals.union([
        // Code editors.
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92", "com.todesktop.cursor",
        "com.exafunction.windsurf", "dev.zed.Zed", "dev.zed.Zed-Preview", "com.apple.dt.Xcode", "com.sublimetext.4",
        "com.sublimetext.3", "com.panic.Nova", "com.barebones.bbedit", "com.google.android.studio",
    ]).union(vsCodeFamilyBundleIDs)
    static let bundlePrefix = "com.jetbrains."

    /// VS Code and its forks known by ID (Monaco editor, Electron). The marker check (`isVSCodeFamily`) also finds
    /// forks not listed here. Qoder ships its workbench inside app.asar, so it has no marker and is listed.
    public static let vsCodeFamilyBundleIDs: Set<String> = [
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.visualstudio.code.oss", "com.vscodium",
        "com.todesktop.230313mzl4w4u92", // Cursor (Gõ Nhanh's detection calls it "slow:claude")
        "com.exafunction.windsurf", "dev.kiro.desktop", "com.qoder.app", "com.google.antigravity-ide",
    ]

    public static func contains(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleIDs.contains(bundleID) || bundleID.hasPrefix(bundlePrefix) || isVSCodeFamily(bundleID)
    }

    private static let familyLock = NSLock()
    private static var familyCache: [String: Bool] = [:]

    /// VS Code or a fork of it: listed, or an app carrying VS Code's workbench (`Contents/Resources/app/product.json`
    /// and `out/vs`; seen in VS Code, Cursor, Kiro, Antigravity IDE on 2026-11-29). Cached per bundle ID, so the
    /// bundle is looked up once per app.
    public static func isVSCodeFamily(_ bundleID: String) -> Bool {
        if vsCodeFamilyBundleIDs.contains(bundleID) { return true }
        if let known = familyLock.withLock({ familyCache[bundleID] }) { return known }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let found = url.map(hasVSCodeWorkbench(appURL:)) ?? false
        familyLock.withLock { familyCache[bundleID] = found }
        return found
    }

    static func hasVSCodeWorkbench(appURL: URL) -> Bool {
        let app = appURL.appendingPathComponent("Contents/Resources/app")
        let fm = FileManager.default
        return fm.fileExists(atPath: app.appendingPathComponent("product.json").path)
            && fm.fileExists(atPath: app.appendingPathComponent("out/vs").path)
    }
}
