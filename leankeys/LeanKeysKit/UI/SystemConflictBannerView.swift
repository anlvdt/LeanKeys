import AppKit
import SwiftUI

/// Compact macOS conflict banner/checklist with a 1-click jump to System Settings › Keyboard.
public struct SystemConflictBannerView: View {
    public enum Style {
        /// Shown only when conflicts exist (Onboarding & Settings top banner).
        case banner
        /// Always shown as a compact checklist (Engine Settings).
        case checklist
        /// Like `banner`, but without its own box: for a row of a grouped `Form`.
        case formRow
    }

    public static let bannerTitle = "Phát hiện cài đặt macOS có thể xung đột"
    public static let cleanTitle = "Không phát hiện xung đột bàn phím macOS"
    public static let openKeyboardLabel = "Mở Cài đặt Bàn phím"
    public static let recheckLabel = "Kiểm tra lại"

    private let style: Style
    private let detect: () -> SystemConflictReport
    private let openKeyboardSettings: () -> Void
    @State private var report: SystemConflictReport

    public init(
        style: Style = .banner,
        detect: @escaping () -> SystemConflictReport = SystemConflictDetector.detect,
        openKeyboardSettings: @escaping () -> Void = SystemConflictDetector.openKeyboardSettings
    ) {
        self.style = style
        self.detect = detect
        self.openKeyboardSettings = openKeyboardSettings
        _report = State(initialValue: detect())
    }

    public var body: some View {
        Group {
            if report.hasConflicts {
                conflictCard
            } else if style == .checklist {
                cleanCard
            }
        }
        .onAppear { report = detect() }
    }

    private var conflictCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(Self.bannerTitle)
                    .font(.headline)
                Spacer()
                Button(Self.recheckLabel) { report = detect() }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
            }

            VStack(alignment: .leading, spacing: 5) {
                ForEach(report.conflicts) { conflict in
                    VStack(alignment: .leading, spacing: 1) {
                        Text("• \(conflict.title)")
                            .fixedSize(horizontal: false, vertical: true)
                        Text(conflict.detail)
                            .leanSecondary()
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 9)
                    }
                }
            }

            HStack {
                Button(Self.openKeyboardLabel, action: openKeyboardSettings)
                    .controlSize(.small)
                Spacer()
            }
        }
        .padding(style == .formRow ? 0 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(style == .formRow ? nil : RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
        .overlay(style == .formRow ? nil : RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.3), lineWidth: 0.5))
    }

    private var cleanCard: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(Self.cleanTitle)
                .leanSecondary()
            Spacer()
            Button(Self.recheckLabel) { report = detect() }
                .buttonStyle(.borderless)
                .font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}
