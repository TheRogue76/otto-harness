import Foundation
import HarnessDBus
import Synchronization

/// Tells which of some names on the session bus have an owner, and when they get another or lose it.
public final class BusNameWatch: Sendable {
    /// What is new about a name: that something has it, or has taken it over, or that nothing does any more.
    public struct News: Sendable, Equatable {
        public var name: String
        public var isOwned: Bool
    }

    /// The news in the order the bus told it, beginning with the names that have an owner already.
    public let news: AsyncStream<News>
    private let connection: DBusConnection

    private init(connection: DBusConnection, news: AsyncStream<News>) {
        self.connection = connection
        self.news = news
    }

    /// Starts watching `names`.
    public static func start(_ names: [String]) async throws -> BusNameWatch {
        try await start(names, on: .session())
    }

    static func start(_ names: [String], on connection: DBusConnection) async throws -> BusNameWatch {
        let (news, continuation) = AsyncStream.makeStream(of: News.self)
        let told = Mutex<Set<String>>([])
        connection.onSignal { message in
            guard let change = change(in: message), names.contains(change.name) else { return }
            told.withLock {
                $0.insert(change.name)
                continuation.yield(change)
            }
        }
        do {
            for name in names {
                try await connection.addMatch(rule(for: name))
                let isOwned = try await connection.call(
                    "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", [.string(name)]
                ).first == .boolean(true)
                told.withLock { if isOwned, !$0.contains(name) { continuation.yield(News(name: name, isOwned: true)) } }
            }
        } catch {
            connection.close()
            throw error
        }
        return BusNameWatch(connection: connection, news: news)
    }

    /// Whether nothing more will be heard, since the bus has gone.
    public var hasEnded: Bool { connection.isClosed }

    static func rule(for name: String) -> String {
        "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='\(name)'"
    }

    /// The news in a signal of the bus, or nil when it is about something else.
    static func change(in message: DBusMessage) -> News? {
        guard message.sender == "org.freedesktop.DBus", message.interface == "org.freedesktop.DBus", message.member == "NameOwnerChanged",
              message.body.count == 3, let name = message.body[0].string, let owner = message.body[2].string else { return nil }
        return News(name: name, isOwned: !owner.isEmpty)
    }
}
