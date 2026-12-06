import AppKit
import LeanKeysKit // LEANKEYS-HOOK: settings-engine
import SwiftUI

// MARK: - Advanced Settings View

struct AdvancedSettingsView: View {
    @ObservedObject var appState: AppState
    @State private var showAddApp = false
    @State private var logEnabled = DebugLog.isOnAfterExpiry() // LEANKEYS-HOOK: debug-log

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                EngineSettingsSection(onEngineChanged: { RustBridge.clearBuffer() }) // LEANKEYS-HOOK: settings-engine (first, spec §14.3)
                UndoLearningSection(model: .shared, autoFixOff: !appState.autoFix) // LEANKEYS-HOOK: auto-fix
                TerminalVietnameseSection(onChange: { clearDetectionCache() }) // LEANKEYS-HOOK: settings-engine (terminal Vietnamese card)
                RemoteVietnameseSection(onChange: { clearDetectionCache() }) // LEANKEYS-HOOK: settings-engine (remote Vietnamese card)
                perAppSection // LEANKEYS-HOOK: copy (rare and technical sections last)
                performanceSection // LEANKEYS-HOOK: copy
                compatibilitySection // LEANKEYS-HOOK: copy
                logSection // LEANKEYS-HOOK: copy
                Spacer()
            }
        }
    }

    // MARK: - Performance

    private var performanceSection: some View {
        VStack(spacing: 0) {
            SettingsToggleRow(
                "Không theo dõi ô tìm kiếm Spotlight/Raycast", // LEANKEYS-HOOK: copy
                subtitle: "Tiết kiệm CPU và bộ nhớ; gõ trong các ô đó có thể kém ổn định hơn", // LEANKEYS-HOOK: copy
                isOn: $appState.disablePanelDetection
            )
            Divider().padding(.horizontal, 14)
            SettingsToggleRow(
                "Mở lại LeanKeys khi đóng Cài đặt", // LEANKEYS-HOOK: copy
                subtitle: "Giải phóng bộ nhớ mà cửa sổ Cài đặt đã dùng", // LEANKEYS-HOOK: copy
                isOn: $appState.restartOnClose
            )
        }
        .cardBackground()
    }

    // MARK: - Compatibility

    private var compatibilitySection: some View {
        VStack(spacing: 0) {
            SettingsToggleRow(
                "Chế độ điều khiển từ xa", // LEANKEYS-HOOK: copy
                subtitle: "Khi điều khiển máy Mac này từ máy khác (RustDesk, AnyDesk…)", // LEANKEYS-HOOK: copy
                isOn: $appState.sessionTapMode
            )
            .help("Dùng khi điều khiển từ xa bằng RustDesk, AnyDesk, TeamViewer. Nhận phím ở tầng phiên (session) thay vì tầng thiết bị (HID). Bàn phím Trợ năng đã được hỗ trợ sẵn.") // LEANKEYS-HOOK: copy
        }
        .cardBackground()
    }

    // MARK: - Log

    private var logSection: some View {
        VStack(spacing: 0) {
            SettingsRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nhật ký gỡ lỗi").font(.system(size: 13, weight: .medium)) // LEANKEYS-HOOK: copy
                    Text(DebugLog.settingsSubtitle) // LEANKEYS-HOOK: debug-log
                        .font(.system(size: 11))
                        .foregroundColor(Color(NSColor.secondaryLabelColor))
                        .lineLimit(1).help("Ghi cách xử lý phím vào ~/Library/Logs/LeanKeys/debug.log. " + DebugLog.settingsSubtitle + ".") // LEANKEYS-HOOK: debug-log
                }
                Spacer()
                LogToggleButton(isEnabled: $logEnabled)
            }
            if logEnabled {
                Divider().padding(.leading, 12)
                LogViewerSection()
            }
        }
        .cardBackground()
    }

    // MARK: - Per-App Profiles

    private var perAppSection: some View {
        VStack(spacing: 0) {
            SettingsRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tuỳ chỉnh theo ứng dụng").font(.system(size: 13, weight: .medium))
                    Text("Tuỳ chỉnh cách \(AppMetadata.name) gõ trong từng ứng dụng") // LEANKEYS-HOOK: copy
                        .font(.system(size: 11))
                        .foregroundColor(Color(NSColor.secondaryLabelColor))
                }
                Spacer()
                Button(action: { showAddApp = true }) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .help("Thêm ứng dụng").accessibilityLabel(Text("Thêm ứng dụng")) // LEANKEYS-HOOK: copy
            }

            ForEach(sortedProfiles, id: \.key) { entry in
                Divider().padding(.leading, 12)
                PerAppProfileRow(
                    bundleId: entry.key,
                    config: entry.value,
                    onChange: { appState.perAppProfiles[entry.key] = $0 },
                    onRemove: { appState.perAppProfiles.removeValue(forKey: entry.key) }
                )
            }
        }
        .cardBackground()
        .sheet(isPresented: $showAddApp) {
            AppPickerSheet(existingBundleIds: Set(appState.perAppProfiles.keys)) { bundleId in
                appState.perAppProfiles[bundleId] = PerAppConfig.fromDetected(bundleId: bundleId)
            }
        }
    }

    private var sortedProfiles: [(key: String, value: PerAppConfig)] {
        appState.perAppProfiles.sorted { $0.key < $1.key }
    }
}

// MARK: - Per-App Profile Row

struct PerAppProfileRow: View {
    let bundleId: String
    let config: PerAppConfig
    let onChange: (PerAppConfig) -> Void
    let onRemove: () -> Void
    @State private var removeHovered = false
    @State private var resetHovered = false

    private let labelWidth: CGFloat = 48
    private let labelColor = Color(NSColor.secondaryLabelColor) // LEANKEYS-HOOK: copy (4.5:1 contrast, spec §14.3)
    private let labelFont = Font.system(size: 11) // LEANKEYS-HOOK: copy

    var body: some View {
        VStack(spacing: 10) {
            // Header
            HStack(spacing: 8) {
                AppIconView(bundleId: bundleId)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(appName).font(.system(size: 12, weight: .medium))
                        if let hint = detectedHint {
                            Text(hint)
                                .font(.system(size: 11)) // LEANKEYS-HOOK: copy
                                .foregroundColor(labelColor)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(labelColor.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                    }
                    Text(bundleId)
                        .font(.system(size: 11, design: .monospaced)) // LEANKEYS-HOOK: copy
                        .foregroundColor(labelColor)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button(action: { onChange(PerAppConfig.fromDetected(bundleId: bundleId)) }) {
                    Image(systemName: "arrow.counterclockwise.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(resetHovered ? .accentColor : Color(NSColor.quaternaryLabelColor))
                }
                .buttonStyle(.plain).onHover { resetHovered = $0 }
                .help("Đặt lại mặc định").accessibilityLabel(Text("Đặt lại mặc định cho \(appName)")) // LEANKEYS-HOOK: copy
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(removeHovered ? .red : Color(NSColor.quaternaryLabelColor))
                }
                .buttonStyle(.plain).onHover { removeHovered = $0 }
                .help("Bỏ tuỳ chỉnh cho ứng dụng này").accessibilityLabel(Text("Bỏ tuỳ chỉnh cho \(appName)")) // LEANKEYS-HOOK: copy
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            // Delay
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Độ trễ").font(labelFont).foregroundColor(labelColor) // LEANKEYS-HOOK: copy
                        .frame(width: labelWidth, alignment: .leading)
                    Slider(value: delaySliderBinding, in: 0 ... Double(DelayPreset.allCases.count - 1), step: 1)
                    Text(delayPresetName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(delayPresetColor)
                        .frame(width: 52, alignment: .trailing)
                }
                Text("Tăng nếu bị mất chữ · Giảm nếu ứng dụng phản hồi nhanh") // LEANKEYS-HOOK: copy
                    .font(.system(size: 11)) // LEANKEYS-HOOK: copy
                    .foregroundColor(Color(NSColor.secondaryLabelColor)) // LEANKEYS-HOOK: copy
                    .padding(.leading, labelWidth + 6)
            }
            .padding(.horizontal, 14)

            // GN · Inject
            HStack(spacing: 8) {
                profilePicker("Tiếng Việt", selection: enabledBinding, width: 140) { // LEANKEYS-HOOK: copy
                    Text("Mặc định").tag(0) // LEANKEYS-HOOK: copy
                    Text("Luôn bật").tag(1) // LEANKEYS-HOOK: copy
                    Text("Luôn tắt").tag(-1) // LEANKEYS-HOOK: copy
                }
                profilePicker("Cách gửi phím", selection: injectionBinding, width: 120) { // LEANKEYS-HOOK: copy
                    ForEach(InjectionOverride.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 12)
    }

    private func profilePicker(_ label: String, selection: Binding<some Hashable>, width: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 4) {
            Text(label).font(labelFont).foregroundColor(labelColor)
                .lineLimit(1).fixedSize()
            Picker(label, selection: selection, content: content) // LEANKEYS-HOOK: copy (VoiceOver name)
                .labelsHidden().frame(width: width)
        }
    }

    // MARK: - Helpers

    private var enabledBinding: Binding<Int> {
        Binding(
            get: { config.enabledState },
            set: { v in var c = config; c.enabledState = v; onChange(c) }
        )
    }

    private var injectionBinding: Binding<Int> {
        Binding(
            get: { config.injectionOverride },
            set: { v in var c = config; c.injectionOverride = v; onChange(c) }
        )
    }

    private var delaySliderBinding: Binding<Double> {
        Binding(
            get: { Double(config.delayPreset) },
            set: { val in var c = config; c.delayPreset = Int(val.rounded()); onChange(c) }
        )
    }

    private var delayPresetName: String {
        (DelayPreset(rawValue: config.delayPreset) ?? .none).name
    }

    private var delayPresetColor: Color {
        (DelayPreset(rawValue: config.delayPreset) ?? .none).color
    }

    /// Show detected default injection method as badge (e.g. "fast", "slow")
    private var detectedHint: String? {
        getDetectedDefault(for: bundleId).map { InjectionOverride.from(detectedMethod: $0.method).name } // LEANKEYS-HOOK: copy (not raw "fast"/"slow")
    }

    private var appName: String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleIdentifier == bundleId })?
            .localizedName ?? bundleId.components(separatedBy: ".").last ?? bundleId
    }
}
// LEANKEYS-HOOK-BEGIN: settings-engine
/// Tab "Ứng dụng": the apps the user tuned, then Terminal and remote-control apps. A grouped `Form`.
struct LeanAppsSettingsView: View {
    @ObservedObject var appState: AppState
    @State private var showAddApp = false

    var body: some View {
        Form {
            Section {
                if sortedProfiles.isEmpty {
                    Text("LeanKeys đã tự chỉnh cho hầu hết ứng dụng. Chỉ thêm khi một ứng dụng bị mất dấu hoặc chậm.")
                        .leanSecondary()
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(sortedProfiles, id: \.key) { entry in
                        LeanPerAppProfileRow(
                            bundleId: entry.key,
                            config: entry.value,
                            onChange: { appState.perAppProfiles[entry.key] = $0 },
                            onRemove: { appState.perAppProfiles.removeValue(forKey: entry.key) }
                        )
                    }
                }
            } header: {
                HStack {
                    Text("Tuỳ chỉnh theo ứng dụng").leanHeader()
                    Spacer()
                    Button {
                        showAddApp = true
                    } label: {
                        Label("Thêm ứng dụng", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }

            TerminalVietnameseSection(onChange: { clearDetectionCache() })
            RemoteVietnameseSection(onChange: { clearDetectionCache() })

            Section {
                LeanToggle(
                    "Nhận phím khi máy khác điều khiển Mac này",
                    subtitle: "Cho RustDesk, AnyDesk, TeamViewer",
                    isOn: $appState.sessionTapMode
                )
            }
        }
        .formStyle(.grouped)
        // On the Form, not a Section: in a Form a Section's modifiers reach every row.
        .sheet(isPresented: $showAddApp) {
            AppPickerSheet(existingBundleIds: Set(appState.perAppProfiles.keys)) { bundleId in
                appState.perAppProfiles[bundleId] = PerAppConfig.fromDetected(bundleId: bundleId)
            }
        }
    }

    private var sortedProfiles: [(key: String, value: PerAppConfig)] {
        appState.perAppProfiles.sorted { $0.key < $1.key }
    }
}

/// One tuned app: icon, name and a one-line summary of what differs from the default; click it to edit.
private struct LeanPerAppProfileRow: View {
    let bundleId: String
    let config: PerAppConfig
    let onChange: (PerAppConfig) -> Void
    let onRemove: () -> Void
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            HStack(spacing: 8) {
                AppIconView(bundleId: bundleId)
                Text(appName)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(summary)
                    .leanSecondary()
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(bundleId)
        .popover(isPresented: $editing, arrowEdge: .trailing) { editor }
        .contextMenu {
            Button("Đặt lại mặc định") { onChange(PerAppConfig.fromDetected(bundleId: bundleId)) }
            Button("Bỏ tuỳ chỉnh", role: .destructive, action: onRemove)
        }
    }

    private var editor: some View {
        Form {
            Picker("Tiếng Việt", selection: enabledBinding) {
                Text("Mặc định").tag(0)
                Text("Bật").tag(1)
                Text("Tắt").tag(-1)
            }
            Picker("Cách gửi phím", selection: injectionBinding) {
                ForEach(InjectionOverride.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
            }
            Picker("Độ trễ", selection: delayBinding) {
                ForEach(DelayPreset.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
            }
            if let detectedHint {
                Text("Mặc định cho ứng dụng này: \(detectedHint)").leanSecondary()
            }
            HStack {
                Button("Bỏ tuỳ chỉnh", role: .destructive) {
                    editing = false
                    onRemove()
                }
                Spacer()
                Button("Xong") { editing = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    /// What differs from the defaults, e.g. "Tắt · Dán (Clipboard)"; "Mặc định" when nothing does.
    private var summary: String {
        var parts: [String] = []
        if config.enabledState == 1 { parts.append("Bật") }
        if config.enabledState == -1 { parts.append("Tắt") }
        if let injection = InjectionOverride(rawValue: config.injectionOverride), injection != .auto {
            parts.append(injection.name)
        }
        if let delay = DelayPreset(rawValue: config.delayPreset), delay != .none {
            parts.append("Trễ " + delay.name.lowercased())
        }
        return parts.isEmpty ? "Mặc định" : parts.joined(separator: " · ")
    }

    private var enabledBinding: Binding<Int> {
        Binding(get: { config.enabledState }, set: { var c = config; c.enabledState = $0; onChange(c) })
    }

    private var injectionBinding: Binding<Int> {
        Binding(get: { config.injectionOverride }, set: { var c = config; c.injectionOverride = $0; onChange(c) })
    }

    private var delayBinding: Binding<Int> {
        Binding(get: { config.delayPreset }, set: { var c = config; c.delayPreset = $0; onChange(c) })
    }

    private var detectedHint: String? {
        getDetectedDefault(for: bundleId).map { InjectionOverride.from(detectedMethod: $0.method).name }
    }

    private var appName: String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleIdentifier == bundleId })?
            .localizedName ?? bundleId.components(separatedBy: ".").last ?? bundleId
    }
}

/// The "Nâng cao…" sheet: engine ("Cách gõ"), opt-in automation ("Tự động", master switch first), Gõ Nhanh-only options, and the
/// technical switches with the debug log. Each group is a titled section of one grouped `Form`.
struct LeanAdvancedSettingsView: View {
    @ObservedObject var appState: AppState
    var close: () -> Void = {}
    @State private var logEnabled = DebugLog.isOnAfterExpiry()
    @StateObject private var engine = EngineSettingsModel(onEngineChanged: { RustBridge.clearBuffer() })

    var body: some View {
        VStack(spacing: 0) {
            Form {
                EngineSettingsSection(model: engine)
                UndoLearningSection(
                    model: .shared,
                    autoFix: $appState.autoFix,
                    autoSwitch: engine.selected == .vikey ? $engine.autoSwitchEnabled : nil
                )
                if SettingsLayout.showsGoNhanhOnlySettings(active: EngineRouter.shared.active) {
                    goNhanhOptionsSection
                }
                technicalSection
            }
            .formStyle(.grouped)
            .leanPageFont()
            Divider()
            HStack {
                Spacer()
                Button("Xong", action: close)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .frame(height: 48)
        }
        .background(Color(NSColor.windowBackgroundColor))
    }

    private var goNhanhOptionsSection: some View {
        Section(header: Text("Gõ Nhanh").leanHeader()) {
            LeanToggle(
                "Cho phép phụ âm ngoại",
                subtitle: "z, w, j, f làm phụ âm đầu",
                isOn: $appState.allowForeignConsonants
            )
            if appState.currentMethod == .telex {
                LeanToggle(
                    "Tự khôi phục tiếng Anh",
                    subtitle: appState.autoFix ? "Khôi phục từ tiếng Anh khi nhấn Space" : "Cần bật Tự sửa khi gõ ở trên",
                    isOn: $appState.englishAutoRestore
                )
                .disabled(!appState.autoFix)
            }
        }
    }

    private var technicalSection: some View {
        Section(header: Text("Kỹ thuật").leanHeader()) {
            LeanToggle(
                "Không theo dõi ô tìm kiếm Spotlight/Raycast",
                subtitle: "Tiết kiệm CPU; gõ trong các ô đó có thể kém ổn định hơn",
                isOn: $appState.disablePanelDetection
            )
            LeanToggle(
                "Mở lại LeanKeys khi đóng Cài đặt",
                subtitle: "Giải phóng bộ nhớ mà cửa sổ Cài đặt đã dùng",
                isOn: $appState.restartOnClose
            )
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nhật ký gỡ lỗi")
                    Text(DebugLog.settingsSubtitle).leanSecondary()
                }
                .help("Ghi cách xử lý phím vào ~/Library/Logs/LeanKeys/debug.log. " + DebugLog.settingsSubtitle + ".")
                Spacer()
                LogToggleButton(isEnabled: $logEnabled)
                    .controlSize(.mini)
            }
            if logEnabled {
                LogViewerSection()
            }
        }
    }
}
// LEANKEYS-HOOK-END
