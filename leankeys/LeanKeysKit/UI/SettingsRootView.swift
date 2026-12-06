import AppKit
import Combine
import SwiftUI

/// The three top-level tabs of LeanKeys' Preferences window.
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

    /// Content height of the tab, footer included. The window keeps one width and takes this height on each tab,
    /// as macOS Preferences windows do, so no tab shows a large empty area.
    public var height: CGFloat {
        switch self {
        case .typing: return 680
        case .snippets: return 470
        case .apps: return 500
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

/// Optional secondary requests sent to the Settings window (opening a tab, the Advanced sheet or About).
public enum SettingsSecondaryAction: Equatable {
    case page(SettingsPage)
    case openAdvanced
    case openAbout
}

/// The Preferences window: native toolbar tabs (as in Finder, Safari, Maccy or Rectangle), one width, each tab its
/// own height, and a quiet footer with the version and "Nâng cao…". The Advanced page and About open as sheets.
public final class SettingsTabController: NSTabViewController {
    public struct Content {
        public let typing: AnyView
        public let snippets: AnyView
        public let apps: AnyView
        /// Builds the Advanced page; call the closure it is given to close the sheet.
        public let advanced: (_ close: @escaping () -> Void) -> AnyView
        public let about: AnyView
        public let versionBadge: AnyView

        public init(typing: AnyView, snippets: AnyView, apps: AnyView,
                    advanced: @escaping (_ close: @escaping () -> Void) -> AnyView,
                    about: AnyView, versionBadge: AnyView) {
            self.typing = typing
            self.snippets = snippets
            self.apps = apps
            self.advanced = advanced
            self.about = about
            self.versionBadge = versionBadge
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
    public static func pagePreview(_ page: AnyView, content: Content) -> some View {
        SettingsPageContainer(page: page, versionBadge: content.versionBadge, about: content.about, openAdvanced: {})
    }

    public func select(_ page: SettingsPage) {
        guard let index = SettingsPage.allCases.firstIndex(of: page) else { return }
        selectedTabViewItemIndex = index
    }

    public func presentAdvanced() {
        presentSheet { [content] close in
            content.advanced(close)
                .frame(width: LeanMetrics.advancedSheetWidth, height: LeanMetrics.advancedSheetHeight)
        }
    }

    public func presentAbout() {
        presentSheet { [content] close in
            VStack(spacing: 0) {
                content.about
                Button("Đóng", action: close)
                    .keyboardShortcut(.cancelAction)
                    .padding(.bottom, 16)
            }
        }
    }

    override public func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        guard let item, let index = tabView.tabViewItems.firstIndex(of: item) else { return }
        resizeWindow(toContentHeight: SettingsPage.allCases[index].height)
    }

    private func makeItem(_ page: SettingsPage) -> NSTabViewItem {
        let pageView: AnyView
        switch page {
        case .typing: pageView = content.typing
        case .snippets: pageView = content.snippets
        case .apps: pageView = content.apps
        }
        let root = SettingsPageContainer(
            page: pageView,
            versionBadge: content.versionBadge,
            about: content.about,
            openAdvanced: { [weak self] in self?.presentAdvanced() }
        )
        let host = NSHostingController(rootView: root)
        host.title = page.title // the window title follows the selected tab, as in macOS Preferences windows
        host.preferredContentSize = NSSize(width: LeanMetrics.windowWidth, height: page.height)
        let item = NSTabViewItem(viewController: host)
        item.label = page.title
        item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: page.title)
        return item
    }

    private func handle(_ action: SettingsSecondaryAction) {
        switch action {
        case let .page(page): select(page)
        case .openAdvanced: presentAdvanced()
        case .openAbout: presentAbout()
        }
    }

    private func presentSheet<V: View>(_ build: (@escaping () -> Void) -> V) {
        guard presentedViewControllers?.isEmpty ?? true else { return }
        var sheet: NSViewController?
        let host = NSHostingController(rootView: build { [weak self] in
            if let sheet { self?.dismiss(sheet) }
        })
        sheet = host
        presentAsSheet(host)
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

/// One tab: the page (a grouped `Form`), a hairline, and the footer.
struct SettingsPageContainer: View {
    let page: AnyView
    let versionBadge: AnyView
    let about: AnyView
    let openAdvanced: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            page.frame(maxWidth: .infinity, maxHeight: .infinity).leanPageFont()
            Divider()
            SettingsFooter(versionBadge: versionBadge, about: about, openAdvanced: openAdvanced)
        }
        .background(Color(NSColor.windowBackgroundColor))
    }
}

/// Version and update state on the left (with ⓘ for About), "Nâng cao…" on the right. Nothing else.
struct SettingsFooter: View {
    let versionBadge: AnyView
    let about: AnyView
    let openAdvanced: () -> Void
    @State private var showAbout = false

    var body: some View {
        HStack(spacing: 6) {
            versionBadge
            Button {
                showAbout.toggle()
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Giới thiệu")
            .accessibilityLabel(Text("Giới thiệu"))
            .popover(isPresented: $showAbout, arrowEdge: .top) { about }
            Spacer()
            Button("Nâng cao…", action: openAdvanced)
        }
        .controlSize(.small)
        .padding(.horizontal, 20)
        .frame(height: 44)
    }
}
