import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// The keys Otto asks the desktop for.
public enum LinuxShortcut: String, CaseIterable, Sendable {
    /// Stops every agent.
    case stop = "stop-agents"
    /// Opens the talk bar.
    case ask

    /// What the desktop's dialog and settings call it.
    var description: String {
        switch self {
        case .stop: "Stop every agent"
        case .ask: "Ask \(HarnessProduct.displayName)"
        }
    }

    /// The keys that are suggested to the user: for stopping those of the Mac with Super for ⌘, and for
    /// asking Ctrl+Alt+Space, since Ctrl+Space completes code in many editors.
    var preferredTrigger: String {
        switch self {
        case .stop: "CTRL+ALT+LOGO+period"
        case .ask: "CTRL+ALT+space"
        }
    }

    /// The suggested keys as people write them.
    public var suggestedKeys: String { LinuxShortcuts.readable(preferredTrigger) }

    /// What a shortcut does: its keys go down, or come up again.
    public enum Press: Sendable { case pressed, released }
}

/// Which shortcuts are held down, by what the desktop says: GNOME says pressed again and again while
/// the keys are held, of which only the first counts.
struct HeldShortcuts {
    /// How long after the last pressed another one is a new press, for a release that was never told:
    /// longer than keys are held before they repeat.
    static let forgotten: Duration = .seconds(2.5)

    private var held: [LinuxShortcut: ContinuousClock.Instant] = [:]

    /// What a pressed at `now` means: nothing while the keys are held.
    mutating func activated(_ shortcut: LinuxShortcut, at now: ContinuousClock.Instant = .now) -> [LinuxShortcut.Press] {
        let last = held.updateValue(now, forKey: shortcut)
        guard let last else { return [.pressed] }
        return now - last > Self.forgotten ? [.released, .pressed] : []
    }

    /// What a released means: nothing for keys that weren't down.
    mutating func deactivated(_ shortcut: LinuxShortcut) -> [LinuxShortcut.Press] {
        held.removeValue(forKey: shortcut) == nil ? [] : [.released]
    }
}

/// Otto's shortcuts on GNOME and KDE, through the GlobalShortcuts portal: each bound once with the
/// user's approval, then listened for whenever the helper runs. The desktop keeps only the shortcuts
/// of the last session that bound any, so one session binds all of them, and a new one takes over when
/// they change.
public actor LinuxShortcuts {
    public static let shared = LinuxShortcuts()

    init() {}
    static let interface = "org.freedesktop.portal.GlobalShortcuts"

    /// The app ID the shortcuts are bound for; the portal needs one, and a connection can register
    /// only before its first portal call, so the shortcuts have a connection of its own.
    private var appID = HarnessProduct.linuxAppID
    private var appName = HarnessProduct.displayName
    private var command = HarnessProduct.commandName

    /// Names the helper's variant and the CLI's path, before `start`.
    public func configure(appID: String, appName: String, command: String) {
        self.appID = appID
        self.appName = appName
        self.command = command
    }

    /// The desktop entry the portal looks the app ID up in: a hidden one, which packages ship
    /// and `grant` writes for the user when none is installed.
    var desktopEntry: String {
        """
        [Desktop Entry]
        Type=Application
        Name=\(appName)
        Comment=Lets coding agents see and operate your apps
        Exec=\(command) doctor
        Terminal=true
        NoDisplay=true

        """
    }

    /// Writes the desktop entry to the user's applications folder when no data folder has one.
    func installDesktopEntry(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> Bool {
        let data = environment["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? "\(HarnessPaths.homeDirectory)/.local/share"
        let system = (environment["XDG_DATA_DIRS"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/local/share:/usr/share").split(separator: ":").map(String.init)
        let name = "applications/\(appID).desktop"
        if ([data] + system).contains(where: { FileManager.default.fileExists(atPath: "\($0)/\(name)") }) { return false }
        try FileManager.default.createDirectory(atPath: "\(data)/applications", withIntermediateDirectories: true)
        try Data(desktopEntry.utf8).write(to: URL(fileURLWithPath: "\(data)/\(name)"))
        return true
    }

    private var connection: DBusConnection?
    private var session: String?
    /// The shortcuts that are bound, with their keys as the desktop writes them.
    private var triggers: [LinuxShortcut: String] = [:]
    private var held = HeldShortcuts()
    private var onPress: (@Sendable (LinuxShortcut, LinuxShortcut.Press) -> Void)?
    private var listening = false
    /// The change that is under way, which the next one waits for.
    private var changing: Task<Void, Never>?

    /// Whether the desktop offers the portal.
    static func available(on connection: DBusConnection) async -> Bool {
        (try? await connection.property(Portal.destination, Portal.path, interface, "version")) != nil
    }

    /// The connection the shortcut is bound on, registered under the harness's app ID.
    private func registeredConnection() async throws -> DBusConnection {
        if let connection, !connection.isClosed { return connection }
        let made = try await DBusConnection.session()
        do {
            _ = try await made.call(
                Portal.destination, Portal.path, "org.freedesktop.host.portal.Registry", "Register", [.string(appID), .properties([:])]
            )
        } catch {
            made.close()
            throw error
        }
        connection = made
        session = nil
        listening = false
        return made
    }

    /// Starts listening for the shortcuts: binds again those the user allowed before, which the desktop
    /// remembers, so it doesn't ask; with none it only looks, asking nothing. With `asks` off the one for
    /// the talk bar is left out.
    public func start(asks: Bool, onPress: @escaping @Sendable (LinuxShortcut, LinuxShortcut.Press) -> Void) async {
        self.onPress = onPress
        if !asks { unmark(.ask) }
        await look()
    }

    private func look() async {
        guard let shared = try? await SessionBus.shared.connection(), await Self.available(on: shared), let connection = try? await registeredConnection() else { return }
        let allowed = LinuxShortcut.allCases.filter(isMarked)
        for shortcuts in [allowed, allowed.filter { $0 == .stop }] where !shortcuts.isEmpty {
            if (try? await settle(on: shortcuts, connection: connection)) != nil { return }
        }
        guard let session = try? await makeSession(on: connection) else { return }
        self.session = session
        let listed = try? await Portal.request(Self.interface, "ListShortcuts", [.objectPath(session)], options: [:], on: connection)
        triggers = Self.triggers(in: listed?["shortcuts"])
    }

    /// Marks that the user allowed the stop shortcut, so later starts bind it again; the portal keeps a
    /// binding only for the session that made it.
    var markerPath: String { markerPath(.stop) }

    private func markerPath(_ shortcut: LinuxShortcut) -> String {
        let state = ProcessInfo.processInfo.environment["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? "\(HarnessPaths.homeDirectory)/.local/state"
        return "\(state)/\(HarnessProduct.folderName)/\(appID)-\(shortcut == .stop ? "stop" : "ask")-shortcut"
    }

    private func isMarked(_ shortcut: LinuxShortcut) -> Bool { FileManager.default.fileExists(atPath: markerPath(shortcut)) }

    private func mark(_ shortcut: LinuxShortcut) {
        let path = markerPath(shortcut)
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: path, contents: Data())
    }

    private func unmark(_ shortcut: LinuxShortcut) { try? FileManager.default.removeItem(atPath: markerPath(shortcut)) }

    /// Forgets that the user allowed the stop shortcut.
    func forget() {
        unmark(.stop)
        triggers[.stop] = nil
    }

    private func request(
        binding shortcuts: [LinuxShortcut], in session: String, on connection: DBusConnection, timeout: Duration
    ) async throws -> [LinuxShortcut: String] {
        let wanted = shortcuts.map { shortcut in
            DBusValue.structure([
                .string(shortcut.rawValue),
                .properties(["description": .string(shortcut.description), "preferred_trigger": .string(shortcut.preferredTrigger)]),
            ])
        }
        let results = try await Portal.request(
            Self.interface, "BindShortcuts", [.objectPath(session), .array(element: "(sa{sv})", wanted), .string("")], options: [:],
            on: connection, timeout: timeout
        )
        return Self.triggers(in: results["shortcuts"])
    }

    /// The keys a shortcut is bound to as last seen, without asking the portal.
    public func currentTrigger(_ shortcut: LinuxShortcut = .stop) -> String? { triggers[shortcut] }

    /// What the stop shortcut is bound to, as the desktop describes it, or nil when it isn't bound.
    func bound() async -> String? {
        if session == nil, onPress != nil { await inTurn { await $0.look() } }
        return triggers[.stop]
    }

    /// Whether this desktop can bind shortcuts for Otto at all.
    public static func canBind() async -> Bool {
        guard let connection = try? await SessionBus.shared.connection() else { return false }
        return await available(on: connection)
    }

    /// Binds a shortcut beside those that are bound, which the desktop asks the user about; says too
    /// whether it wrote the desktop entry first. When the user refuses, the others stay as they were.
    @discardableResult
    public func bind(_ shortcut: LinuxShortcut = .stop) async throws -> (trigger: String, installedEntry: Bool) {
        try await inTurn { try await $0.ask(for: shortcut) }
    }

    /// Lets go of a shortcut and keeps the others.
    public func drop(_ shortcut: LinuxShortcut) async {
        await inTurn { this in
            this.unmark(shortcut)
            guard this.triggers[shortcut] != nil, let connection = try? await this.registeredConnection() else { return }
            let bound = this.triggers
            _ = try? await this.settle(on: LinuxShortcut.allCases.filter { $0 != shortcut && bound[$0] != nil }, connection: connection)
        }
    }

    /// Runs one change after another, since each waits for the desktop or the user.
    private func inTurn<Value: Sendable>(_ change: (isolated LinuxShortcuts) async throws -> Value) async rethrows -> Value {
        let before = changing
        let (turn, done) = AsyncStream.makeStream(of: Void.self)
        changing = Task { for await _ in turn {} }
        defer { done.finish() }
        await before?.value
        return try await change(self)
    }

    private func ask(for shortcut: LinuxShortcut) async throws -> (trigger: String, installedEntry: Bool) {
        let installed = try installDesktopEntry()
        var attempts = installed ? 15 : 1
        var registered: DBusConnection?
        while registered == nil {
            if installed { connection?.close() }
            do {
                registered = try await registeredConnection()
            } catch {
                attempts -= 1
                guard attempts > 0 else { throw error }
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        let connection = registered!
        let others = LinuxShortcut.allCases.filter { $0 != shortcut && triggers[$0] != nil }
        let asking = try await makeSession(on: connection)
        let answer = await Result { try await request(binding: others + [shortcut], in: asking, on: connection, timeout: .seconds(300)) }
        await end(asking, on: connection)
        guard case .success(let given) = answer, given[shortcut] != nil else {
            if !others.isEmpty { _ = try? await settle(on: others, connection: connection) }
            _ = try answer.get()
            throw RPCError(code: RPCErrorCode.permissionMissing, message: "The desktop didn't bind the shortcut to \(shortcut == .stop ? "stop agents" : "ask \(HarnessProduct.displayName)").")
        }
        let bound = try await settle(on: others + [shortcut], connection: connection)
        guard let described = bound[shortcut] else {
            throw RPCError(code: RPCErrorCode.permissionMissing, message: "The desktop didn't keep the shortcut.")
        }
        mark(shortcut)
        return (described, installed)
    }

    /// Has one new session bind `shortcuts`, all of which the desktop knows, in place of the one there
    /// was, whose end would take its keys from the new one.
    @discardableResult
    private func settle(on shortcuts: [LinuxShortcut], connection: DBusConnection) async throws -> [LinuxShortcut: String] {
        if let session { await end(session, on: connection) }
        (session, triggers, held) = (nil, [:], HeldShortcuts())
        let made = try await makeSession(on: connection)
        guard !shortcuts.isEmpty else {
            session = made
            return [:]
        }
        do {
            let bound = try await request(binding: shortcuts, in: made, on: connection, timeout: .seconds(10))
            (session, triggers) = (made, bound)
            return bound
        } catch {
            await end(made, on: connection)
            throw error
        }
    }

    private func end(_ session: String, on connection: DBusConnection) async {
        _ = try? await connection.call(Portal.destination, session, "org.freedesktop.portal.Session", "Close")
    }

    private func makeSession(on connection: DBusConnection) async throws -> String {
        let created = try await Portal.request(
            Self.interface, "CreateSession", [], options: ["session_handle_token": .string("harness\(UInt32.random(in: 0...UInt32.max))")],
            on: connection
        )
        guard let handle = created["session_handle"]?.string else {
            throw RPCError(code: RPCErrorCode.failed, message: "The GlobalShortcuts portal made no session.")
        }
        if !listening {
            listening = true
            try await connection.addMatch("type='signal',interface='\(Self.interface)'")
            let (signals, sink) = AsyncStream.makeStream(of: Signal.self)
            connection.onSignal { message in
                guard message.interface == Self.interface, let isDown = ["Activated": true, "Deactivated": false][message.member ?? ""],
                      message.body.count >= 2, let shortcut = message.body[1].string.flatMap(LinuxShortcut.init) else { return }
                sink.yield(Signal(shortcut: shortcut, isDown: isDown, session: message.body[0].string))
            }
            Task { [weak self] in
                for await signal in signals { await self?.take(signal) }
            }
        }
        return handle
    }

    /// What the portal says of a shortcut's keys.
    private struct Signal: Sendable {
        var shortcut: LinuxShortcut
        var isDown: Bool
        var session: String?
    }

    private func take(_ signal: Signal) {
        guard signal.session == session else { return }
        let presses = signal.isDown ? held.activated(signal.shortcut) : held.deactivated(signal.shortcut)
        for press in presses { onPress?(signal.shortcut, press) }
    }

    /// The shortcuts in a portal's list, with their keys.
    static func triggers(in shortcuts: DBusValue?) -> [LinuxShortcut: String] {
        var found: [LinuxShortcut: String] = [:]
        for entry in shortcuts?.elements ?? [] {
            guard let fields = entry.fields, fields.count == 2, let shortcut = fields[0].string.flatMap(LinuxShortcut.init) else { continue }
            let described = fields[1].dictionary?["trigger_description"]?.string
            found[shortcut] = readable(described?.isEmpty == false ? described! : shortcut.preferredTrigger)
        }
        return found
    }

    /// A shortcut as people write it: GNOME's "Press <Control><Alt><Super>period" and the
    /// portal's "CTRL+ALT+LOGO+period" both become "Ctrl+Alt+Super+.".
    static func readable(_ trigger: String) -> String {
        var text = trigger.hasPrefix("Press ") ? String(trigger.dropFirst(6)) : trigger
        for (from, to) in [
            ("<Control>", "Ctrl+"), ("<Primary>", "Ctrl+"), ("<Alt>", "Alt+"), ("<Super>", "Super+"), ("<Shift>", "Shift+"),
            ("CTRL+", "Ctrl+"), ("ALT+", "Alt+"), ("LOGO+", "Super+"), ("SHIFT+", "Shift+"), ("Meta+", "Super+"),
        ] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        for (from, to) in [("period", "."), ("comma", ","), ("slash", "/"), ("Escape", "Esc"), ("space", "Space")] where text.hasSuffix(from) {
            text = String(text.dropLast(from.count)) + to
        }
        return text
    }
}
