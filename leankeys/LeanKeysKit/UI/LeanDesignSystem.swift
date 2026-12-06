import AppKit
import SwiftUI

/// The few numbers the Settings window needs. Everything else (row height, padding, separators, corner radii) comes
/// from macOS's own grouped `Form`, so LeanKeys looks like System Settings and stays even without hand-tuned values.
public enum LeanMetrics {
    /// One width for every tab: switching tabs only changes the height.
    public static let windowWidth: CGFloat = 540
    /// Kept for callers that still size a whole page; the tab controller uses `SettingsPage.height`.
    public static let windowHeight: CGFloat = 470
    public static let advancedSheetWidth: CGFloat = 540
    public static let advancedSheetHeight: CGFloat = 540
}

/// The type scale of the Settings window, one step above macOS's 13/11 pt so it reads comfortably at a glance:
/// row titles 14 pt, explanations under a row 12 pt in secondary colour.
public enum LeanType {
    public static let row = Font.system(size: 14)
    public static let secondary = Font.system(size: 12)
}

public extension View {
    /// The secondary line under a row title or under a section.
    func leanSecondary() -> some View {
        font(LeanType.secondary).foregroundStyle(.secondary)
    }

    /// A Form section's title: bold, the same size as the rows under it.
    func leanHeader() -> some View {
        font(.system(size: 14, weight: .bold))
    }

    /// The default text size for a Settings page or sheet: every row title without its own font gets 14 pt.
    func leanPageFont() -> some View {
        font(LeanType.row)
    }
}

/// A Form row with a switch: title, an optional one-line explanation under it, the switch on the right.
/// Every switch in Settings is drawn by this one view, so they share one look (`LeanSwitchToggleStyle`).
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
        .toggleStyle(.leanSwitch)
    }
}

/// LeanKeys' switch. macOS 26's own mini switch draws a white knob on a near-white track, so an off switch nearly
/// vanishes on a grouped Form card, and an on switch turns grey whenever the window is not in front. This one keeps
/// a visible grey track, a shadowed knob, and the accent colour while on, in every window state.
public struct LeanSwitchToggleStyle: ToggleStyle {
    /// Draw the label left of the switch; `false` for rows that lay out their own title.
    public var showsLabel: Bool

    public init(showsLabel: Bool = true) {
        self.showsLabel = showsLabel
    }

    public func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if showsLabel {
                VStack(alignment: .leading, spacing: 2) { configuration.label }
                Spacer(minLength: 8)
            }
            LeanSwitch(isOn: configuration.$isOn)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

public extension ToggleStyle where Self == LeanSwitchToggleStyle {
    /// Label on the left, switch on the right.
    static var leanSwitch: LeanSwitchToggleStyle { LeanSwitchToggleStyle() }
    /// The switch alone, for rows that draw their own title (the label still names it for VoiceOver).
    static var leanSwitchOnly: LeanSwitchToggleStyle { LeanSwitchToggleStyle(showsLabel: false) }
}

/// The track and knob, 32 x 18 pt.
struct LeanSwitch: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    static let trackSize = CGSize(width: 32, height: 18)
    static let knobInset: CGFloat = 2

    var body: some View {
        let knob = Self.trackSize.height - Self.knobInset * 2
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? Color(nsColor: .controlAccentColor) : Color(nsColor: .systemGray).opacity(0.45))
            Circle()
                .fill(Color.white)
                .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
                .frame(width: knob, height: knob)
                .padding(Self.knobInset)
        }
        .frame(width: Self.trackSize.width, height: Self.trackSize.height)
        .opacity(isEnabled ? 1 : 0.4)
        .contentShape(Capsule())
        .onTapGesture {
            guard isEnabled else { return }
            withAnimation(.easeOut(duration: 0.15)) { isOn.toggle() }
        }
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
            .font(.system(size: 13, weight: .medium))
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
