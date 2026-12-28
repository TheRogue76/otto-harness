import Foundation
import Synchronization

/// Which modifier keys are down, through KWin's `org_kde_kwin_keystate`, which it offers to programs whose desktop entry
/// asks for it.
public final class WaylandKeystate: Sendable {
    /// The interface's name, as a desktop entry asks for it.
    public static let interface = "org_kde_kwin_keystate"

    /// The numbers the protocol gives Alt, Control, Shift, Meta and AltGr.
    static let modifiers: ClosedRange<UInt32> = 3...7

    private let connection: WaylandConnection
    private let object: UInt32
    private let held = Mutex<Set<UInt32>>([])

    private init(connection: WaylandConnection, object: UInt32) {
        (self.connection, self.object) = (connection, object)
    }

    /// Follows the keys on `connection`; fails when the compositor doesn't offer it.
    public static func make(on connection: WaylandConnection) async throws -> WaylandKeystate {
        let (registry, globals) = try await connection.globals()
        guard let global = globals.first(where: { $0.interface == interface && $0.version >= 5 }) else {
            throw WaylandError.missingGlobal(interface)
        }
        let object = try connection.bind(global, registry: registry, version: 5)
        let watcher = WaylandKeystate(connection: connection, object: object)
        connection.listen(object) { [weak watcher] event in
            guard event.opcode == 0 else { return }
            watcher?.take(key: try event.uint(), state: try event.uint())
        }
        return watcher
    }

    private func take(key: UInt32, state: UInt32) {
        guard Self.modifiers.contains(key) else { return }
        held.withLock { held in
            if state == 0 { held.remove(key) } else { held.insert(key) }
        }
    }

    /// Whether a modifier is down now.
    public func isHeld() async throws -> Bool {
        try connection.send(object, 0)
        try await connection.roundtrip()
        return held.withLock { !$0.isEmpty }
    }

    /// Whether the connection to the compositor has ended.
    public var isClosed: Bool { connection.isClosed }

    /// Ends the connection.
    public func close() { connection.close() }
}
