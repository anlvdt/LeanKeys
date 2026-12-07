import Foundation

/// How long LeanKeys takes to decide what a key does, measured on this Mac for the last `capacity` keys the engine
/// handled: from the moment the key reaches the event tap to the moment its result is ready, without the deliberate
/// waits between injected backspaces and characters (those belong to the app's compatibility, not to LeanKeys).
/// Shown in Giới thiệu, so the claim "nhanh" is a number the user can check.
///
/// Holds durations only: no key, no character, no time of day. Memory only, never logged or stored. `record` runs on
/// the event-tap thread and costs a lock and a store; `summary` runs on main and sorts a copy.
public final class KeyLatency {
    public static let shared = KeyLatency()

    public static let capacity = 500

    public struct Summary: Equatable {
        /// Keys measured (at most `capacity`).
        public let count: Int
        /// Median, in milliseconds.
        public let median: Double
        /// 95th percentile, in milliseconds.
        public let p95: Double
    }

    private let lock = NSLock()
    private var samples = [Float](repeating: 0, count: KeyLatency.capacity)
    private var next = 0
    private var filled = 0

    init() {}

    /// One key's processing time, in seconds. Negative or absurd values (a clock jump) are dropped.
    public func record(seconds: Double) {
        guard seconds >= 0, seconds < 1 else { return }
        let ms = Float(seconds * 1000)
        lock.lock()
        samples[next] = ms
        next = (next + 1) % Self.capacity
        if filled < Self.capacity { filled += 1 }
        lock.unlock()
    }

    /// nil until a key was measured.
    public func summary() -> Summary? {
        lock.lock()
        let values = Array(samples.prefix(filled))
        lock.unlock()
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        func percentile(_ p: Double) -> Double {
            Double(sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * p).rounded()))])
        }
        return Summary(count: sorted.count, median: percentile(0.5), p95: percentile(0.95))
    }

    /// "0,27 ms": two decimals under 10 ms, Vietnamese decimal comma.
    public static func format(milliseconds ms: Double) -> String {
        let text = ms < 10 ? String(format: "%.2f", ms) : String(format: "%.0f", ms)
        return text.replacingOccurrences(of: ".", with: ",") + " ms"
    }

    /// The line in Giới thiệu.
    public static func aboutLine(_ summary: Summary?) -> String {
        guard let summary else { return "Gõ vài phím để đo tốc độ xử lý trên máy này" }
        return "Xử lý mỗi phím: \(format(milliseconds: summary.median)) (trung vị), "
            + "\(format(milliseconds: summary.p95)) (95 %) · \(summary.count) phím gần nhất trên máy này"
    }

    /// Clears what was measured. For tests.
    func reset() {
        lock.lock()
        next = 0
        filled = 0
        lock.unlock()
    }
}
