import AppKit
import SwiftUI

/// Opt-in picker sheet for LeanKeys' built-in Vietnamese abbreviation preset packs.
public struct ShortcutPresetSheet: View {
    public let packs: [ShortcutPresetPack]
    private let existingTriggers: Set<String>
    private let onAdd: ([ShortcutPresetEntry]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPackID: String
    @State private var selectedEntryIDs: Set<String> = []

    public init(
        packs: [ShortcutPresetPack] = ShortcutPresetCatalog.packs,
        existingTriggers: Set<String>,
        onAdd: @escaping ([ShortcutPresetEntry]) -> Void
    ) {
        self.packs = packs
        self.existingTriggers = Set(
            existingTriggers.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        )
        self.onAdd = onAdd
        _selectedPackID = State(initialValue: packs.first?.id ?? "")
    }

    private var currentPack: ShortcutPresetPack? {
        packs.first(where: { $0.id == selectedPackID }) ?? packs.first
    }

    private var orderedSelectedEntries: [ShortcutPresetEntry] {
        packs.flatMap(\.entries).filter {
            selectedEntryIDs.contains($0.id) && !isExisting($0)
        }
    }

    private var selectedCount: Int {
        orderedSelectedEntries.count
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            contentBody
            Divider()
            footer
        }
        .frame(width: 560, height: 440)
        .leanPageFont()
        .tint(LeanBrand.slate)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Bộ mẫu gõ tắt")
                .font(.title3.weight(.semibold))
            Text("Chọn gói hoặc từng mục muốn thêm. Các từ bạn đã có sẽ được giữ nguyên.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var contentBody: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(packs) { pack in
                    packRow(pack)
                }
            }
            .padding(8)
        }
        .frame(width: 196)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.45))
    }

    private func packRow(_ pack: ShortcutPresetPack) -> some View {
        let isSelected = currentPack?.id == pack.id
        let available = availableEntries(in: pack)
        let selectedInPack = available.filter { selectedEntryIDs.contains($0.id) }.count

        return Button {
            selectedPackID = pack.id
        } label: {
            HStack(spacing: 8) {
                Image(systemName: pack.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? LeanBrand.slate : .secondary)
                    .frame(width: 18)

                Text(pack.title)
                    .font(LeanType.secondary.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 4)

                Text(available.isEmpty ? "Đã có hết" : "\(selectedInPack)/\(pack.entries.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(selectedInPack > 0 ? LeanBrand.slate : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(
                                selectedInPack > 0
                                    ? LeanBrand.slate.opacity(0.14)
                                    : Color(NSColor.separatorColor).opacity(0.25)
                            )
                    )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? LeanBrand.slate.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailPane: some View {
        if let pack = currentPack {
            let available = availableEntries(in: pack)
            let allAvailableSelected = !available.isEmpty && available.allSatisfy { selectedEntryIDs.contains($0.id) }

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    Text(pack.subtitle)
                        .leanSecondary()
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Button(allAvailableSelected ? "Bỏ chọn" : "Chọn tất cả") {
                        toggleAll(in: pack, select: !allAvailableSelected)
                    }
                    .controlSize(.small)
                    .disabled(available.isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(pack.entries) { entry in
                            entryRow(entry)
                            if entry.id != pack.entries.last?.id {
                                Divider().padding(.leading, 36)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text("Không có bộ mẫu nào")
                .leanSecondary()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func entryRow(_ entry: ShortcutPresetEntry) -> some View {
        let alreadyExists = isExisting(entry)
        let isChecked = !alreadyExists && selectedEntryIDs.contains(entry.id)

        return HStack(spacing: 10) {
            Toggle(
                "Chọn \(entry.trigger)",
                isOn: Binding(
                    get: { isChecked },
                    set: { newValue in
                        guard !alreadyExists else { return }
                        if newValue {
                            selectedEntryIDs.insert(entry.id)
                        } else {
                            selectedEntryIDs.remove(entry.id)
                        }
                    }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(alreadyExists)

            Text(entry.trigger)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(alreadyExists ? .secondary : .primary)
                .frame(minWidth: 78, alignment: .leading)

            Image(systemName: "arrow.right")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            Text(entry.replacement)
                .font(LeanType.secondary)
                .foregroundStyle(alreadyExists ? .secondary : .primary)
                .lineLimit(1)
                .help(entry.replacement)

            Spacer(minLength: 6)

            if alreadyExists {
                Text("Đã có")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(NSColor.separatorColor).opacity(0.25)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .opacity(alreadyExists ? 0.65 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !alreadyExists else { return }
            if selectedEntryIDs.contains(entry.id) {
                selectedEntryIDs.remove(entry.id)
            } else {
                selectedEntryIDs.insert(entry.id)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(selectedCount > 0 ? "Đã chọn \(selectedCount) mục" : "Chưa chọn mục nào")
                .leanSecondary()
                .monospacedDigit()
            Spacer()
            Button("Huỷ") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(selectedCount > 0 ? "Thêm \(selectedCount) mục" : "Thêm") {
                onAdd(orderedSelectedEntries)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func isExisting(_ entry: ShortcutPresetEntry) -> Bool {
        existingTriggers.contains(entry.id)
    }

    private func availableEntries(in pack: ShortcutPresetPack) -> [ShortcutPresetEntry] {
        pack.entries.filter { !isExisting($0) }
    }

    private func toggleAll(in pack: ShortcutPresetPack, select: Bool) {
        for entry in availableEntries(in: pack) {
            if select {
                selectedEntryIDs.insert(entry.id)
            } else {
                selectedEntryIDs.remove(entry.id)
            }
        }
    }
}
