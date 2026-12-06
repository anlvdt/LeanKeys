import AppKit
import Combine
import SwiftUI

/// Backs the "Lõi gõ" picker: writes the choice to the router and says why Vikey is not typing, if it isn't.
public final class EngineSettingsModel: ObservableObject {
    static let vniReason = "Vikey không hỗ trợ VNI — đang dùng Gõ Nhanh"
    static let initFailedReason = "Không khởi động được lõi gõ Vikey — đang dùng Gõ Nhanh"

    private let router: EngineRouter
    private let onEngineChanged: () -> Void
    private var defaultsObserver: AnyCancellable?

    /// Changing it switches the router right away and calls `onEngineChanged`; re-selecting the same engine does neither.
    @Published public var selected: EngineKind {
        didSet {
            guard selected != oldValue else { return }
            router.selected = selected
            onEngineChanged()
        }
    }

    @Published public var advancedTelex: Bool {
        didSet {
            guard advancedTelex != oldValue else { return }
            router.advancedTelex = advancedTelex
        }
    }

    @Published public var autoSwitchEnabled: Bool {
        didSet {
            guard autoSwitchEnabled != oldValue else { return }
            router.autoSwitchEnabled = autoSwitchEnabled
        }
    }

    /// The Vikey-only note shows under "Tự động" only: with "Chỉ dùng Gõ Nhanh" every Gõ Nhanh setting works.
    public var showsVikeyNote: Bool { selected == .vikey }

    /// Shown under the picker while Vikey is selected but Gõ Nhanh types; nil otherwise. Read live from the router.
    public var vikeyDisabledReason: String? {
        switch router.fallbackReason {
        case "vni": return Self.vniReason
        case "vikey-init-failed": return Self.initFailedReason
        default: return nil
        }
    }

    public init(router: EngineRouter = .shared, onEngineChanged: @escaping () -> Void = {}) {
        self.router = router
        self.onEngineChanged = onEngineChanged
        selected = router.selected
        advancedTelex = router.advancedTelex
        autoSwitchEnabled = router.autoSwitchEnabled
        // Gõ Nhanh's method picker calls RustBridge.setMethod (and so the router) before it writes UserDefaults,
        // so a defaults change is the cue to re-render with the router's current fallback.
        defaultsObserver = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] _ in
                if Thread.isMainThread {
                    self?.refresh()
                } else {
                    DispatchQueue.main.async { self?.refresh() }
                }
            }
    }

    /// Asks the view to re-read `vikeyDisabledReason`.
    public func refresh() {
        objectWillChange.send()
    }
}

/// The "Cách gõ" section of the Advanced sheet, drawn as rows of a grouped `Form`: the "Lõi gõ" picker and Telex
/// nâng cao. LeanKeys picks the engine itself ("Tự động" is Vikey, falling back to Gõ Nhanh for VNI or when Vikey
/// cannot start), so most users never change it. The automatic Việt/Anh switch sits under "Tự sửa khi gõ" instead
/// (`UndoLearningSection`), since that master switch gates it.
public struct EngineSettingsSection: View {
    static let title = "Cách gõ"
    static let pickerLabel = "Lõi gõ"
    static let automaticLabel = "Tự động (khuyên dùng)"
    static let goNhanhOnlyLabel = "Chỉ dùng Gõ Nhanh"
    /// Spec §3.5: one line on screen; the list of hidden Gõ Nhanh-only settings is in `vikeyNoteDetail`.
    static let vikeyNote = "Ở chế độ Tự động, các mục chỉ dành cho Gõ Nhanh được ẩn."
    /// Tooltip (ⓘ) for `vikeyNote`.
    static let vikeyNoteDetail = "Ẩn ở chế độ Tự động vì chỉ Gõ Nhanh có: Cho phép phụ âm ngoại, Tự khôi phục tiếng Anh, Tự viết hoa đầu câu. Chọn kiểu gõ VNI thì LeanKeys tự dùng Gõ Nhanh."

    @StateObject private var model: EngineSettingsModel

    /// `onEngineChanged` runs after each switch; the app passes a closure that clears Gõ Nhanh's word buffer.
    public init(onEngineChanged: @escaping () -> Void = {}) {
        _model = StateObject(wrappedValue: EngineSettingsModel(onEngineChanged: onEngineChanged))
    }

    /// Shares `model` with the caller, which also draws the automatic-switch row from it.
    public init(model: EngineSettingsModel) {
        _model = StateObject(wrappedValue: model)
    }

    public var body: some View {
        Section {
            Picker(Self.pickerLabel, selection: $model.selected) {
                Text(Self.automaticLabel).tag(EngineKind.vikey)
                Text(Self.goNhanhOnlyLabel).tag(EngineKind.gonhanh)
            }
            .help(model.showsVikeyNote ? Self.vikeyNoteDetail : "")
            if let reason = model.vikeyDisabledReason {
                WarningLine(reason)
            }
            LeanToggle(
                "Telex nâng cao (kiểu Laban Key)",
                subtitle: "cc→ch, gg→gi, kk→kh, nn→ng, pp→ph, qq→qu, tt→th ở đầu từ",
                isOn: $model.advancedTelex
            )
        } header: {
            Text(Self.title).leanHeader()
        } footer: {
            if model.showsVikeyNote {
                Text(Self.vikeyNote).leanSecondary()
            }
        }
        .onAppear { model.refresh() }
    }
}
