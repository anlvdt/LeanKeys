import AppKit
import SwiftUI

/// The few numbers the Settings window needs. Everything else (row height, padding, separators, corner radii) comes
/// from macOS's own grouped `Form`, so LeanKeys looks like System Settings and stays even without hand-tuned values.
public enum LeanMetrics {
    /// One width for every tab: switching tabs only changes the height.
    public static let windowWidth: CGFloat = 500
    /// Kept for callers that still size a whole page; the tab controller uses `SettingsPage.height`.
    public static let windowHeight: CGFloat = 470
    public static let advancedSheetWidth: CGFloat = 500
    public static let advancedSheetHeight: CGFloat = 540
}

/// The type scale. Only system text styles, so sizes follow macOS and stay consistent everywhere:
/// row titles use `.body` (13 pt), explanations under a row use `.subheadline` (11 pt) in secondary colour.
public extension View {
    /// The secondary line under a row title or under a section.
    func leanSecondary() -> some View {
        font(.subheadline).foregroundStyle(.secondary)
    }
}

/// A Form row with a switch: title, an optional one-line explanation under it, the switch on the right.
/// Every switch in Settings is drawn by this one view, so they share one size (mini, as in System Settings).
public struct LeanToggle: View {
    private let title: String
    private let subtitle: String?
    @Binding private var isOn: Bool

    public init(_ title: String, subtitle: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.subtitle = subtitle
        _isOn = isOn
    }

    public var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            if let subtitle {
                Text(subtitle)
                    .leanSecondary()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
    }
}

/// Compact Mac keycap for keyboard shortcuts.
public struct LeanKeyCap: View {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    public var displayText: String {
        switch text {
        case "Space", "␣": "Space"
        case "Esc", "⎋": "Esc"
        case "Return", "↩": "↩"
        case "Tab", "⇥": "⇥"
        case "Delete", "⌫": "⌫"
        default: text
        }
    }

    public var body: some View {
        Text(displayText)
            .font(.callout.weight(.medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 20)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(NSColor.controlColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Color(NSColor.separatorColor), lineWidth: 0.5)
            )
    }
}
