import AppKit
import Combine
import SwiftUI

/// The three top-level tabs of LeanKeys' compact Preferences window (no sidebar).
public enum SettingsPage: CaseIterable {
    case typing, snippets, apps

    public var title: String {
        switch self {
        case .typing: return "Gõ"
        case .snippets: return "Gõ tắt"
        case .apps: return "Ứng dụng"
        }
    }

    public var symbol: String {
        switch self {
        case .typing: return "keyboard"
        case .snippets: return "text.badge.plus"
        case .apps: return "square.grid.2x2"
        }
    }

    /// Maps legacy `NavigationPage` raw strings so existing callers land on a valid tab.
    public init?(legacyRawValue: String) {
        switch legacyRawValue {
        case "Cài đặt", "Nâng cao", "Giới thiệu": self = .typing
        default: return nil
        }
    }
}

/// Optional secondary requests sent to `SettingsRootView` (opening the Advanced sheet or About popover).
public enum SettingsSecondaryAction: Equatable {
    case page(SettingsPage)
    case openAdvanced
    case openAbout
}

/// Compact 3-tab macOS Preferences window: top icon+label tab bar, native content area, and a quiet footer
/// holding version/update status, `Nâng cao…` sheet trigger, and `ⓘ` About popover.
public struct SettingsRootView: View {
    private let logo: NSImage
    private let name: String
    private let version: String
    private let badge: AnyView
    private let pageViews: [SettingsPage: AnyView]
    private let advanced: AnyView
    private let about: AnyView
    private let requests: AnyPublisher<SettingsSecondaryAction, Never>

    @State private var selected: SettingsPage = .typing
    @State private var showAdvanced = false
    @State private var showAbout = false

    public init(
        logo: NSImage,
        name: String,
        version: String,
        badge: AnyView,
        typing: AnyView,
        snippets: AnyView,
        apps: AnyView,
        advanced: AnyView,
        about: AnyView,
        requests: AnyPublisher<SettingsSecondaryAction, Never> = Empty().eraseToAnyPublisher()
    ) {
        self.logo = logo
        self.name = name
        self.version = version
        self.badge = badge
        self.pageViews = [
            .typing: typing,
            .snippets: snippets,
            .apps: apps,
        ]
        self.advanced = advanced
        self.about = about
        self.requests = requests
    }

    public var body: some View {
        VStack(spacing: 0) {
            topTabBar
            Divider()

            Group {
                if selected == .snippets {
                    pageViews[.snippets, default: AnyView(EmptyView())]
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 12) {
                            if selected == .typing {
                                SystemConflictBannerView(style: .banner)
                                    .padding(.horizontal, 16)
                                    .padding(.top, 12)
                            }
                            pageViews[selected, default: AnyView(EmptyView())]
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()
            footerBar
        }
        .frame(minWidth: 500, idealWidth: 520, minHeight: 420, idealHeight: 460)
        .sheet(isPresented: $showAdvanced) {
            advanced
                .frame(width: 480, height: 460)
        }
        .onReceive(requests) { action in
            switch action {
            case let .page(page):
                selected = page
            case .openAdvanced:
                showAdvanced = true
            case .openAbout:
                showAbout = true
            }
        }
    }

    private var topTabBar: some View {
        HStack(spacing: 6) {
            ForEach(SettingsPage.allCases, id: \.self) { page in
                TopTabButton(
                    title: page.title,
                    symbol: page.symbol,
                    isSelected: selected == page
                ) {
                    selected = page
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Image(nsImage: logo)
                .resizable()
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(Color(NSColor.secondaryLabelColor))
            badge
            Spacer()
            Button("Nâng cao…") { showAdvanced = true }
                .controlSize(.small)
            Button {
                showAbout.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 13))
                    .foregroundColor(Color(NSColor.secondaryLabelColor))
            }
            .buttonStyle(.borderless)
            .help("Giới thiệu \(name)")
            .accessibilityLabel(Text("Giới thiệu \(name)"))
            .popover(isPresented: $showAbout, arrowEdge: .top) {
                about
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color(NSColor.windowBackgroundColor))
    }
}

private struct TopTabButton: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .medium : .regular))
            }
            .foregroundColor(isSelected ? .accentColor : Color(NSColor.secondaryLabelColor))
            .frame(minWidth: 74)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected
                        ? Color.accentColor.opacity(0.13)
                        : (hovered ? Color(NSColor.controlBackgroundColor).opacity(0.6) : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
