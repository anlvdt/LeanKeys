import AppKit
import LeanKeysKit // LEANKEYS-HOOK: settings-engine
import SwiftUI

// MARK: - App Icon

struct AppIconView: View {
    let bundleId: String
    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleId }),
                      let icon = app.icon
            {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").font(.system(size: 14)).foregroundColor(Color(NSColor.tertiaryLabelColor))
            }
        }
        .frame(width: 22, height: 22)
        .cornerRadius(4)
    }
}

// MARK: - App Picker Sheet

struct AppPickerSheet: View {
    let existingBundleIds: Set<String>
    let onAdd: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var selectedBundleId: String?

    // Scanned once when the sheet opens, off the main thread (audit 2026-12-07: it was rescanned on every render and // LEANKEYS-HOOK: settings-engine
    // once per row). Search filters this list in memory. // LEANKEYS-HOOK: settings-engine
    @State private var availableApps: [InstalledAppEntry] = [] // LEANKEYS-HOOK: settings-engine
    @State private var hasScanned = false // LEANKEYS-HOOK: settings-engine

    private var filtered: [InstalledAppEntry] { // LEANKEYS-HOOK: settings-engine
        if searchText.isEmpty { // LEANKEYS-HOOK: settings-engine
            return availableApps // LEANKEYS-HOOK: settings-engine
        } // LEANKEYS-HOOK: settings-engine
        return availableApps.filter { // LEANKEYS-HOOK: settings-engine
            $0.name.localizedCaseInsensitiveContains(searchText) // LEANKEYS-HOOK: settings-engine
                || $0.bundleID.localizedCaseInsensitiveContains(searchText) // LEANKEYS-HOOK: settings-engine
        } // LEANKEYS-HOOK: settings-engine
    } // LEANKEYS-HOOK: settings-engine

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader("Thêm ứng dụng", subtitle: "Chọn ứng dụng cần tuỳ chỉnh") // LEANKEYS-HOOK: copy
            Divider()

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundColor(.secondary)
                TextField("Tìm kiếm", text: $searchText).textFieldStyle(.plain).font(.body) // LEANKEYS-HOOK: copy
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundColor(.secondary)
                    }.buttonStyle(.plain)
                    .accessibilityLabel(Text("Xoá ô tìm kiếm")) // LEANKEYS-HOOK: copy
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            let items = filtered // LEANKEYS-HOOK: settings-engine
            if !hasScanned { // LEANKEYS-HOOK: settings-engine
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) // LEANKEYS-HOOK: settings-engine
            } else if items.isEmpty { // LEANKEYS-HOOK: settings-engine
                Text("Không tìm thấy ứng dụng nào").font(.callout).foregroundColor(.secondary) // LEANKEYS-HOOK: copy
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let lastID = items.last?.bundleID // LEANKEYS-HOOK: settings-engine
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { app in // LEANKEYS-HOOK: settings-engine
                            AppPickerRow(name: app.name, bundleId: app.bundleID, isRunning: app.isRunning, // LEANKEYS-HOOK: settings-engine
                                         isSelected: selectedBundleId == app.bundleID) { selectedBundleId = app.bundleID } // LEANKEYS-HOOK: settings-engine
                            if app.bundleID != lastID { // LEANKEYS-HOOK: settings-engine
                                Divider().padding(.leading, 40)
                            }
                        } // LEANKEYS-HOOK: settings-engine
                    }
                }
            }

            Divider()
            HStack {
                Spacer()
                Button("Huỷ") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Thêm") {
                    if let id = selectedBundleId {
                        onAdd(id)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedBundleId == nil)
            }
            .font(.callout) // LEANKEYS-HOOK: copy (type scale)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 400, height: 400)
        .task { // LEANKEYS-HOOK: settings-engine
            guard !hasScanned else { return } // LEANKEYS-HOOK: settings-engine
            let running = InstalledAppsScanner.runningRegularApps() // LEANKEYS-HOOK: settings-engine
            let excluded = existingBundleIds // LEANKEYS-HOOK: settings-engine
            availableApps = await Task.detached(priority: .userInitiated) { // LEANKEYS-HOOK: settings-engine
                InstalledAppsScanner.collect(excluding: excluded, runningApps: running) // LEANKEYS-HOOK: settings-engine
            }.value // LEANKEYS-HOOK: settings-engine
            hasScanned = true // LEANKEYS-HOOK: settings-engine
        } // LEANKEYS-HOOK: settings-engine
    }
}

// MARK: - App Picker Row

struct AppPickerRow: View {
    let name: String
    let bundleId: String
    let isRunning: Bool // LEANKEYS-HOOK: settings-engine
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 8) {
            AppIconView(bundleId: bundleId)
            VStack(alignment: .leading, spacing: 1) {
                // LEANKEYS-HOOK-BEGIN: settings-engine
                HStack(spacing: 5) {
                    Text(name).font(.callout) // LEANKEYS-HOOK: copy (type scale)
                    if isRunning {
                        Text("Đang chạy")
                            .font(.caption.weight(.medium)) // LEANKEYS-HOOK: copy (type scale)
                            .foregroundColor(.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
                // LEANKEYS-HOOK-END
                Text(bundleId).font(.caption.monospaced()).foregroundColor(.secondary).lineLimit(1) // LEANKEYS-HOOK: copy (type scale)
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.accentColor).font(.system(size: 14))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            isSelected ? Color.accentColor.opacity(0.1) :
                hovered ? Color(NSColor.controlBackgroundColor).opacity(0.4) : Color.clear
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { action() }
    }
}
