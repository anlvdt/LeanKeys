import AppKit
import Foundation

/// What an app is built on, read from its bundle (not its name): Electron apps and Chromium browsers rename their
/// frameworks, so a list of names misses them. Codex ships Electron as `Codex Framework.framework`; a Chromium
/// browser missing from Gõ Nhanh's list (Cốc Cốc, for one) got the default method in its address bar.
/// Measured on 2026-11-29: Codex, Claude, Cursor, VS Code and Antigravity have `ElectronAsarIntegrity` in their
/// Info.plist, Chrome does not; Chrome's helper is `Google Chrome Helper (Renderer).app`, Codex's `Codex (Renderer).app`.
public enum AppKind {
    /// Electron: Electron's own framework, or the asar integrity key Electron writes into every packaged app.
    public static func isElectron(appURL: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: appURL.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path) {
            return true
        }
        return info(appURL)?["ElectronAsarIntegrity"] != nil
    }

    /// A Chromium web browser: a Chromium renderer helper, a handler for http(s) links, and not Electron (an
    /// Electron app may also open links, as Codex does).
    public static func isChromiumBrowser(appURL: URL) -> Bool {
        guard !isElectron(appURL: appURL), hasRendererHelper(appURL: appURL), let info = info(appURL) else { return false }
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = types.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }.map { $0.lowercased() }
        return schemes.contains("http") || schemes.contains("https")
    }

    static func hasRendererHelper(appURL: URL) -> Bool {
        let fm = FileManager.default
        let frameworks = appURL.appendingPathComponent("Contents/Frameworks")
        let isRenderer: (String) -> Bool = { $0.hasSuffix("(Renderer).app") }
        let top = (try? fm.contentsOfDirectory(atPath: frameworks.path)) ?? []
        if top.contains(where: isRenderer) { return true }
        for framework in top where framework.hasSuffix(".framework") {
            let versions = frameworks.appendingPathComponent(framework).appendingPathComponent("Versions")
            for version in (try? fm.contentsOfDirectory(atPath: versions.path)) ?? [] {
                let helpers = versions.appendingPathComponent(version).appendingPathComponent("Helpers")
                if ((try? fm.contentsOfDirectory(atPath: helpers.path)) ?? []).contains(where: isRenderer) { return true }
            }
        }
        return false
    }

    private static func info(_ appURL: URL) -> [String: Any]? {
        NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
    }

    // MARK: Cached per bundle ID

    private static let lock = NSLock()
    private static var electron: [String: Bool] = [:]
    private static var browser: [String: Bool] = [:]

    public static func isElectron(bundleID: String) -> Bool {
        cached(&electron, bundleID) { isElectron(appURL: $0) }
    }

    public static func isChromiumBrowser(bundleID: String) -> Bool {
        cached(&browser, bundleID) { isChromiumBrowser(appURL: $0) }
    }

    private static func cached(_ cache: inout [String: Bool], _ bundleID: String, _ check: (URL) -> Bool) -> Bool {
        lock.lock()
        if let known = cache[bundleID] { lock.unlock(); return known }
        lock.unlock()
        let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(check) ?? false
        lock.lock(); cache[bundleID] = found; lock.unlock()
        return found
    }
}
