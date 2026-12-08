import Foundation

/// A single built-in gõ tắt entry inside a preset pack.
public struct ShortcutPresetEntry: Identifiable, Codable, Equatable, Hashable {
    public let trigger: String
    public let replacement: String

    public var id: String { trigger.lowercased() }

    public init(trigger: String, replacement: String) {
        self.trigger = trigger
        self.replacement = replacement
    }
}

/// A themed collection of built-in gõ tắt entries that users can opt into.
public struct ShortcutPresetPack: Identifiable, Codable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let symbol: String
    public let entries: [ShortcutPresetEntry]

    public init(id: String, title: String, subtitle: String, symbol: String, entries: [ShortcutPresetEntry]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.entries = entries
    }
}

/// Result of merging preset entries into an existing user shortcut list without overwriting existing keys.
public struct ShortcutPresetMergeResult<Item> {
    public let items: [Item]
    public let addedCount: Int
    public let skippedCount: Int

    public init(items: [Item], addedCount: Int, skippedCount: Int) {
        self.items = items
        self.addedCount = addedCount
        self.skippedCount = skippedCount
    }
}

/// Built-in Vietnamese abbreviation preset catalog and safe opt-in merge logic.
public enum ShortcutPresetCatalog {
    public static let packs: [ShortcutPresetPack] = {
        guard let url = Bundle.module.url(forResource: "ShortcutPresets", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? load(from: data) else {
            return []
        }
        return decoded
    }()

    public static func load(from data: Data) throws -> [ShortcutPresetPack] {
        try JSONDecoder().decode([ShortcutPresetPack].self, from: data)
    }

    /// Appends `selected` entries into `existing` without overwriting any trigger already present (case-insensitive).
    public static func merge<Item>(
        selected: [ShortcutPresetEntry],
        into existing: [Item],
        keyOf: (Item) -> String,
        makeItem: (String, String) -> Item
    ) -> ShortcutPresetMergeResult<Item> {
        var result = existing
        var seen = Set(
            existing.map { keyOf($0).trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
        )
        var addedCount = 0
        var skippedCount = 0

        for entry in selected {
            let trigger = entry.trigger.trimmingCharacters(in: .whitespaces)
            guard !trigger.isEmpty, !entry.replacement.isEmpty else { continue }
            let normalized = trigger.lowercased()
            if seen.contains(normalized) {
                skippedCount += 1
                continue
            }
            seen.insert(normalized)
            result.append(makeItem(trigger, entry.replacement))
            addedCount += 1
        }

        return ShortcutPresetMergeResult(items: result, addedCount: addedCount, skippedCount: skippedCount)
    }
}
