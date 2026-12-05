import AppKit
import SwiftUI

/// Single source of visual tokens and reusable surfaces for LeanKeys' macOS Settings UI.
public enum LeanMetrics {
    public static let windowWidth: CGFloat = 540
    public static let windowMinWidth: CGFloat = 520
    public static let windowHeight: CGFloat = 500
    public static let windowMinHeight: CGFloat = 450
    public static let advancedSheetWidth: CGFloat = 500
    public static let advancedSheetHeight: CGFloat = 480

    public static let pageHorizontalPadding: CGFloat = 20
    public static let pageVerticalPadding: CGFloat = 16
    public static let sectionSpacing: CGFloat = 16

    public static let cardRadius: CGFloat = 10
    public static let innerRadius: CGFloat = 6

    public static let rowHorizontalPadding: CGFloat = 14
    public static let rowVerticalPadding: CGFloat = 9
    public static let rowMinHeight: CGFloat = 38
}

/// Consistent grouped card container matching modern macOS System Settings.
public struct LeanCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LeanMetrics.cardRadius, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: LeanMetrics.cardRadius, style: .continuous)
                .stroke(Color.primary.opacity(0.085), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: LeanMetrics.cardRadius, style: .continuous))
    }
}

/// Grouped section with a crisp 11.5pt semibold header and optional trailing control above a `LeanCard`.
public struct LeanSection<Content: View, Trailing: View>: View {
    private let title: String?
    private let trailing: Trailing
    private let content: Content

    public init(
        _ title: String? = nil,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if title != nil || !(Trailing.self == EmptyView.self) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let title {
                        Text(title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(Color(NSColor.secondaryLabelColor))
                    }
                    Spacer()
                    trailing
                }
                .padding(.horizontal, 4)
            }

            LeanCard {
                content
            }
        }
    }
}

public extension LeanSection where Trailing == EmptyView {
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, trailing: { EmptyView() }, content: content)
    }
}

/// Uniform horizontal settings row with consistent padding and minimum touch/click height.
public struct LeanRow<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: 12) {
            content
        }
        .padding(.horizontal, LeanMetrics.rowHorizontalPadding)
        .padding(.vertical, LeanMetrics.rowVerticalPadding)
        .frame(maxWidth: .infinity, minHeight: LeanMetrics.rowMinHeight, alignment: .leading)
    }
}

/// Uniform toggle row inside `LeanCard`.
public struct LeanToggleRow: View {
    private let title: String
    private let subtitle: String?
    private let indented: Bool
    @Binding private var isOn: Bool

    public init(
        _ title: String,
        subtitle: String? = nil,
        indented: Bool = false,
        isOn: Binding<Bool>
    ) {
        self.title = title
        self.subtitle = subtitle
        self.indented = indented
        _isOn = isOn
    }

    public var body: some View {
        LeanRow {
            HStack(spacing: 6) {
                if indented {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 10))
                        .foregroundColor(Color(NSColor.tertiaryLabelColor))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(Color(NSColor.secondaryLabelColor))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer()
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}

/// Consistent hairline inset divider between rows in a `LeanCard`.
public struct LeanDivider: View {
    public init() {}

    public var body: some View {
        Divider()
            .opacity(0.65)
            .padding(.leading, LeanMetrics.rowHorizontalPadding)
    }
}

/// Compact tactile Mac keycap pill for keyboard shortcuts.
public struct LeanKeyCap: View {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    public var displayText: String {
        switch text {
        case "⌃": "⌃"
        case "⌥": "⌥"
        case "⇧": "⇧"
        case "⌘": "⌘"
        case "fn": "fn"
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
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundColor(Color(NSColor.labelColor).opacity(0.85))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(NSColor.controlBackgroundColor).opacity(0.9))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Color(NSColor.separatorColor).opacity(0.55), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.08), radius: 0.5, x: 0, y: 1)
    }
}
