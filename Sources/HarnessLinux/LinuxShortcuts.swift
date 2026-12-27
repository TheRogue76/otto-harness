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
    public var suggestedKeys: String { ShortcutKeys(preferredTrigger).text }

    /// What a shortcut does: its keys go down, or come up again.
    public enum Press: Sendable { case pressed, released }
}

/// What keeps a shortcut from working, or may.
public enum ShortcutTrouble: Equatable, Sendable {
    /// The desktop hands out no shortcuts.
    case unavailable
    /// The desktop didn't bind it, or wasn't asked to.
    case unbound
    /// It is bound and has no keys.
    case keyless
    /// The app of that name has its keys too, which GNOME gives to the one that runs and asked first.
    case shared(String)

    /// Says so, and what the user can do. GNOME's Settings leave out apps that menus hide, as they do
    /// Otto, so its keys are picked in the dialog GNOME asks with.
    func text(for shortcut: LinuxShortcut, keys: String?, on desktop: LinuxPermissions.Desktop, command: String) -> String {
        let isStop = shortcut == .stop
        let again = isStop ? "Add it again" : "Turn this off and on"
        return switch self {
        case .unavailable: "This desktop hands out no shortcuts; bind a key to \(command) \(isStop ? "stop" : "ask") in its settings."
        case .unbound: isStop ? "No shortcut stops agents yet." : "The desktop didn't give it a shortcut. \(again) to be asked again."
        case .keyless where desktop == .gnome: "GNOME has no keys for it. \(again), then pick some in GNOME's dialog."
        case .keyless where desktop == .kde:
            "KDE has no keys for it, maybe since another app has \(shortcut.suggestedKeys) already. Pick some in System Settings, under Shortcuts."
        case .keyless: "The desktop names no keys for it; its own settings have them."
        case .shared(let app):
            "\(app) has \(keys ?? "its keys") too, so \(isStop ? "they may not stop agents" : "the bar may not open"). \(again), then pick other keys in GNOME's dialog."
        }
    }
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
    /// The shortcuts that are bound, with their keys, of which there may be none.
    private var bound: [LinuxShortcut: Set<ShortcutKeys>] = [:]
    /// Whether the desktop hands out shortcuts, once that is known.
    private var isOffered: Bool?
    /// The other apps' shortcuts, as last read.
    private var owners: (list: [GnomeShortcuts.Owner], read: ContinuousClock.Instant)?
    private var held = HeldShortcuts()
    private var onPress: (@Sendable (LinuxShortcut, LinuxShortcut.Press) -> Void)?
    private var onChange: (@Sendable () -> Void)?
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
    /// remembers, so it doesn't ask; with none it only looks, asking nothing. The stop shortcut is bound
    /// alone only when both fail twice, since the desktop then forgets the other's keys. With `asks` off the one for
    /// the talk bar is left out. `onChange` is told when the user gives one other keys.
    public func start(
        asks: Bool, onPress: @escaping @Sendable (LinuxShortcut, LinuxShortcut.Press) -> Void, onChange: @escaping @Sendable () -> Void
    ) async {
        self.onPress = onPress
        self.onChange = onChange
        if !asks { unmark(.ask) }
        await look()
    }

    private func look() async {
        let offered = await Self.canBind()
        defer { isOffered = offered }
        guard offered, let connection = try? await registeredConnection() else { return }
        let allowed = LinuxShortcut.allCases.filter(isMarked)
        for shortcuts in [allowed, allowed, allowed.filter { $0 == .stop }] where !shortcuts.isEmpty {
            if (try? await settle(on: shortcuts, connection: connection)) != nil { return }
            try? await Task.sleep(for: .seconds(1))
        }
        guard let session = try? await makeSession(on: connection) else { return }
        self.session = session
        let listed = try? await Portal.request(Self.interface, "ListShortcuts", [.objectPath(session)], options: [:], on: connection)
        bound = Self.keys(in: listed?["shortcuts"])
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
        bound[.stop] = nil
    }

    private func request(
        binding shortcuts: [LinuxShortcut], in session: String, on connection: DBusConnection, timeout: Duration
    ) async throws -> [LinuxShortcut: Set<ShortcutKeys>] {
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
        return Self.keys(in: results["shortcuts"], of: shortcuts)
    }

    /// The keys of a shortcut as last seen, without asking the desktop: nil when it isn't bound or has none.
    public func keys(of shortcut: LinuxShortcut) -> String? { Self.text(of: bound[shortcut] ?? []) }

    /// Whether the desktop has bound a shortcut, with keys or without.
    public func isBound(_ shortcut: LinuxShortcut) -> Bool { bound[shortcut] != nil }

    /// The keys that are sure to stop every agent, as last seen: nil when there are none or another app
    /// has them too.
    public var stopKeys: String? { Self.trouble(with: bound[.stop], among: owners?.list ?? []) == nil ? keys(of: .stop) : nil }

    /// What is wrong with a shortcut, from what was last seen, without asking the desktop; nil too while
    /// that isn't known or the user is being asked.
    public func trouble(with shortcut: LinuxShortcut) -> ShortcutTrouble? {
        guard let isOffered, changing == nil else { return nil }
        return isOffered ? Self.trouble(with: bound[shortcut], among: owners?.list ?? []) : .unavailable
    }

    /// What is wrong with a shortcut that has `keys`, or isn't bound when that is nil, beside what other
    /// apps have.
    static func trouble(with keys: Set<ShortcutKeys>?, among owners: [GnomeShortcuts.Owner]) -> ShortcutTrouble? {
        guard let keys else { return .unbound }
        if keys.isEmpty { return .keyless }
        return owners.first { !$0.keys.isDisjoint(with: keys) }.map { .shared($0.name) }
    }

    /// What to tell the user about the talk bar's shortcut when something is wrong with it, as last seen.
    public func askProblem(command: String) -> String? {
        trouble(with: .ask)?.text(for: .ask, keys: keys(of: .ask), on: .current(), command: command)
    }

    /// Reads on GNOME which keys other apps have, unless that was done less than `trusted` ago.
    public func readOwners(trusted: Duration = .seconds(10)) async {
        guard LinuxPermissions.Desktop.current() == .gnome, bound.values.contains(where: { !$0.isEmpty }) else { return }
        if let owners, .now - owners.read < trusted { return }
        owners = (owners?.list ?? [], .now)
        owners = (await GnomeShortcuts.owners(except: appID), .now)
    }

    /// How the stop shortcut stands: its keys, and what is wrong with it.
    func stopState() async -> (keys: String?, trouble: ShortcutTrouble?) {
        if session == nil, onPress != nil { await inTurn { await $0.look() } }
        await readOwners(trusted: .zero)
        return (keys(of: .stop), Self.trouble(with: bound[.stop], among: owners?.list ?? []))
    }

    /// Whether this desktop can bind shortcuts for Otto at all. Sway can't, even where the portal of another
    /// desktop runs beside it.
    public static func canBind() async -> Bool {
        guard LinuxPermissions.Desktop.current() != .sway, let connection = try? await SessionBus.shared.connection() else { return false }
        return await available(on: connection)
    }

    /// Binds a shortcut beside those that are bound, which the desktop asks the user about; says
    /// whether it wrote the desktop entry first. One that is bound already is let go of before, so that
    /// the desktop asks again. When the user refuses, the others stay as they were.
    @discardableResult
    public func bind(_ shortcut: LinuxShortcut = .stop) async throws -> Bool {
        let installed = try await inTurn { this in
            if this.bound[shortcut] != nil { await this.letGo(of: shortcut) }
            return try await this.ask(for: shortcut)
        }
        await readOwners(trusted: .zero)
        return installed
    }

    /// Lets go of a shortcut and keeps the others.
    public func drop(_ shortcut: LinuxShortcut) async {
        await inTurn { await $0.letGo(of: shortcut) }
    }

    private func letGo(of shortcut: LinuxShortcut) async {
        unmark(shortcut)
        guard bound[shortcut] != nil, let connection = try? await registeredConnection() else { return }
        let others = LinuxShortcut.allCases.filter { $0 != shortcut && bound[$0] != nil }
        _ = try? await settle(on: others, connection: connection)
    }

    /// Runs one change after another, since each waits for the desktop or the user.
    private func inTurn<Value: Sendable>(_ change: (isolated LinuxShortcuts) async throws -> Value) async rethrows -> Value {
        let before = changing
        let (turn, done) = AsyncStream.makeStream(of: Void.self)
        let mine = Task<Void, Never> { for await _ in turn {} }
        changing = mine
        defer {
            done.finish()
            if changing == mine { changing = nil }
        }
        await before?.value
        return try await change(self)
    }

    private func ask(for shortcut: LinuxShortcut) async throws -> Bool {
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
        let others = LinuxShortcut.allCases.filter { $0 != shortcut && bound[$0] != nil }
        let asking = try await makeSession(on: connection)
        let answer = await Result { try await request(binding: others + [shortcut], in: asking, on: connection, timeout: .seconds(300)) }
        await end(asking, on: connection)
        do {
            _ = try answer.get()
        } catch {
            if !others.isEmpty { try? await settle(on: others, connection: connection) }
            throw error
        }
        try await settle(on: others + [shortcut], connection: connection)
        mark(shortcut)
        return installed
    }

    /// Has one new session bind `shortcuts`, all of which the desktop knows, in place of the one there
    /// was, whose end would take its keys from the new one. The desktop forgets those
    /// it leaves out.
    private func settle(on shortcuts: [LinuxShortcut], connection: DBusConnection) async throws {
        if let session { await end(session, on: connection) }
        (session, bound, held) = (nil, [:], HeldShortcuts())
        let made = try await makeSession(on: connection)
        do {
            let given = try await request(binding: shortcuts, in: made, on: connection, timeout: .seconds(10))
            (session, bound) = (made, given)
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
                guard message.interface == Self.interface, message.body.count >= 2, let news = Self.news(message.member ?? "", message.body[1]) else { return }
                sink.yield(Signal(session: message.body[0].string, news: news))
            }
            Task { [weak self] in
                for await signal in signals { await self?.take(signal) }
            }
        }
        return handle
    }

    /// What the portal tells one of its sessions.
    private struct Signal: Sendable {
        var session: String?
        var news: News
    }

    private enum News: Sendable {
        case pressed(LinuxShortcut), released(LinuxShortcut)
        case changed(DBusValue)
    }

    private static func news(_ member: String, _ about: DBusValue) -> News? {
        switch member {
        case "Activated": about.string.flatMap(LinuxShortcut.init).map(News.pressed)
        case "Deactivated": about.string.flatMap(LinuxShortcut.init).map(News.released)
        case "ShortcutsChanged": .changed(about)
        default: nil
        }
    }

    private func take(_ signal: Signal) {
        guard signal.session == session else { return }
        switch signal.news {
        case .pressed(let shortcut): for press in held.activated(shortcut) { onPress?(shortcut, press) }
        case .released(let shortcut): for press in held.deactivated(shortcut) { onPress?(shortcut, press) }
        case .changed(let list):
            let now = Self.keys(in: list, of: Array(bound.keys))
            guard now != bound else { return }
            bound = now
            onChange?()
        }
    }

    /// The keys of the shortcuts in a portal's list, and none for those of `asked` that it leaves out or
    /// describes with nothing: GNOME does the first with a shortcut that has no keys and KDE the second.
    static func keys(in list: DBusValue?, of asked: [LinuxShortcut] = []) -> [LinuxShortcut: Set<ShortcutKeys>] {
        var found = Dictionary(uniqueKeysWithValues: asked.map { ($0, Set<ShortcutKeys>()) })
        for entry in list?.elements ?? [] {
            guard let fields = entry.fields, fields.count == 2, let shortcut = fields[0].string.flatMap(LinuxShortcut.init) else { continue }
            found[shortcut] = keys(described: fields[1].dictionary?["trigger_description"]?.string ?? "")
        }
        return found
    }

    /// The keys in a portal's description, which on GNOME is a phrase in the user's language around them,
    /// such as "Press <Control><Alt>space or <Super>o".
    static func keys(described: String) -> Set<ShortcutKeys> {
        let marked = described.matches(of: /(?:<\w+>)+\w+/).map { ShortcutKeys(String($0.output)) }
        return marked.isEmpty ? described.isEmpty ? [] : [ShortcutKeys(described)] : Set(marked)
    }

    /// Several keys as people write them.
    static func text(of keys: Set<ShortcutKeys>) -> String? { keys.isEmpty ? nil : keys.map(\.text).sorted().joined(separator: " or ") }
}
