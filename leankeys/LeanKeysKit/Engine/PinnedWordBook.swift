import Foundation

/// "Từ giữ nguyên": words the user typed in by hand that Vikey always leaves as typed. ASCII letters only, 2–38 of
/// them, at most 500, no duplicates (compared in lowercase).
///
/// Stored in `undo-rules.bin`, the file the removed ⌫⌫ learner shared with the pins (v2 snapshot). Whatever else an
/// older version saved there (learned rules, blocks) is read as opaque JSON and written back unchanged, so updating
/// never deletes a user's data and an older version can still read the file. A file that cannot be read or decoded is
/// never overwritten this session (ruling R16).
public final class PinnedWordBook {
    static let capacity = 500

    /// The v2 snapshot: `pinned` is the only field this book reads; the others ride along untouched.
    private struct Snapshot: Codable {
        var v = 2
        var rules: [JSONValue] = []
        var blocked: [String: JSONValue] = [:]
        var convert: [JSONValue]?
        var convertBlocked: [String: JSONValue]?
        var pinned: [String]?
    }

    private let store: LearnStore?
    private let lock = NSLock()
    private let saveQueue = DispatchQueue(label: "io.github.anlvdt.leankeys.pinned-words.save")
    /// Lowercased word → the word as the user typed it.
    private var pins: [String: String] = [:]
    /// Everything else in the loaded file, written back as it was.
    private var carried = Snapshot()
    private var savePending = false
    private var persistent: Bool
    private var _onChange: (() -> Void)?

    /// Loads saved words off the calling thread (`saveQueue`). `store == nil` keeps them in memory only.
    public init(store: LearnStore?) {
        self.store = store
        persistent = store != nil
        guard let store else { return }
        saveQueue.async { [self] in loadFromStore(store) }
    }

    /// Called on the main queue after a change.
    public var onChange: (() -> Void)? {
        get { lock.withLock { _onChange } }
        set { lock.withLock { _onChange = newValue } }
    }

    /// The pinned words as typed, sorted.
    public var words: [String] {
        lock.withLock { Array(pins.values) }.sorted { $0.lowercased() < $1.lowercased() }
    }

    /// Whether `keys` (matched in lowercase) is pinned.
    public func contains(_ keys: String) -> Bool {
        let lower = keys.lowercased()
        return lock.withLock { pins[lower] != nil }
    }

    /// Adds words, one per entry (trimmed); returns how many were added and skipped.
    @discardableResult
    public func pin(_ lines: [String]) -> (added: Int, skipped: Int) {
        var added = 0, skipped = 0
        lock.withLock {
            for line in lines {
                let word = line.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = word.lowercased()
                guard Self.pinnable(word), pins[lower] == nil, pins.count < Self.capacity else {
                    skipped += 1
                    continue
                }
                pins[lower] = word
                added += 1
            }
        }
        if added > 0 { didChange() }
        return (added, skipped)
    }

    public func unpin(_ word: String) {
        let removed = lock.withLock { pins.removeValue(forKey: word.lowercased()) != nil }
        if removed { didChange() }
    }

    /// Waits for the initial load and any queued save. For tests.
    func flush() {
        saveQueue.sync {}
        saveQueue.sync {}
    }

    static func pinnable(_ word: String) -> Bool {
        (2...38).contains(word.count) && word.unicodeScalars.allSatisfy { $0.isASCII && $0.properties.isAlphabetic }
            && !Exclusions.looksLikeSecret(word)
    }

    private func loadFromStore(_ store: LearnStore) {
        let data: Data?
        do { data = try store.load() } catch {
            lock.withLock { persistent = false }
            return
        }
        guard let data else { return }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            lock.withLock { persistent = false }
            return
        }
        let changed: Bool = lock.withLock {
            carried = snapshot
            for word in snapshot.pinned ?? [] where Self.pinnable(word) && pins.count < Self.capacity {
                let lower = word.lowercased()
                if pins[lower] == nil { pins[lower] = word }
            }
            return !pins.isEmpty
        }
        if changed { DispatchQueue.main.async { [weak self] in self?.onChange?() } }
    }

    private func didChange() {
        scheduleSave()
        DispatchQueue.main.async { [weak self] in self?.onChange?() }
    }

    /// Queues one save; changes made before it runs ride along.
    private func scheduleSave() {
        guard store != nil else { return }
        let schedule: Bool = lock.withLock {
            guard persistent, !savePending else { return false }
            savePending = true
            return true
        }
        guard schedule else { return }
        saveQueue.async { [self] in
            let snapshot: Snapshot? = lock.withLock {
                savePending = false
                guard persistent else { return nil }
                var s = carried
                s.pinned = Array(pins.values).sorted()
                return s
            }
            guard let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
            try? store?.save(data)
        }
    }
}

/// Any JSON value, kept as decoded so it can be written back unchanged.
enum JSONValue: Codable, Equatable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}
