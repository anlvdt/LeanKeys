import Foundation

/// Thread-safe per-bundle-ID circuit breaker for Accessibility (AX) IPC calls.
///
/// After `failureThreshold` consecutive AX errors or timeouts for a given bundle ID, the breaker trips open for
/// `cooldownSeconds`. While open, callers skip blocking AX queries for that app and degrade cleanly to
/// registry-based text injection so a sluggish or hung app cannot stall the `CGEventTap` thread.
public final class AXCircuitBreaker {
    public static let shared = AXCircuitBreaker()

    public let failureThreshold: Int
    public let cooldownSeconds: TimeInterval
    private let clock: () -> TimeInterval

    private struct Entry {
        var consecutiveFailures: Int = 0
        var openUntil: TimeInterval?
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    public init(
        failureThreshold: Int = 3,
        cooldownSeconds: TimeInterval = 60.0,
        clock: @escaping () -> TimeInterval = { CFAbsoluteTimeGetCurrent() }
    ) {
        self.failureThreshold = max(1, failureThreshold)
        self.cooldownSeconds = max(0, cooldownSeconds)
        self.clock = clock
    }

    /// Returns `true` when AX queries may be attempted for `bundleID`, or `false` while the circuit is open.
    /// Once the cooldown elapses, the breaker enters a half-open state and allows one probe attempt.
    public func shouldAllow(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return true }
        let now = clock()
        return lock.withLock {
            guard var entry = entries[bundleID], let openUntil = entry.openUntil else { return true }
            if now < openUntil {
                return false
            }
            // Cooldown expired: transition to half-open (one failure re-trips immediately; success clears).
            entry.openUntil = nil
            entry.consecutiveFailures = failureThreshold - 1
            entries[bundleID] = entry
            return true
        }
    }

    /// Non-mutating check for whether `bundleID` is currently tripped open.
    public func isOpen(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        let now = clock()
        return lock.withLock {
            guard let openUntil = entries[bundleID]?.openUntil else { return false }
            return now < openUntil
        }
    }

    /// Records a successful (responsive) AX call, closing the circuit and resetting consecutive failures.
    public func recordSuccess(bundleID: String?) {
        guard let bundleID, !bundleID.isEmpty else { return }
        lock.withLock {
            _ = entries.removeValue(forKey: bundleID)
        }
    }

    /// Records a failed or timed-out AX call. Returns `true` if this call tripped (or kept) the breaker open.
    @discardableResult
    public func recordFailure(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        let now = clock()
        return lock.withLock {
            var entry = entries[bundleID] ?? Entry()
            entry.consecutiveFailures += 1
            if entry.consecutiveFailures >= failureThreshold {
                entry.openUntil = now + cooldownSeconds
                entries[bundleID] = entry
                return true
            }
            entries[bundleID] = entry
            return false
        }
    }

    /// An AX call slower than this counts as a failure even when it answered: the event tap was stalled that long.
    public static let slowCallMs: Double = 80

    /// Records one AX operation (every query it made, not only the first): a failure if any step failed or the whole
    /// took longer than `slowCallMs`, a success otherwise.
    public func record(bundleID: String?, succeeded: Bool, elapsedMs: Double) {
        if succeeded, elapsedMs <= Self.slowCallMs {
            recordSuccess(bundleID: bundleID)
        } else {
            recordFailure(bundleID: bundleID)
        }
    }

    /// Clears state for a single bundle ID, or all bundle IDs when `bundleID` is nil.
    public func reset(bundleID: String? = nil) {
        lock.withLock {
            if let bundleID {
                entries.removeValue(forKey: bundleID)
            } else {
                entries.removeAll()
            }
        }
    }
}

/// Retries of AX text injection (Spotlight can be busy for a moment). Bounded in time, not only in count: a key must
/// not wait on a slow app for more than `budgetMs` before the synthetic-event fallback runs (audit 2026-12-07).
public enum AXInjectRetry {
    public static let maxAttempts = 3
    public static let budgetMs: Double = 40
    public static let pauseMicros: UInt32 = 5000

    /// Whether attempt number `attempt` (0-based) may run, `elapsedMs` after the first started, with the breaker
    /// saying `allowed`.
    public static func mayTry(attempt: Int, elapsedMs: Double, allowed: Bool) -> Bool {
        guard attempt < maxAttempts, allowed else { return false }
        return attempt == 0 || elapsedMs + Double(pauseMicros) / 1000 < budgetMs
    }
}
