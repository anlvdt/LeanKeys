import AppKit
import Combine
import SwiftUI

/// The four toolbar tabs of LeanKeys' Preferences window, as in Rectangle, Maccy or Safari. There is no Advanced page:
/// every automatic fix and rarely used switch was removed on 2026-12-07, and the debug log sits on About.
public enum SettingsPage: CaseIterable {
    case typing, snippets, apps, about

    public var title: String {
        switch self {
        case .typing: return "Gõ"
        case .snippets: return "Gõ tắt"
        case .apps: return "Ứng dụng"
        case .about: return "Giới thiệu"
        }
    }

    public var symbol: String {
        switch self {
        case .typing: return "keyboard"
        case .snippets: return "text.badge.plus"
        case .apps: return "square.grid.2x2"
        case .about: return "info.circle"
        }
    }

    /// The toolbar image. Gõ shows the menu bar's V key, so the tab and the status item are one
    /// sign; the other tabs use SF Symbols.
    public var image: NSImage? {
        if self == .typing { return MenuBarStatusIcon.image(text: "V", active: true) }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    }

    /// Content height of the tab, footer included. The window keeps one width and takes this height on each tab,
    /// as macOS Preferences windows do, so no tab shows a large empty area.
    public var height: CGFloat {
        switch self {
        case .typing: return 612
        case .snippets: return 430
        case .apps: return 680
        case .about: return 520
        }
    }

    /// About shows the version itself; every other tab ends with the version and update footer.
    /// No tab has a footer: the version and the update button live in Giới thiệu, so every tab gives its whole height
    /// to its settings.
    public var showsFooter: Bool { false }

    /// Maps legacy `NavigationPage` raw strings so existing callers land on a valid tab.
    public init?(legacyRawValue: String) {
        switch legacyRawValue {
        case "Cài đặt", "Nâng cao": self = .typing
        case "Giới thiệu": self = .about
        default: return nil
        }
    }
}

/// Requests sent to the Settings window from the menu: open a tab.
public enum SettingsSecondaryAction: Equatable {
    case page(SettingsPage)
}

/// The Preferences window: native toolbar tabs (as in Finder, Safari, Maccy or Rectangle), one width, each tab its
/// own height. The version and update state are in Giới thiệu.
public final class SettingsTabController: NSTabViewController {
    public struct Content {
        public let typing: AnyView
        public let snippets: AnyView
        public let apps: AnyView
        public let about: AnyView
        public let versionBadge: AnyView

        public init(typing: AnyView, snippets: AnyView, apps: AnyView,
                    about: AnyView, versionBadge: AnyView) {
            self.typing = typing
            self.snippets = snippets
            self.apps = apps
            self.about = about
            self.versionBadge = versionBadge
        }

        func view(for page: SettingsPage) -> AnyView {
            switch page {
            case .typing: return typing
            case .snippets: return snippets
            case .apps: return apps
            case .about: return about
            }
        }
    }

    private let content: Content
    private var requestSubscription: AnyCancellable?

    public init(content: Content, requests: AnyPublisher<SettingsSecondaryAction, Never>) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        canPropagateSelectedChildViewControllerTitle = true
        transitionOptions = [.allowUserInteraction]
        for page in SettingsPage.allCases {
            addTabViewItem(makeItem(page))
        }
        requestSubscription = requests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handle($0) }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("init(coder:) is not used") }

    /// A titled, closable window holding the controller, sized to the first tab. Its title is the selected tab's name;
    /// `title` names the window in the Window menu and Mission Control until a tab is chosen.
    public func makeWindow(title: String) -> NSWindow {
        let window = NSWindow(contentViewController: self)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.title = SettingsPage.allCases[max(selectedTabViewItemIndex, 0)].title
        window.miniwindowTitle = title
        window.setContentSize(NSSize(width: LeanMetrics.windowWidth, height: SettingsPage.typing.height))
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    /// One tab's content (page and footer) outside a window, for review images.
    public static func pagePreview(_ page: SettingsPage, content: Content) -> some View {
        SettingsPageContainer(page: content.view(for: page), versionBadge: page.showsFooter ? content.versionBadge : nil)
    }

    public func select(_ page: SettingsPage) {
        guard let index = SettingsPage.allCases.firstIndex(of: page) else { return }
        selectedTabViewItemIndex = index
    }

    override public func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        guard let item, let index = tabView.tabViewItems.firstIndex(of: item) else { return }
        resizeWindow(toContentHeight: SettingsPage.allCases[index].height)
    }

    private func makeItem(_ page: SettingsPage) -> NSTabViewItem {
        let root = SettingsPageContainer(
            page: content.view(for: page),
            versionBadge: page.showsFooter ? content.versionBadge : nil
        )
        let host = NSHostingController(rootView: root)
        host.title = page.title // the window title follows the selected tab, as in macOS Preferences windows
        // resizeWindow sizes the window. Left at the default, SwiftUI also pushed each tab's min/max size into the
        // window during that animated resize, until AppKit threw on too many constraint passes (crash, 1.20).
        host.sizingOptions = []
        host.preferredContentSize = NSSize(width: LeanMetrics.windowWidth, height: page.height)
        let item = NSTabViewItem(viewController: host)
        item.label = page.title
        item.image = page.image
        return item
    }

    private func handle(_ action: SettingsSecondaryAction) {
        switch action {
        case let .page(page): select(page)
        }
    }

    /// Keeps the window's top edge in place while its height follows the selected tab.
    private func resizeWindow(toContentHeight height: CGFloat) {
        guard let window = view.window else { return }
        let content = NSRect(x: 0, y: 0, width: LeanMetrics.windowWidth, height: height)
        var frame = window.frameRect(forContentRect: content)
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true, animate: window.isVisible)
    }
}

/// One tab: the page (a grouped `Form`), then a hairline and the version footer, except on About.
struct SettingsPageContainer: View {
    let page: AnyView
    let versionBadge: AnyView?

    var body: some View {
        VStack(spacing: 0) {
            page.frame(maxWidth: .infinity, maxHeight: .infinity).leanPageFont().tint(LeanBrand.slate)
            if let versionBadge {
                Divider()
                SettingsFooter(versionBadge: versionBadge)
            }
        }
        .background(Color(NSColor.windowBackgroundColor))
    }
}

/// Version and update state. Nothing else.
struct SettingsFooter: View {
    let versionBadge: AnyView

    var body: some View {
        HStack(spacing: 6) {
            versionBadge
            Spacer()
        }
        .controlSize(.small)
        .padding(.horizontal, 20)
        .frame(height: 44)
    }
}
