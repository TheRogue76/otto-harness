import Foundation
import HarnessDBus
import HarnessProtocol
import Synchronization

/// Keeps the keys of the models the user gave an address for, in the desktop's own keyring, through the
/// Secret Service, and nowhere else.
public struct SecretService: Sendable {
    static let service = "org.freedesktop.secrets"
    static let path = "/org/freedesktop/secrets"
    static let interface = "org.freedesktop.Secret"

    /// What the items are filed under, so that the dev and the released helper keep their own.
    let owner: String

    public init(owner: String) {
        self.owner = owner
    }

    /// Why keys can't be kept here; nil when they can.
    public func problem() async -> String? {
        guard let connection = try? await SessionBus.shared.connection() else { return "There is no session bus here, so a key can't be kept." }
        for method in ["ListNames", "ListActivatableNames"] {
            let names = try? await connection.call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", method).first?.elements
            if names?.contains(where: { $0.string == Self.service }) == true { return nil }
        }
        return "This desktop has no keyring (GNOME Keyring, KWallet or another Secret Service), so a key can't be kept."
    }

    /// The key kept for `address`; nil when there is none or the user left the keyring locked.
    public func key(for address: String) async throws -> String? {
        let connection = try await SessionBus.shared.connection()
        guard let item = try await items(for: address, on: connection).first else { return nil }
        let session = try await openSession(on: connection)
        let reply = try await connection.call(Self.service, item, "\(Self.interface).Item", "GetSecret", [.objectPath(session)], timeout: .seconds(10))
        close(session, on: connection)
        guard let fields = reply.first?.fields, fields.count == 4, let bytes = fields[2].elements else { return nil }
        let text = String(decoding: bytes.compactMap { $0.int.flatMap(UInt8.init(exactly:)) }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }

    /// How the key for an address is kept.
    public enum Standing: Sendable { case none, locked, readable }

    /// How the key for `address` is kept, which asks the user nothing.
    public func standing(of address: String) async -> Standing {
        guard let connection = try? await SessionBus.shared.connection(), let found = try? await search(attributes(address), on: connection) else { return .none }
        return !found.unlocked.isEmpty ? .readable : found.locked.isEmpty ? .none : .locked
    }

    /// The addresses a key is kept for, which asks the user nothing.
    public func addresses() async -> [String] {
        guard let connection = try? await SessionBus.shared.connection(), let found = try? await search(attributes(nil), on: connection) else { return [] }
        var addresses: Set<String> = []
        for item in found.unlocked + found.locked {
            let asked = [DBusValue.string("\(Self.interface).Item"), .string("Attributes")]
            let reply = try? await connection.call(Self.service, item, "org.freedesktop.DBus.Properties", "Get", asked, timeout: .seconds(5))
            if let address = reply?.first?.unwrapped.dictionary?["address"]?.string { addresses.insert(address) }
        }
        return addresses.sorted()
    }

    /// Keeps `key` for `address` in place of an earlier one, or forgets it when it is empty.
    public func keep(_ key: String, for address: String) async throws {
        let connection = try await SessionBus.shared.connection()
        guard !key.isEmpty else {
            for item in try await items(for: address, on: connection) {
                let prompt = try await connection.call(Self.service, item, "\(Self.interface).Item", "Delete").first?.string
                _ = try await answer(prompt, on: connection)
            }
            return
        }
        let collection = try await collection(on: connection)
        try await unlock([collection], on: connection)
        let session = try await openSession(on: connection)
        defer { close(session, on: connection) }
        let properties = DBusValue.properties([
            "\(Self.interface).Item.Label": .string("\(HarnessProduct.displayName): key for \(address)"), "\(Self.interface).Item.Attributes": attributes(address),
        ])
        let secret = DBusValue.structure([
            .objectPath(session), .array(element: "y", []), .array(element: "y", key.utf8.map(DBusValue.byte)), .string("text/plain; charset=utf8"),
        ])
        let made = try await connection.call(
            Self.service, collection, "\(Self.interface).Collection", "CreateItem", [properties, secret, .boolean(true)], timeout: .seconds(10)
        )
        guard made.count == 2 else { throw Self.refused }
        if made[0].string == "/", try await answer(made[1].string, on: connection) == nil { throw Self.refused }
    }

    private static let refused = RPCError(code: RPCErrorCode.permissionMissing, message: "The keyring didn't take the key, so it wasn't kept.")

    /// What the item for `address` is filed under, or what all of them are.
    func attributes(_ address: String?) -> DBusValue {
        var values = ["xdg:schema": HarnessProduct.linuxAppID, "owner": owner]
        values["address"] = address
        return .array(element: "{ss}", values.sorted { $0.key < $1.key }.map { .dictEntry(.string($0.key), .string($0.value)) })
    }

    private func search(_ attributes: DBusValue, on connection: DBusConnection) async throws -> (unlocked: [String], locked: [String]) {
        let found = try await connection.call(
            Self.service, Self.path, "\(Self.interface).Service", "SearchItems", [attributes], timeout: .seconds(10)
        ).map { ($0.elements ?? []).compactMap(\.string) }
        return found.count == 2 ? (found[0], found[1]) : ([], [])
    }

    /// The items for `address`, once the user has unlocked the keyring if all of them are locked.
    private func items(for address: String, on connection: DBusConnection) async throws -> [String] {
        let found = try await search(attributes(address), on: connection)
        guard found.unlocked.isEmpty, !found.locked.isEmpty else { return found.unlocked }
        try await unlock(found.locked, on: connection)
        return found.locked
    }

    /// The keyring new items go into, made with the user when there is none yet.
    private func collection(on connection: DBusConnection) async throws -> String {
        let known = try await connection.call(
            Self.service, Self.path, "\(Self.interface).Service", "ReadAlias", [.string("default")], timeout: .seconds(10)
        ).first?.string
        if let known, known != "/" { return known }
        let made = try await connection.call(
            Self.service, Self.path, "\(Self.interface).Service", "CreateCollection",
            [.properties(["\(Self.interface).Collection.Label": .string("Login")]), .string("default")], timeout: .seconds(10)
        )
        if let path = made.first?.string, path != "/" { return path }
        guard made.count == 2, let path = try await answer(made[1].string, on: connection)?.string, path != "/" else { throw Self.refused }
        return path
    }

    private func unlock(_ objects: [String], on connection: DBusConnection) async throws {
        let reply = try await connection.call(
            Self.service, Self.path, "\(Self.interface).Service", "Unlock", [.array(element: "o", objects.map(DBusValue.objectPath))], timeout: .seconds(10)
        )
        guard reply.count == 2, reply[1].string != "/" else { return }
        guard try await answer(reply[1].string, on: connection) != nil else {
            throw RPCError(code: RPCErrorCode.permissionMissing, message: "The keyring stayed locked.")
        }
    }

    private func openSession(on connection: DBusConnection) async throws -> String {
        let reply = try await connection.call(
            Self.service, Self.path, "\(Self.interface).Service", "OpenSession", [.string("plain"), .variant(.string(""))], timeout: .seconds(10)
        )
        guard reply.count == 2, let session = reply[1].string else { throw Self.refused }
        return session
    }

    private func close(_ session: String, on connection: DBusConnection) {
        Task { _ = try? await connection.call(Self.service, session, "\(Self.interface).Session", "Close") }
    }

    /// Shows the keyring's prompt at `path` and gives its result once the user has answered; nil when
    /// they dismissed it, and an empty string when there was nothing to ask.
    private func answer(_ path: String?, on connection: DBusConnection) async throws -> DBusValue? {
        guard let path, path != "/" else { return .string("") }
        let rule = "type='signal',interface='\(Self.interface).Prompt',member='Completed',path='\(path)'"
        try await connection.addMatch(rule)
        let (answers, sink) = AsyncStream.makeStream(of: [DBusValue].self)
        let handler = connection.onSignal { message in
            if message.path == path, message.member == "Completed" { sink.yield(message.body) }
        }
        _ = try await connection.call(Self.service, path, "\(Self.interface).Prompt", "Prompt", [.string("")], timeout: .seconds(10))
        let patience = Task {
            try? await Task.sleep(for: .seconds(180))
            sink.finish()
        }
        var body: [DBusValue]?
        for await answered in answers {
            body = answered
            break
        }
        patience.cancel()
        connection.removeSignalHandler(handler)
        try? await connection.removeMatch(rule)
        guard let body, body.count == 2, body[0].bool == false else { return nil }
        return body[1].unwrapped
    }
}
