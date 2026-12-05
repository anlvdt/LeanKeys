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

/// Compact 3-tab macOS Preferences window: unified transparent-titlebar tab strip, native content surface,
/// and a quiet 40pt footer holding app badge/version, `Nâng cao…` sheet trigger, and `ⓘ` About popover.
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
    @State private var aboutHovered = false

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
            Divider().opacity(0.75)

            Group {
                if selected == .snippets {
                    pageViews[.snippets, default: AnyView(EmptyView())]
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: LeanMetrics.sectionSpacing) {
                            if selected == .typing {
                                SystemConflictBannerView(style: .banner)
                                    .padding(.horizontal, LeanMetrics.pageHorizontalPadding)
                                    .padding(.top, 14)
                            }
                            pageViews[selected, default: AnyView(EmptyView())]
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(NSColor.windowBackgroundColor))

            Divider().opacity(0.75)
            footerBar
        }
        .frame(
            minWidth: LeanMetrics.windowMinWidth,
            idealWidth: LeanMetrics.windowWidth,
            minHeight: LeanMetrics.windowMinHeight,
            idealHeight: LeanMetrics.windowHeight
        )
        .sheet(isPresented: $showAdvanced) {
            advanced
                .frame(width: LeanMetrics.advancedSheetWidth, height: LeanMetrics.advancedSheetHeight)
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
        HStack(spacing: 8) {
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
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Image(nsImage: logo)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .accessibilityHidden(true)
            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(NSColor.labelColor).opacity(0.85))
            badge
            Spacer()
            Button("Nâng cao…") { showAdvanced = true }
                .controlSize(.small)
            Button {
                showAbout.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 13.5))
                    .foregroundColor(Color(NSColor.secondaryLabelColor))
                    .frame(width: 24, height: 24)
                    .background(
                        Circle().fill(aboutHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            }
            .buttonStyle(.borderless)
            .onHover { aboutHovered = $0 }
            .help("Giới thiệu \(name)")
            .accessibilityLabel(Text("Giới thiệu \(name)"))
            .popover(isPresented: $showAbout, arrowEdge: .top) {
                about
            }
        }
        .padding(.horizontal, LeanMetrics.pageHorizontalPadding)
        .frame(height: 40)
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
                    .font(.system(size: 15.5, weight: isSelected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .medium : .regular))
            }
            .foregroundColor(isSelected ? .accentColor : Color(NSColor.secondaryLabelColor))
            .frame(width: 76)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected
                        ? Color.primary.opacity(0.075)
                        : (hovered ? Color.primary.opacity(0.04) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? Color.primary.opacity(0.08) : Color.clear, lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
