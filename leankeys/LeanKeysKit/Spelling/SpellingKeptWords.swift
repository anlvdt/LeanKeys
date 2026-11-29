import Foundation

/// Words the user just chose to keep as typed (a ⌫⌫ that undid an auto-correct). Memory only, never written to disk.
/// Case-insensitive, at most 200 words, the oldest dropped first. Safe to read from the scan queue.
public final class SpellingKeptWords {
    public static let shared = SpellingKeptWords()
    static let capacity = 200

    private let lock = NSLock()
    private var order: [String] = []
    private var set: Set<String> = []

    public init() {}

    public func keep(_ word: String) {
        let key = word.lowercased()
        guard !key.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        if set.contains(key) {
            order.removeAll { $0 == key }
        } else if order.count >= Self.capacity {
            set.remove(order.removeFirst())
        }
        order.append(key)
        set.insert(key)
    }

    public func contains(_ word: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return set.contains(word.lowercased())
    }

    public func removeAll() {
        lock.lock(); defer { lock.unlock() }
        order.removeAll()
        set.removeAll()
    }
}
