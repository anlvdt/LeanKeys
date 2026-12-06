import AppKit
import SwiftUI

/// The "Tự động" card in Nâng cao: the master switch "Tự sửa khi gõ", Vikey's automatic Việt/Anh switch and
/// "Sửa lỗi bấm đúp phím dấu". Nothing here learns from typing (the learners were removed on 2026-12-06).
public struct AutoFixSection: View {
    static let title = "Tự động"
    static let autoSwitchTitle = "Tự chuyển Việt/Anh theo từ đang gõ"
    static let autoSwitchSubtitle = "Gõ từ tiếng Anh mà không cần bấm phím chuyển"
    static let doubleKeyFixTitle = "Sửa lỗi bấm đúp phím dấu"
    static let doubleKeyFixSubtitle = "Bấm ⌫ ngay sau khi lỡ bấm đúp: hocjj⌫ → học"
    static let autoFixOffNote = "Đang tắt bởi Tự sửa khi gõ"
    static let autoFixTitle = "Tự sửa khi gõ"
    static let autoFixSubtitle = "Tắt: mỗi phím ra đúng như gõ, LeanKeys không tự đổi chữ hay Việt/Anh"
    static let unpinHelp = "Bỏ ghim"

    @ObservedObject private var model: VikeyFixes
    /// The master switch, shown first when given. Off greys out the switches under it; their stored values stay.
    private let autoFix: Binding<Bool>?
    /// The automatic Việt/Anh switch, drawn right under the master switch when given (only the Vikey engine has it).
    private let autoSwitch: Binding<Bool>?
    private let autoFixOffFallback: Bool

    private var autoFixOff: Bool { autoFix.map { !$0.wrappedValue } ?? autoFixOffFallback }

    /// `autoFix` is the master switch "Tự sửa khi gõ": pass it so the user can turn it back on right here.
    public init(model: VikeyFixes, autoFix: Binding<Bool>, autoSwitch: Binding<Bool>? = nil) {
        self.model = model
        self.autoFix = autoFix
        self.autoSwitch = autoSwitch
        autoFixOffFallback = false
    }

    public init(model: VikeyFixes, autoFixOff: Bool = false) {
        self.model = model
        autoFix = nil
        autoSwitch = nil
        autoFixOffFallback = autoFixOff
    }

    public var body: some View {
        Section {
            if let autoFix {
                LeanToggle(Self.autoFixTitle, subtitle: Self.autoFixSubtitle, isOn: autoFix)
            }
            Group {
                if let autoSwitch {
                    LeanToggle(Self.autoSwitchTitle, subtitle: Self.autoSwitchSubtitle, isOn: autoSwitch)
                }
                LeanToggle(Self.doubleKeyFixTitle, subtitle: Self.doubleKeyFixSubtitle, isOn: $model.doubleKeyFix)
            }
            .disabled(autoFixOff)
        } header: {
            Text(Self.title).leanHeader()
        } footer: {
            if autoFixOff {
                Text(Self.autoFixOffNote).leanSecondary()
            }
        }
    }
}

struct AutoFixSection_Previews: PreviewProvider {
    static var previews: some View {
        Form {
            AutoFixSection(model: .inMemory(), autoFix: .constant(true), autoSwitch: .constant(false))
            AutoFixSection(model: .inMemory(), autoFix: .constant(false))
        }
        .formStyle(.grouped)
        .frame(width: 520)
    }
}
