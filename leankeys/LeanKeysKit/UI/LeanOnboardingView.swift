import Combine
import AppKit
import SwiftUI

/// LeanKeys' one-screen welcome (spec §13.3): a single button to grant Accessibility, nothing else to choose.
/// Polls `isTrusted` every second; once it turns true, shows the done line and calls `onDone` once, about a second
/// later. No 4B toggle yet (ruling R22). A returning user (`wasTrusted`) whose grant was lost to an update gets the
/// re-grant steps instead of the welcome (ruling R24).
public struct LeanOnboardingView: View {
    enum Strings {
        static let title = "Chào mừng đến với LeanKeys"
        static let message = "Bấm nút bên dưới, rồi bật công tắc cạnh LeanKeys trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Trợ năng (trên macOS Tahoe 26, xác nhận bằng Touch ID hoặc mật khẩu nếu được hỏi)."
        static let returningTitle = "LeanKeys vừa được cập nhật"
        static let returningMessage = "macOS cần bạn cấp lại quyền Trợ năng. Bấm nút bên dưới, chọn LeanKeys trong danh sách, bấm \u{2212} để xoá, rồi bấm + và chọn lại LeanKeys trong thư mục Ứng dụng."
        static let returningResetMessage = "Bấm nút bên dưới, rồi bật lại công tắc cạnh LeanKeys trong danh sách Trợ năng (xác nhận Touch ID/mật khẩu nếu macOS Tahoe 26 hỏi)."
        static let openSettings = "Cấp quyền Trợ năng"
        static let done = "Xong! Bạn có thể bắt đầu gõ."

        /// Title and body. A returning user gets the reset steps when `resetDone` (the stale entry was reset with
        /// tccutil), else the −/+ steps; a first run gets the welcome.
        static func copy(wasTrusted: Bool, resetDone: Bool = false) -> (title: String, message: String) {
            if wasTrusted && resetDone { return (returningTitle, returningResetMessage) }
            return wasTrusted ? (returningTitle, returningMessage) : (title, message)
        }
    }

    private let isTrusted: () -> Bool
    private let openSettings: () -> Void
    private let onDone: () -> Void
    private let wasTrusted: Bool
    private let performReset: ((@escaping (Bool) -> Void) -> Void)?
    private let detectConflicts: () -> SystemConflictReport
    private let openKeyboardSettings: () -> Void

    @State private var trusted = false
    @State private var finished = false
    @State private var resetDone: Bool
    @State private var resetStarted = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// `wasTrusted`: `ReturningUser.wasTrusted()`, read once when the window opens. `resetDone`: the stale
    /// Accessibility entry was reset with tccutil, so the copy asks the user only to switch LeanKeys back on.
    /// `performReset`: optional async TCC reset triggered off the main thread on appear when `wasTrusted && !trusted`.
    public init(isTrusted: @escaping () -> Bool, openSettings: @escaping () -> Void, onDone: @escaping () -> Void,
                wasTrusted: Bool = false, resetDone: Bool = false,
                performReset: ((@escaping (Bool) -> Void) -> Void)? = nil,
                detectConflicts: @escaping () -> SystemConflictReport = SystemConflictDetector.detect,
                openKeyboardSettings: @escaping () -> Void = SystemConflictDetector.openKeyboardSettings)
    {
        self.isTrusted = isTrusted
        self.openSettings = openSettings
        self.onDone = onDone
        self.wasTrusted = wasTrusted
        self.performReset = performReset
        self.detectConflicts = detectConflicts
        self.openKeyboardSettings = openKeyboardSettings
        _resetDone = State(initialValue: resetDone)
    }

    public var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
            Text(Strings.copy(wasTrusted: wasTrusted, resetDone: resetDone).title)
                .font(.system(size: 18, weight: .semibold))
            Text(Strings.copy(wasTrusted: wasTrusted, resetDone: resetDone).message)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if trusted {
                Label(Strings.done, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.green)
            } else {
                Button(Strings.openSettings, action: openSettings)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            SystemConflictBannerView(
                style: .banner,
                detect: detectConflicts,
                openKeyboardSettings: openKeyboardSettings
            )
        }
        .padding(28)
        .frame(width: 440)
        .onAppear {
            poll()
            if wasTrusted, !trusted, !resetDone, !resetStarted, let performReset {
                resetStarted = true
                performReset { ok in resetDone = ok }
            }
        }
        .onReceive(timer) { _ in poll() }
    }

    private func poll() {
        guard !trusted else { return }
        trusted = isTrusted()
        guard trusted, !finished else { return }
        finished = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { onDone() }
    }
}

/// Remembers that this Mac had granted LeanKeys Accessibility once, so a later onboarding (the grant lost to an
/// ad-hoc signed update) explains the re-grant instead of welcoming a new user.
public enum ReturningUser {
    public static let wasTrustedKey = "LeanKeys.wasTrusted"

    /// Sets "LeanKeys.wasTrusted" when `isTrusted`; never clears it.
    public static func record(isTrusted: Bool, defaults: UserDefaults = .standard) {
        if isTrusted { defaults.set(true, forKey: wasTrustedKey) }
    }

    public static func wasTrusted(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: wasTrustedKey)
    }
}
