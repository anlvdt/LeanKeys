import AppKit
import SwiftUI

/// The few numbers the Settings window needs. Everything else (row height, padding, separators, corner radii) comes
/// from macOS's own grouped `Form`, so LeanKeys looks like System Settings and stays even without hand-tuned values.
public enum LeanMetrics {
    /// One width for every tab: switching tabs only changes the height.
    public static let windowWidth: CGFloat = 540
    /// Kept for callers that still size a whole page; the tab controller uses `SettingsPage.height`.
    public static let windowHeight: CGFloat = 470
}

/// The type scale of the Settings window, two steps above macOS's 13/11 pt so it reads easily at a glance:
/// row titles 15 pt, explanations under a row 13 pt in secondary colour.
public enum LeanType {
    public static let row = Font.system(size: 15)
    public static let secondary = Font.system(size: 13)
}

/// The brand colour: the slate (bảng con) of the app icon. Switches use it always, whatever accent colour the
/// user picked for macOS, so the controls match the icon. Dark mode lifts it so it still reads on a dark card.
public enum LeanBrand {
    public static let slateNS = NSColor(name: "LeanKeysSlate") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x4E / 255.0, green: 0x8B / 255.0, blue: 0x6D / 255.0, alpha: 1)
            : NSColor(srgbRed: 0x22 / 255.0, green: 0x36 / 255.0, blue: 0x2E / 255.0, alpha: 1)
    }
    public static let slate = Color(nsColor: slateNS)

    /// Links (mực tím, the purple ink of school notebooks): slate text would not look clickable.
    public static let link = Color(nsColor: NSColor(name: "LeanKeysInk") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0xB3 / 255.0, green: 0x9D / 255.0, blue: 0xF0 / 255.0, alpha: 1)
            : NSColor(srgbRed: 0x5B / 255.0, green: 0x3F / 255.0, blue: 0xA0 / 255.0, alpha: 1)
    })
}

public extension View {
    /// The secondary line under a row title or under a section.
    func leanSecondary() -> some View {
        font(LeanType.secondary).foregroundStyle(.secondary)
    }

    /// A Form section's title: bold, the same size as the rows under it.
    func leanHeader() -> some View {
        font(.system(size: 15, weight: .bold))
    }

    /// The default text size for a Settings page or sheet: every row title without its own font gets 15 pt.
    func leanPageFont() -> some View {
        font(LeanType.row)
    }

    /// A Settings page's grouped Form with less empty space above the first section and below the last (macOS 14+;
    /// macOS 13 keeps the system margins).
    @ViewBuilder
    func leanForm() -> some View {
        if #available(macOS 14.0, *) {
            formStyle(.grouped).contentMargins(.vertical, 6, for: .scrollContent)
        } else {
            formStyle(.grouped)
        }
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
/// a visible grey track, a shadowed knob, and the slate colour (`LeanBrand`) while on, in every window state.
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

/// The track and knob, 36 x 20 pt.
struct LeanSwitch: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    static let trackSize = CGSize(width: 36, height: 20)
    static let knobInset: CGFloat = 2

    var body: some View {
        let knob = Self.trackSize.height - Self.knobInset * 2
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? LeanBrand.slate : Color(nsColor: .systemGray).opacity(0.45))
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
            .font(.system(size: 14, weight: .medium))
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
