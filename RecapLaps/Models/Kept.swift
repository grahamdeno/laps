import Foundation

/// Answers that only depend on what was asked, kept in memory so the same words aren't worked out again (0.34): names, dates and project names are compared
/// thousands of times after each change. Never written anywhere; emptied when it grows past `most`.
final class Kept<K: Hashable, V>: @unchecked Sendable {
    private let lock = NSLock()
    private var have: [K: V] = [:]
    private let most: Int
    init(most: Int = 20_000) { self.most = most }

    func value(_ key: K, _ make: () -> V) -> V {
        lock.lock()
        if let v = have[key] { lock.unlock(); return v }
        lock.unlock()
        // Worked out outside the lock: one answer may need another.
        let v = make()
        lock.lock()
        if have.count >= most { have.removeAll(keepingCapacity: true) }
        have[key] = v
        lock.unlock()
        return v
    }
}
