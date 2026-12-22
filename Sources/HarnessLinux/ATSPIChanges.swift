import Foundation
import HarnessCore
import HarnessDBus
import Synchronization

/// Listens for the events an app sends on the accessibility bus when its UI changes, from the
/// first action on the app until it has gone a while without one.
actor ATSPIChanges {
    static let shared = ATSPIChanges()

    /// The events asked for: the ones that tell what an action changed.
    static let events = [
        "object:state-changed", "object:children-changed", "object:property-change", "object:text-changed",
        "object:selection-changed", "object:visible-data-changed", "window:create", "window:destroy", "window:activate",
    ]
    /// How long an app's events are listened for after the last action on it.
    static let idle = Duration.seconds(60)
    static let registry = "org.a11y.atspi.Registry"
    static let registryPath = "/org/a11y/atspi/registry"

    /// Where listening to one app stands.
    private enum Listening {
        case starting(Task<ChangeCounter?, Never>)
        case on(ChangeCounter)
        case stopping(Task<Void, Never>)
    }

    /// The counters the connection's reading thread adds to, by the app's bus name.
    private final class Counters: Sendable {
        private let entries = Mutex<[String: ChangeCounter]>([:])

        func counter(for bus: String) -> ChangeCounter? {
            entries.withLock { $0[bus] }
        }

        func set(_ counter: ChangeCounter?, for bus: String) {
            entries.withLock { $0[bus] = counter }
        }

        func removeAll() {
            entries.withLock { $0.removeAll() }
        }
    }

    private let counters = Counters()
    private var connection: DBusConnection?
    private var handler: UUID?
    private var apps: [String: Listening] = [:]
    private var used: [String: ContinuousClock.Instant] = [:]
    private var refused: Set<String> = []
    private var sweeping = false

    /// A watch on the changes the app reports from now, or nil when its events can't be
    /// listened for.
    func watch(_ bus: String, on connection: DBusConnection) async -> ChangeWatch? {
        if self.connection !== connection { adopt(connection) }
        guard !refused.contains(bus) else { return nil }
        while true {
            switch apps[bus] {
            case .on(let counter):
                used[bus] = .now
                return ChangeWatch(counter)
            case .starting(let task):
                return await task.value.map { ChangeWatch($0) }
            case .stopping(let task):
                await task.value
                if case .stopping = apps[bus] { apps[bus] = nil }
            case nil:
                let counters = counters
                let task = Task { await Self.start(bus, on: connection, counters: counters) }
                apps[bus] = .starting(task)
                let counter = await task.value
                guard self.connection === connection else { return nil }
                guard let counter else {
                    apps[bus] = nil
                    refused.insert(bus)
                    return nil
                }
                apps[bus] = .on(counter)
                used[bus] = .now
                if !sweeping {
                    sweeping = true
                    Task { await self.sweep() }
                }
                return ChangeWatch(counter)
            }
        }
    }

    /// Starts over on a new connection to the bus, which knows none of the old one's listeners.
    private func adopt(_ connection: DBusConnection) {
        if let old = self.connection, let handler { old.removeSignalHandler(handler) }
        self.connection = connection
        apps = [:]
        used = [:]
        refused = []
        counters.removeAll()
        let counters = counters
        handler = connection.onSignal { message in
            guard let sender = message.sender, message.interface?.hasPrefix("org.a11y.atspi.Event.") == true else { return }
            counters.counter(for: sender)?.note()
        }
    }

    /// Stops listening to the apps that went `idle` without an action, until none are left.
    private func sweep() async {
        while !used.isEmpty {
            try? await Task.sleep(for: .seconds(15))
            let now = ContinuousClock.now
            for (bus, last) in used where now - last >= Self.idle {
                guard case .on = apps[bus], let connection else { continue }
                used[bus] = nil
                counters.set(nil, for: bus)
                let task = Task { await Self.stop(bus, on: connection) }
                apps[bus] = .stopping(task)
                await task.value
                if case .stopping = apps[bus] { apps[bus] = nil }
            }
        }
        sweeping = false
    }

    static func rules(for bus: String) -> [String] {
        ["Object", "Window"].map { "type='signal',sender='\(bus)',interface='org.a11y.atspi.Event.\($0)'" }
    }

    /// Asks the bus for the app's events and the registry to have the app send them; nil when
    /// either refuses.
    private static func start(_ bus: String, on connection: DBusConnection, counters: Counters) async -> ChangeCounter? {
        let counter = ChangeCounter()
        counters.set(counter, for: bus)
        do {
            for rule in rules(for: bus) { try await connection.addMatch(rule) }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for event in events {
                    group.addTask {
                        _ = try await connection.call(
                            registry, registryPath, registry, "RegisterEvent", [.string(event), .array(element: "s", []), .string(bus)],
                            timeout: ATSPI.timeout
                        )
                    }
                }
                try await group.waitForAll()
            }
            return counter
        } catch {
            counters.set(nil, for: bus)
            await stop(bus, on: connection)
            return nil
        }
    }

    private static func stop(_ bus: String, on connection: DBusConnection) async {
        guard !connection.isClosed else { return }
        for rule in rules(for: bus) { try? await connection.removeMatch(rule) }
        await withTaskGroup(of: Void.self) { group in
            for event in events {
                group.addTask {
                    _ = try? await connection.call(
                        registry, registryPath, registry, "DeregisterEvent", [.string(event), .string(bus)], timeout: ATSPI.timeout
                    )
                }
            }
        }
    }
}
