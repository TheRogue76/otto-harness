import Foundation

/// Values kept by key for reuse, each with the facts it was made under: one is handed back only
/// while those facts still hold and, given a lifetime, while it is younger than that. At most
/// `capacity` are kept, the least recently used dropped first.
package final class KeptValues<Key: Hashable, Basis: Equatable, Value>: @unchecked Sendable {
    private struct Entry {
        var value: Value
        var basis: Basis
        var kept: ContinuousClock.Instant
        var used: UInt64
    }

    private let capacity: Int
    private let lifetime: Duration?
    private let now: @Sendable () -> ContinuousClock.Instant
    private let lock = NSLock()
    private var entries: [Key: Entry] = [:]
    private var uses: UInt64 = 0

    package init(capacity: Int, lifetime: Duration? = nil, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        self.capacity = max(1, capacity)
        self.lifetime = lifetime
        self.now = now
    }

    /// The value kept for `key`, or nil when none is, it was made under facts other than `basis`,
    /// or it outlived its lifetime; a value that no longer holds is dropped.
    package func value(for key: Key, basis: Basis) -> Value? {
        lock.withLock {
            guard var entry = entries[key] else { return nil }
            if let lifetime, now() - entry.kept >= lifetime {
                entries[key] = nil
                return nil
            }
            guard entry.basis == basis else {
                entries[key] = nil
                return nil
            }
            uses += 1
            entry.used = uses
            entries[key] = entry
            return entry.value
        }
    }

    /// Keeps `value` for `key`, made under `basis`, in place of anything kept for it before.
    package func keep(_ value: Value, for key: Key, basis: Basis) {
        lock.withLock {
            uses += 1
            entries[key] = Entry(value: value, basis: basis, kept: now(), used: uses)
            while entries.count > capacity, let oldest = entries.min(by: { $0.value.used < $1.value.used })?.key {
                entries[oldest] = nil
            }
        }
    }

    /// Drops what is kept for `key`.
    package func forget(_ key: Key) {
        lock.withLock { entries[key] = nil }
    }

    /// How many values are kept.
    package var count: Int {
        lock.withLock { entries.count }
    }
}

extension KeptValues where Basis == Bool {
    /// The value kept for `key`, for values that hold whatever the facts.
    package func value(for key: Key) -> Value? {
        value(for: key, basis: true)
    }

    /// Keeps `value` for `key`, for values that hold whatever the facts.
    package func keep(_ value: Value, for key: Key) {
        keep(value, for: key, basis: true)
    }
}
