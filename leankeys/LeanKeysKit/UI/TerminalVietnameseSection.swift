import AppKit
import SwiftUI

/// Nâng cao card: the terminals the user types Vietnamese in (spec 2026-11-24-terminal-vietnamese). Every terminal
/// passes keys straight through by default (ruling R22); a terminal switched on here types like any app, but stays in
/// `CodeApps`.
public struct TerminalVietnameseSection: View {
    static let title = "Gõ tiếng Việt trong Terminal"
    static let note = "Tắt tiếng Việt trước khi gõ mật khẩu (sudo, ssh)."

    /// The terminals in `AppCompatibilityRegistry.terminals` that `appURL` finds installed, with their names, sorted by name.
    static func installedTerminals(appURL: (String) -> URL?) -> [(bundleID: String, name: String)] {
        VietnameseAppsCard.installed(AppCompatibilityRegistry.terminals, appURL: appURL)
    }

    private let onChange: () -> Void

    /// `onChange` runs after each switch: the app drops its cached pass-through decision so the change applies now.
    public init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    public var body: some View {
        VietnameseAppsCard(
            title: Self.title, note: Self.note,
            apps: InstalledAppURLCache.cachedInstalled(AppCompatibilityRegistry.terminals, cacheKey: "terminals"),
            chosen: { KeyPassthrough.vietnameseTerminals() },
            set: { on, id in KeyPassthrough.setVietnamese(on, terminal: id) },
            onChange: onChange)
    }
}

/// Nâng cao card: the remote-control clients and virtual machines the user types Vietnamese in (spec 18, 2026-12-01).
/// Every one passes keys straight through by default, so the other computer's input method composes; one switched on
/// here composes on this Mac instead, for a computer with no Vietnamese input method. It stays in `CodeApps.contains`,
/// so nothing typed there is learned or capitalised.
public struct RemoteVietnameseSection: View {
    static let title = "Gõ tiếng Việt khi điều khiển máy khác"
    static let note = "Bật khi máy đích chưa có bộ gõ tiếng Việt (tắt bộ gõ ở máy đích để tránh lặp dấu, và chuyển sang English trước khi nhập mật khẩu)."

    /// The apps in `KeyPassthrough.remoteBundleIDs` that `appURL` finds installed, with their names, sorted by name.
    static func installedRemotes(appURL: (String) -> URL?) -> [(bundleID: String, name: String)] {
        VietnameseAppsCard.installed(KeyPassthrough.remoteBundleIDs, appURL: appURL)
    }

    private let onChange: () -> Void

    /// `onChange` runs after each switch: the app drops its cached pass-through decision so the change applies now.
    public init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    public var body: some View {
        VietnameseAppsCard(
            title: Self.title, note: Self.note,
            apps: InstalledAppURLCache.cachedInstalled(KeyPassthrough.remoteBundleIDs, cacheKey: "remotes"),
            chosen: { KeyPassthrough.vietnameseRemotes() },
            set: { on, id in KeyPassthrough.setVietnamese(on, remote: id) },
            onChange: onChange)
    }
}

/// Short-TTL cache for LaunchServices lookups so SwiftUI body re-renders don't scan ~40 bundle IDs on every tick.
private enum InstalledAppURLCache {
    private struct Entry {
        let timestamp: CFAbsoluteTime
        let apps: [(bundleID: String, name: String)]
    }
    private static let ttl: CFAbsoluteTime = 10.0
    private static let lock = NSLock()
    private static var entries: [String: Entry] = [:]

    static func cachedInstalled(_ ids: Set<String>, cacheKey: String) -> [(bundleID: String, name: String)] {
        let now = CFAbsoluteTimeGetCurrent()
        if let entry = lock.withLock({ entries[cacheKey] }), now - entry.timestamp < ttl {
            return entry.apps
        }
        let scanned = VietnameseAppsCard.installed(ids) { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        lock.withLock { entries[cacheKey] = Entry(timestamp: now, apps: scanned) }
        return scanned
    }
}

/// The Form section both draw: a header, one switch per installed app, the warning under them. With one installed app
/// it is a single row ("Gõ tiếng Việt trong <app>") and no header, so the header and the row don't repeat each other.
/// Hidden when none is installed.
struct VietnameseAppsCard: View {
    /// The apps of `ids` that `appURL` finds installed, with their names, sorted by name.
    static func installed(_ ids: Set<String>, appURL: (String) -> URL?) -> [(bundleID: String, name: String)] {
        ids.compactMap { id -> (bundleID: String, name: String)? in
            guard let url = appURL(id) else { return nil }
            let info = Bundle(url: url)?.infoDictionary
            let name = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String)
                ?? url.deletingPathExtension().lastPathComponent
            return (id, name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    let title: String
    let note: String
    let apps: [(bundleID: String, name: String)]
    let chosenNow: () -> Set<String>
    let set: (Bool, String) -> Void
    let onChange: () -> Void
    @State private var chosen: Set<String>

    init(title: String, note: String, apps: [(bundleID: String, name: String)], chosen: @escaping () -> Set<String>,
         set: @escaping (Bool, String) -> Void, onChange: @escaping () -> Void) {
        self.title = title
        self.note = note
        self.apps = apps
        chosenNow = chosen
        self.set = set
        self.onChange = onChange
        _chosen = State(initialValue: chosen())
    }

    /// The row label for an app: its name in a list, a full sentence when it is the only one.
    static func rowLabel(_ name: String, count: Int) -> String {
        count == 1 ? "Gõ tiếng Việt trong \(name)" : name
    }

    var body: some View {
        if apps.count == 1, let app = apps.first {
            Section {
                row(app)
            } footer: {
                footer
            }
        } else if !apps.isEmpty {
            Section {
                ForEach(apps, id: \.bundleID) { app in
                    row(app)
                }
            } header: {
                Text(title).leanHeader()
            } footer: {
                footer
            }
        }
    }

    /// Read before an app is switched on.
    private var footer: some View {
        Text(note).leanSecondary().fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ app: (bundleID: String, name: String)) -> some View {
        Toggle(Self.rowLabel(app.name, count: apps.count), isOn: Binding(
            get: { chosen.contains(app.bundleID) },
            set: { on in
                set(on, app.bundleID)
                chosen = chosenNow()
                onChange()
            }))
            .toggleStyle(.leanSwitch)
            .accessibilityLabel(Text("\(title): \(app.name)"))
    }
}
