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

    /// What a shortcut does: its keys go down, or come up again, or the desktop lets go of it while they are
    /// down, so that nobody will say when they come up.
    public enum Press: Sendable { case pressed, released, lost }
}

/// What keeps a shortcut from working, or may.
public enum ShortcutTrouble: Equatable, Sendable {
    /// The desktop hands out no shortcuts.
    case unavailable
    /// The desktop didn't bind it, or wasn't asked to.
    case unbound
    /// The desktop has let go of it, and it is being bound again.
    case gone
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
        case .gone:
            "\(desktop.label) has let go of \(HarnessProduct.displayName)'s shortcuts, so \(isStop ? "no keys stop agents" : "the bar's keys do nothing") just now. \(HarnessProduct.displayName) is adding them again\(isStop ? "; the button in its panel works all the while" : "")."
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

    /// The shortcuts whose keys were down when the desktop let go of them all.
    mutating func lost() -> [LinuxShortcut] {
        defer { held = [:] }
        return LinuxShortcut.allCases.filter { held[$0] != nil }
    }
}

/// Otto's shortcuts on GNOME and KDE, through the GlobalShortcuts portal: each bound once with the
/// user's approval, then listened for whenever the helper runs. The desktop keeps only the shortcuts
/// of the last session that bound any, so one session binds all of them, and a new one takes over when
/// they change, or when the portal or the desktop has started again.
public actor LinuxShortcuts {
    public static let shared = LinuxShortcuts()

    init() {}
    static let interface = "org.freedesktop.portal.GlobalShortcuts"
    private static let sessionInterface = "org.freedesktop.portal.Session"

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
    /// The connection whose signals are listened to.
    private var heard: DBusConnection?
    /// Whether the desktop holds what was bound.
    private var standing = ShortcutStanding()
    private var watch: BusNameWatch?
    private var isRestoring = false
    /// Otto's sessions that broke off, which may still hold keys.
    private var leftovers: [String] = []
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
            throw Self.unready(error)
        }
        connection = made
        leaveSession()
        return made
    }

    /// Starts listening for the shortcuts: binds again those the user allowed before, which the desktop
    /// remembers, so it doesn't ask; with none it only looks, asking nothing. It goes on doing so whenever the
    /// desktop lets go of them. With `asks` off the one for the talk bar is left out. `onChange` is told when
    /// the user gives one other keys, and when they go and come back.
    public func start(
        asks: Bool, onPress: @escaping @Sendable (LinuxShortcut, LinuxShortcut.Press) -> Void, onChange: @escaping @Sendable () -> Void
    ) async {
        self.onPress = onPress
        self.onChange = onChange
        if !asks { unmark(.ask) }
        await watchDesktop()
        restoreSoon()
        await firstLook()
    }

    /// Follows the parts of the desktop that hand out shortcuts, unless that is being done.
    private func watchDesktop() async {
        if let watch, !watch.hasEnded { return }
        guard let watch = try? await BusNameWatch.start([Portal.destination] + Self.keepers.map(\.name)) else { return }
        self.watch = watch
        Task { [weak self] in
            for await news in watch.news { await self?.take(news) }
        }
    }

    /// What each desktop needs besides the portal for a shortcut to work: its own part of the portal, and what
    /// holds the keys.
    private static let keepers: [(name: String, desktop: LinuxPermissions.Desktop)] = [
        ("org.freedesktop.impl.portal.desktop.gnome", .gnome), ("org.gnome.Shell", .gnome),
        ("org.freedesktop.impl.portal.desktop.kde", .kde), ("org.kde.kglobalaccel", .kde),
    ]

    private func take(_ news: BusNameWatch.News) {
        let isPortal = news.name == Portal.destination
        guard isPortal || Self.keepers.contains(where: { $0.name == news.name && [$0.desktop, .none].contains(.current()) }) else { return }
        let isPortalAnother = isPortal && (standing.isThere(news.name) || !news.isOwned)
        if standing.heard(news.name, isThere: news.isOwned) { letGo() }
        if isPortalAnother { forgetPortal() }
        restoreSoon()
    }

    /// Drops the connection, which a new portal knows nothing of.
    private func forgetPortal() {
        connection?.close()
        connection = nil
    }

    /// Sets the session aside, to be ended before the next one binds.
    private func leaveSession() {
        if let session { leftovers.append(session) }
        session = nil
    }

    /// Takes in that the desktop has let go of the shortcuts: none works, and a key that was held counts as let
    /// go of.
    private func letGo() {
        leaveSession()
        bound = [:]
        for shortcut in held.lost() { onPress?(shortcut, .lost) }
        onChange?()
    }

    /// Looks after the shortcuts again when the desktop has let go of them and they couldn't be bound.
    public func tend() async {
        guard onPress != nil else { return }
        await watchDesktop()
        if !isRestoring { standing.tryAgain() }
        restoreSoon()
    }

    /// Has the shortcuts bound again, if they need to be, apart from what is being done now.
    private func restoreSoon() {
        guard standing.needsBinding, !isRestoring else { return }
        isRestoring = true
        Task.detached { await self.restore() }
    }

    /// Waits for the first time the shortcuts are bound, but not for as long as the user may take to answer.
    private func firstLook() async {
        let deadline = ContinuousClock.now + .seconds(10)
        while standing.state == .unknown, isOffered != false, isRestoring, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Binds the shortcuts, with a few tries while the desktop isn't ready. The stop shortcut is bound alone
    /// only when all of them failed as Otto started, since the desktop then forgets the other's keys.
    private func restore() async {
        while standing.needsBinding, LinuxPermissions.Desktop.current() != .sway {
            do {
                try await waitForDesktop()
                try await inTurn { try await $0.bindAllowed() }
            } catch {
                if Self.isRefusal(error) {
                    standing.refused()
                } else if let wait = standing.failed() {
                    try? await Task.sleep(for: wait)
                } else {
                    try? await inTurn { try await $0.bindStopAlone() }
                }
            }
        }
        if LinuxPermissions.Desktop.current() == .sway { isOffered = false }
        isRestoring = false
        onChange?()
    }

    /// Gives the portal a moment to come back by itself, and throws when there is no session to bind in. Calling
    /// the portal starts it, which must not happen as the user logs out: it would have the old session's variables.
    private func waitForDesktop() async throws {
        if standing.state == .lost {
            try? await Task.sleep(for: .milliseconds(300))
            for _ in 0..<50 where !standing.isThere(Portal.destination) { try? await Task.sleep(for: .milliseconds(100)) }
        }
        guard LinuxPermissions.Desktop.current() != .none else {
            throw RPCError(code: RPCErrorCode.failed, message: "There's no Wayland session to bind a shortcut in.")
        }
    }

    /// The error of a call that asks the user nothing. One that took too long means the portal isn't ready, not
    /// that the user let a question be.
    static func unready(_ error: any Error) -> any Error {
        guard error as? DBusError == .timedOut else { return error }
        return RPCError(code: RPCErrorCode.failed, message: "The GlobalShortcuts portal didn't answer in time.")
    }

    /// Whether the user was asked to allow the shortcuts and said no, or let the question be; asking again would
    /// only be a nuisance.
    static func isRefusal(_ error: any Error) -> Bool {
        error as? DBusError == .timedOut || (error as? RPCError)?.code == RPCErrorCode.permissionMissing
    }

    /// Binds what the user allowed, unless that has been done meanwhile; with nothing allowed it only makes a
    /// session. The desktop doesn't ask about what it remembers, and gets time if it does.
    private func bindAllowed() async throws {
        guard standing.needsBinding else { return }
        let offered = await Self.canBind()
        isOffered = offered
        guard offered else { throw RPCError(code: RPCErrorCode.failed, message: "This desktop hands out no shortcuts.") }
        let connection = try await registeredConnection()
        let allowed = LinuxShortcut.allCases.filter(isMarked)
        if !allowed.isEmpty { return try await settle(on: allowed, connection: connection, timeout: .seconds(300)) }
        let made = try await makeSession(on: connection)
        session = made
        let listed = try? await Portal.request(Self.interface, "ListShortcuts", [.objectPath(made)], options: [:], on: connection)
        bound = Self.keys(in: listed?["shortcuts"])
        standing.bound()
    }

    private func bindStopAlone() async throws {
        guard standing.state == .unknown, LinuxPermissions.Desktop.current() != .none, isMarked(.stop), isMarked(.ask) else { return }
        try await settle(on: [.stop], connection: registeredConnection())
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

    /// The keys of a shortcut as last seen, without asking the desktop: nil when it isn't bound, or not just
    /// now, or has none.
    public func keys(of shortcut: LinuxShortcut) -> String? { Self.text(of: bound[shortcut] ?? []) }

    /// Whether the desktop has bound a shortcut, with keys or without, or will again.
    public func isBound(_ shortcut: LinuxShortcut) -> Bool { bound[shortcut] != nil || isGone(shortcut) }

    /// Whether the desktop has let go of a shortcut the user allowed.
    private func isGone(_ shortcut: LinuxShortcut) -> Bool { standing.state == .lost && isMarked(shortcut) }

    /// The other shortcuts the user allowed, which a new session has to bind too.
    private func others(than shortcut: LinuxShortcut) -> [LinuxShortcut] { LinuxShortcut.allCases.filter { $0 != shortcut && isBound($0) } }

    /// The keys that are sure to stop every agent, as last seen: nil when there are none or another app
    /// has them too.
    public var stopKeys: String? { Self.trouble(with: bound[.stop], among: owners?.list ?? []) == nil ? keys(of: .stop) : nil }

    /// What is wrong with a shortcut, from what was last seen, without asking the desktop; nil too while
    /// that isn't known or the user is being asked.
    public func trouble(with shortcut: LinuxShortcut) -> ShortcutTrouble? {
        if isGone(shortcut) { return .gone }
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

    /// How the stop shortcut stands: its keys, and what is wrong with it. One that is gone is looked after.
    func stopState() async -> (keys: String?, trouble: ShortcutTrouble?) {
        await tend()
        await firstLook()
        if isGone(.stop) { return (nil, .gone) }
        await readOwners(trusted: .zero)
        if isGone(.stop) { return (nil, .gone) }
        return (keys(of: .stop), Self.trouble(with: bound[.stop], among: owners?.list ?? []))
    }

    /// Whether this desktop can bind shortcuts for Otto at all. Sway can't, even where the portal of another
    /// desktop runs beside it.
    public static func canBind() async -> Bool {
        guard LinuxPermissions.Desktop.current() != .sway, let connection = try? await SessionBus.shared.connection() else { return false }
        return await available(on: connection)
    }

    /// Whether this desktop hands out shortcuts, also while it has let go of those it gave.
    public func canAsk() async -> Bool { standing.state == .lost ? true : await Self.canBind() }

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
        try? await settle(on: others(than: shortcut), connection: connection)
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
        let others = others(than: shortcut)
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
    private func settle(on shortcuts: [LinuxShortcut], connection: DBusConnection, timeout: Duration = .seconds(10)) async throws {
        (bound, held) = ([:], HeldShortcuts())
        if let old = session {
            session = nil
            await end(old, on: connection)
        }
        for old in leftovers { await endLeftover(old, on: connection) }
        leftovers = []
        do {
            let made = try await makeSession(on: connection)
            do {
                let given = try await request(binding: shortcuts, in: made, on: connection, timeout: timeout)
                guard !connection.isClosed else { throw DBusError.closed }
                (session, bound) = (made, given)
                standing.bound()
            } catch {
                leftovers.append(made)
                await end(made, on: connection)
                throw error
            }
        } catch {
            if standing.lost() { restoreSoon() }
            throw error
        }
    }

    private func end(_ session: String, on connection: DBusConnection) async {
        _ = try? await connection.call(Portal.destination, session, Self.sessionInterface, "Close")
    }

    /// Ends a session that broke off. GNOME's part of the portal keeps those of a portal that has gone, with
    /// their keys, so it is told as well.
    private func endLeftover(_ session: String, on connection: DBusConnection) async {
        await end(session, on: connection)
        guard LinuxPermissions.Desktop.current() == .gnome else { return }
        _ = try? await connection.call("org.freedesktop.impl.portal.desktop.gnome", session, "org.freedesktop.impl.portal.Session", "Close")
    }

    private func makeSession(on connection: DBusConnection) async throws -> String {
        let created = await Result {
            try await Portal.request(
                Self.interface, "CreateSession", [], options: ["session_handle_token": .string("harness\(UInt32.random(in: 0...UInt32.max))")],
                on: connection, timeout: .seconds(10)
            )
        }
        if case .failure(let error) = created { throw Self.unready(error) }
        guard let handle = try created.get()["session_handle"]?.string else {
            throw RPCError(code: RPCErrorCode.failed, message: "The GlobalShortcuts portal made no session.")
        }
        if heard !== connection {
            heard = connection
            try await connection.addMatch("type='signal',interface='\(Self.interface)'")
            try await connection.addMatch("type='signal',interface='\(Self.sessionInterface)',member='Closed'")
            let (signals, sink) = AsyncStream.makeStream(of: Signal.self)
            connection.onSignal { message in
                if message.interface == Self.sessionInterface, message.member == "Closed" { sink.yield(Signal(session: message.path, news: .ended)) }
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
        case ended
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
        case .ended:
            guard standing.lost() else { return }
            letGo()
            restoreSoon()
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
