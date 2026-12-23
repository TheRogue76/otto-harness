import Foundation

/// Agents the user has approved, kept in the helper's defaults.
public final class PairingStore: @unchecked Sendable {
    public struct Pairing: Codable, Sendable, Equatable {
        public var key: String
        public var displayName: String
        public var approvedAt: Date
        /// When the user allowed the agent live mode; nil until they do.
        public var liveApprovedAt: Date?

        public init(key: String, displayName: String, approvedAt: Date, liveApprovedAt: Date? = nil) {
            self.key = key
            self.displayName = displayName
            self.approvedAt = approvedAt
            self.liveApprovedAt = liveApprovedAt
        }
    }

    private let defaults: UserDefaults
    private let storageKey = "pairedAgents"
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var all: [Pairing] {
        lock.withLock { load() }.sorted { $0.approvedAt < $1.approvedAt }
    }

    public func isPaired(_ key: String) -> Bool {
        lock.withLock { load().contains { $0.key == key } }
    }

    public func approve(key: String, displayName: String) {
        lock.withLock {
            var pairings = load().filter { $0.key != key }
            pairings.append(Pairing(key: key, displayName: displayName, approvedAt: Date()))
            save(pairings)
        }
    }

    /// Whether the agent with `key` is paired and allowed live mode.
    public func isLiveApproved(_ key: String) -> Bool {
        lock.withLock { load().contains { $0.key == key && $0.liveApprovedAt != nil } }
    }

    /// Allows live mode for the paired agent with `key`; false, changing nothing, when it isn't paired.
    @discardableResult
    public func approveLive(key: String) -> Bool {
        lock.withLock {
            var pairings = load()
            guard let index = pairings.firstIndex(where: { $0.key == key }) else { return false }
            pairings[index].liveApprovedAt = Date()
            save(pairings)
            return true
        }
    }

    /// Forgets the agent with `key`, and its live mode with it.
    public func revoke(key: String) {
        lock.withLock { save(load().filter { $0.key != key }) }
    }

    private func load() -> [Pairing] {
        guard let data = defaults.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([Pairing].self, from: data)) ?? []
    }

    private func save(_ pairings: [Pairing]) {
        defaults.set(try? JSONEncoder().encode(pairings), forKey: storageKey)
        defaults.persist()
    }
}
