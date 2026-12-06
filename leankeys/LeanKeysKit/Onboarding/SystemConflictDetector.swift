import AppKit
import Carbon.HIToolbox
import Foundation

/// A macOS keyboard or autocorrect setting that can fight deterministic Vietnamese typing in LeanKeys.
public struct SystemConflict: Identifiable, Equatable {
    public enum Kind: String, Equatable, CaseIterable {
        case autoSpellingCorrection
        case inlineTextCompletion
        case webSpellingCorrection
        case appleVietnameseInputSource
    }

    public let kind: Kind
    public let title: String
    public let detail: String

    public var id: String { kind.rawValue }

    public init(kind: Kind, title: String, detail: String) {
        self.kind = kind
        self.title = title
        self.detail = detail
    }
}

/// Result of a conflict scan.
public struct SystemConflictReport: Equatable {
    public let conflicts: [SystemConflict]

    public var hasConflicts: Bool { !conflicts.isEmpty }

    public init(conflicts: [SystemConflict]) {
        self.conflicts = conflicts
    }

    public static let clean = SystemConflictReport(conflicts: [])
}

/// Detects macOS system settings and built-in Vietnamese input sources that commonly conflict with LeanKeys:
/// - `NSAutomaticSpellingCorrectionEnabled` (macOS autocorrect)
/// - `NSAutomaticTextCompletionEnabled` (macOS inline predictive text)
/// - `WebAutomaticSpellingCorrectionEnabled` (WebKit/Safari autocorrect)
/// - Active Apple built-in Vietnamese Telex/VNI/VIQR input sources via `TISCopyInputSourceList`
///
/// Read-only and on-demand (Onboarding / Settings); never polls or runs on the keystroke path.
public enum SystemConflictDetector {
    public static let autoSpellingKey = "NSAutomaticSpellingCorrectionEnabled"
    public static let textCompletionKey = "NSAutomaticTextCompletionEnabled"
    public static let webSpellingKey = "WebAutomaticSpellingCorrectionEnabled"

    /// macOS 13+ (Ventura, Sonoma, Sequoia, Tahoe 26) Keyboard pane URL.
    public static let keyboardSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!
    public static let legacyKeyboardSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.keyboard")!

    /// Opens macOS System Settings › Keyboard in one click.
    public static func openKeyboardSettings() {
        if !NSWorkspace.shared.open(keyboardSettingsURL) {
            NSWorkspace.shared.open(legacyKeyboardSettingsURL)
        }
    }

    /// Scans live macOS global defaults and enabled keyboard input sources.
    public static func detect() -> SystemConflictReport {
        let domain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        return detect(globalDomain: domain, enabledInputSourceIDs: activeKeyboardInputSourceIDs())
    }

    /// Pure detection logic for deterministic testing.
    public static func detect(globalDomain: [String: Any]?, enabledInputSourceIDs: [String]) -> SystemConflictReport {
        var conflicts: [SystemConflict] = []

        if boolEnabled(globalDomain?[autoSpellingKey]) {
            conflicts.append(SystemConflict(
                kind: .autoSpellingCorrection,
                title: "Tự động sửa chính tả của macOS đang bật",
                detail: "Có thể sửa ngược từ tiếng Việt vừa gõ. Tắt tại Cài đặt hệ thống › Bàn phím › Nhập văn bản."
            ))
        }

        if boolEnabled(globalDomain?[textCompletionKey]) {
            conflicts.append(SystemConflict(
                kind: .inlineTextCompletion,
                title: "Gợi ý văn bản nội tuyến của macOS đang bật",
                detail: "Có thể chen ngang hoặc đổi từ khi nhấn Space. Tắt “Hiển thị dự đoán nội tuyến” trong Cài đặt Bàn phím."
            ))
        }

        if boolEnabled(globalDomain?[webSpellingKey]) {
            conflicts.append(SystemConflict(
                kind: .webSpellingCorrection,
                title: "Tự động sửa chính tả trên web của macOS đang bật",
                detail: "Có thể can thiệp khi gõ tiếng Việt trong Safari và ứng dụng dùng WebKit."
            ))
        }

        if enabledInputSourceIDs.contains(where: isAppleVietnameseInputSource) {
            conflicts.append(SystemConflict(
                kind: .appleVietnameseInputSource,
                title: "Bộ gõ tiếng Việt mặc định của macOS đang bật",
                detail: "Bật song song bộ gõ Telex/VNI của Apple dễ gây chồng dấu. Nên chỉ giữ nguồn nhập ABC khi dùng LeanKeys."
            ))
        }

        return SystemConflictReport(conflicts: conflicts)
    }

    /// True when `id` identifies an Apple built-in Vietnamese Telex/VNI/SimpleTelex/VIQR input source.
    public static func isAppleVietnameseInputSource(_ id: String) -> Bool {
        let lower = id.lowercased()
        guard lower.hasPrefix("com.apple.") else { return false }
        return lower.hasPrefix("com.apple.inputmethod.vietnameseim")
            || lower.hasPrefix("com.apple.keylayout.vietnamese")
            || lower.contains("vietnamese")
    }

    /// Reads currently enabled keyboard input source IDs from Carbon TIS.
    public static func activeKeyboardInputSourceIDs() -> [String] {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsEnabled: kCFBooleanTrue as Any,
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] else {
            return []
        }
        return list.compactMap { source in
            guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
            return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        }
    }

    private static func boolEnabled(_ value: Any?) -> Bool {
        if let flag = value as? Bool { return flag }
        if let number = value as? NSNumber { return number.boolValue }
        return false
    }
}
