import AppKit
import SwiftUI

/// Nâng cao card: the terminals the user types Vietnamese in (spec 2026-11-24-terminal-vietnamese). Every terminal
/// passes keys straight through by default (ruling R22); a terminal switched on here types like any app, but stays in
/// `CodeApps`, so nothing typed there is learned or capitalised. Looks like `UndoLearningSection`'s card.
public struct TerminalVietnameseSection: View {
    static let title = "Gõ tiếng Việt trong terminal"
    static let note = "Chuyển sang English trước khi gõ mật khẩu (sudo, ssh): LeanKeys không biết lúc nào terminal hỏi mật khẩu. Thứ gõ trong terminal không bao giờ được học."

    /// The terminals in `CodeApps.terminals` that `appURL` finds installed, with their names, sorted by name.
    static func installedTerminals(appURL: (String) -> URL?) -> [(bundleID: String, name: String)] {
        VietnameseAppsCard.installed(CodeApps.terminals, appURL: appURL)
    }

    private let onChange: () -> Void

    /// `onChange` runs after each switch: the app drops its cached pass-through decision so the change applies now.
    public init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    public var body: some View {
        VietnameseAppsCard(
            title: Self.title, note: Self.note,
            apps: Self.installedTerminals { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) },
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
    static let title = "Gõ tiếng Việt khi điều khiển từ xa"
    static let note = "Bật khi máy bên kia không có bộ gõ tiếng Việt, và tắt bộ gõ bên đó để không bị bỏ dấu hai lần. Chuyển sang English trước khi gõ mật khẩu: LeanKeys không thấy ô mật khẩu ở máy bên kia. Có app chỉ chuyển phím thật, không chuyển chữ có dấu: nếu chữ ra sai, tắt app đó ở đây. Thứ gõ ở đây không bao giờ được học."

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
            apps: Self.installedRemotes { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) },
            chosen: { KeyPassthrough.vietnameseRemotes() },
            set: { on, id in KeyPassthrough.setVietnamese(on, remote: id) },
            onChange: onChange)
    }
}

/// The card both sections draw: a title, the warning, then one switch per installed app. Hidden when none is installed.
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

    var body: some View {
        if !apps.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                // The warning first: it is read before an app is switched on.
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(Color(NSColor.secondaryLabelColor))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                ForEach(Array(apps.enumerated()), id: \.element.bundleID) { index, app in
                    if index > 0 { Divider().padding(.leading, 12) }
                    row(app)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor).opacity(0.5)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(NSColor.separatorColor).opacity(0.5), lineWidth: 0.5))
        }
    }

    private func row(_ app: (bundleID: String, name: String)) -> some View {
        HStack {
            Text(app.name).font(.system(size: 13))
            Spacer()
            Toggle("", isOn: Binding(
                get: { chosen.contains(app.bundleID) },
                set: { on in
                    set(on, app.bundleID)
                    chosen = chosenNow()
                    onChange()
                }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .accessibilityLabel(Text("\(title): \(app.name)"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
