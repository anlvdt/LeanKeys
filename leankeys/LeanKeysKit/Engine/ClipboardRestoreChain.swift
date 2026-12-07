import Foundation

/// Which clipboard to put back after the clipboard injection method pastes a replacement, when edits come close
/// together (audit 2026-12-07). Each paste overwrites the pasteboard and restores it 120 ms later. Before this, a
/// second edit inside that window saved the first edit's text as "the original", so the user's own clipboard was lost.
///
/// The chain keeps the user's clipboard from the first paste until the last restore. A restore only runs for the
/// newest paste, and only if nobody wrote to the pasteboard since. A copy by the user in between starts a new chain
/// with that copy as the original. Thread-safe: pastes happen on the event tap thread, restores on a utility queue.
public final class ClipboardRestoreChain<Snapshot> {
    public struct Token: Equatable {
        let generation: Int
        let changeCount: Int
    }

    private let lock = NSLock()
    private var original: Snapshot?
    private var lastWrittenChangeCount: Int?
    private var generation = 0

    public init() {}

    /// Before a paste. `currentChangeCount` is the pasteboard's now. Returns true when the caller must take a fresh
    /// snapshot of the pasteboard (it holds the user's content, not a paste of ours waiting to be restored).
    public func needsSnapshot(currentChangeCount: Int) -> Bool {
        lock.withLock {
            original == nil || lastWrittenChangeCount != currentChangeCount
        }
    }

    /// After writing the paste text. `snapshot` is the fresh snapshot when `needsSnapshot` said so, else nil (the
    /// chain keeps the original it has). Returns the token to hand to `restoreIfLatest`.
    public func didWrite(snapshot: Snapshot?, changeCount: Int) -> Token {
        lock.withLock {
            if let snapshot { original = snapshot }
            lastWrittenChangeCount = changeCount
            generation += 1
            return Token(generation: generation, changeCount: changeCount)
        }
    }

    /// When the restore timer fires. Returns the original to put back if `token` is still the newest paste and the
    /// pasteboard still holds it; then the chain ends. A newer paste returns nil and keeps the chain. A write by
    /// someone else returns nil and ends the chain (their content stays).
    public func restoreIfLatest(_ token: Token, currentChangeCount: Int) -> Snapshot? {
        lock.withLock {
            guard token.generation == generation else { return nil }
            defer { original = nil; lastWrittenChangeCount = nil }
            guard currentChangeCount == token.changeCount else { return nil }
            return original
        }
    }

    /// Atomically snapshots the user's pasteboard if needed, executes `write` (returning the new `changeCount`),
    /// and updates chain state under `lock` so concurrent restores cannot interleave between read, write, and token issue.
    public func performPaste(currentChangeCount: () -> Int, snapshot: () -> Snapshot, write: () -> Int) -> Token {
        lock.withLock {
            if original == nil || lastWrittenChangeCount != currentChangeCount() {
                original = snapshot()
            }
            let newCount = write()
            lastWrittenChangeCount = newCount
            generation += 1
            return Token(generation: generation, changeCount: newCount)
        }
    }

    /// Atomically verifies `token` is still the latest paste and the pasteboard is unmodified, then invokes `restore`
    /// while holding `lock` so a concurrent paste on the event-tap thread cannot snapshot or overwrite mid-restore.
    @discardableResult
    public func performRestore(_ token: Token, currentChangeCount: () -> Int, restore: (Snapshot) -> Void) -> Bool {
        lock.withLock {
            guard token.generation == generation else { return false }
            defer { original = nil; lastWrittenChangeCount = nil }
            guard currentChangeCount() == token.changeCount, let orig = original else { return false }
            restore(orig)
            return true
        }
    }
}
