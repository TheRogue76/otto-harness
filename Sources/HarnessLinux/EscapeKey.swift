import Foundation
import HarnessDBus
import HarnessProtocol
import HarnessWayland
import Synchronization
#if canImport(Glibc)
import Glibc
#endif

/// Escape as long as a compositor hands it to Otto and to no app.
protocol EscapeHold: Sendable {
    /// Gives it back to the apps.
    func release() async
}

/// The Escape key while the talk bar listens all the time and hasn't the keyboard, since the user works in
/// another app: the compositor tells Otto when it is pressed. No other key is taken, and nothing is while the
/// bar doesn't listen.
public actor EscapeKey {
    public static let shared = EscapeKey()

    private let compositor: @Sendable () async -> (any Compositor)?
    private var hold: (any EscapeHold)?
    /// What to do when it is pressed, while it is wanted.
    private var pressed: (@Sendable () -> Void)?
    /// The change of the hold that is under way.
    private var turn: Task<Void, Never>?

    init(compositor: @escaping @Sendable () async -> (any Compositor)? = { await Compositors.current() }) { self.compositor = compositor }

    /// Whether the key can only be taken once the user has logged out and in, since GNOME still runs an extension that
    /// can't hand it out.
    public static func waitsForLogin() async -> Bool {
        await GnomeCompositor.runningVersion().map { $0 < GnomeCompositor.escapeVersion } ?? false
    }

    /// Has Escape call `pressed` until `release`; false where the desktop can't do that.
    public func take(_ pressed: @escaping @Sendable () -> Void) async -> Bool {
        self.pressed = pressed
        await inTurn { await self.settle() }
        return hold != nil
    }

    /// Gives Escape back to the apps.
    public func release() async {
        pressed = nil
        await inTurn { await self.settle() }
    }

    /// Gives Escape back while `body` presses it itself for an app.
    func lettingThrough(_ body: @escaping @Sendable () async throws -> Void) async throws {
        guard pressed != nil else { return try await body() }
        try await inTurn {
            await self.letGo()
            let result: Result<Void, any Error>
            do { result = .success(try await body()) } catch { result = .failure(error) }
            await self.settle()
            try result.get()
        }
    }

    /// Takes Escape or lets go of it, as is wanted now.
    private func settle() async {
        guard let pressed else { return await letGo() }
        if hold == nil { hold = try? await compositor()?.catchEscape(pressed) }
    }

    private func letGo() async {
        await hold?.release()
        hold = nil
    }

    private func inTurn<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) async rethrows -> Value {
        let before = turn
        let (stream, done) = AsyncStream.makeStream(of: Void.self)
        turn = Task { for await _ in stream {} }
        defer { done.finish() }
        await before?.value
        return try await work()
    }
}

extension KWinCompositor {
    /// Through a script that stays in KWin, which gives the key back by itself once the helper is gone. The script
    /// also keeps the focus with the user's windows when the bar would get it on appearing or as one of them goes.
    func catchEscape(_ pressed: @escaping @Sendable () -> Void) async throws -> (any EscapeHold)? {
        let connection = try await SessionBus.shared.connection()
        guard let helper = connection.uniqueName else { return nil }
        connection.export(KWinEscape.path) { message in
            guard message.member == "Pressed" else { return nil }
            pressed()
            return []
        }
        try await KWinScripts.shared.replace(KWinEscape.script(helper: helper), name: KWinEscape.name)
        return KWinEscape()
    }
}

/// Escape as KWin hands it out.
struct KWinEscape: EscapeHold {
    static let path = "\(HarnessProduct.linuxObjectPath)/Escape"
    static let name = "\(HarnessProduct.linuxNameStem)-escape"
    private static let action = "\(HarnessProduct.linuxNameStem)-stop-listening"

    static func script(helper: String) -> String {
        """
        registerShortcut("\(action)", "\(HarnessProduct.displayName): stop listening", "Escape", () => {
            callDBus("\(helper)", "\(path)", "\(HarnessProduct.linuxAppID).Escape", "Pressed");
        });
        const bar = "\(OwnUI.barAppID)";
        const isBar = window => window.resourceClass === bar || window.desktopFileName === bar;
        let known = workspace.windowList().find(isBar) || null;
        let before = workspace.activeWindow;
        const isHere = window => window.onAllDesktops || window.desktops.includes(workspace.currentDesktop);
        const settled = new QTimer();
        settled.singleShot = true;
        settled.interval = 500;
        let added = null;
        settled.timeout.connect(() => { known = added; });
        workspace.windowActivated.connect(window => {
            if (!window) { return; }
            if (!isBar(window)) { before = window; return; }
            const isThere = before && !before.deleted && !before.minimized;
            if (isThere && window === known) { return; }
            if (added !== window) { added = window; settled.start(); }
            const next = isThere ? before : workspace.stackingOrder.filter(other => other !== before && other.normalWindow
                && !other.minimized && !other.deleted && !isBar(other) && isHere(other)).pop();
            if (next) { workspace.activeWindow = next; }
        });
        workspace.windowRemoved.connect(window => { if (window === before) { before = null; } });
        const watch = new QTimer();
        watch.interval = 2000;
        watch.timeout.connect(() => {
            callDBus("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", "\(helper)", isThere => {
                if (isThere) { return; }
                watch.stop();
                callDBus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "\(name)");
            });
        });
        watch.start();
        """
    }

    /// Takes the script out of KWin, and the shortcut out of the list in KDE's settings.
    func release() async {
        await KWinScripts.shared.unload(Self.name)
        guard let connection = try? await SessionBus.shared.connection() else { return }
        _ = try? await connection.call("org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel", "unregister", [.string("kwin"), .string(Self.action)])
    }
}

extension GnomeCompositor {
    /// The first version of the Shell extension that hands out Escape.
    static let escapeVersion = 9

    /// Through the Shell extension's `CatchEscape`.
    func catchEscape(_ pressed: @escaping @Sendable () -> Void) async throws -> (any EscapeHold)? {
        let connection = try await SessionBus.shared.connection()
        let version = try await connection.property(Self.busName, Self.objectPath, Self.interface, "Version").int
        guard (version ?? 0) >= Self.escapeVersion else { return nil }
        let rule = "type='signal',interface='\(Self.interface)',member='EscapePressed'"
        try await connection.addMatch(rule)
        let handler = connection.onSignal { if $0.interface == Self.interface, $0.member == "EscapePressed" { pressed() } }
        let hold = GnomeEscape(compositor: self, connection: connection, handler: handler, rule: rule)
        guard try await call("CatchEscape", [.boolean(true)]).first?.bool == true else {
            await hold.release()
            return nil
        }
        return hold
    }
}

/// Escape as the Shell extension hands it out.
private struct GnomeEscape: EscapeHold {
    let compositor: GnomeCompositor
    let connection: DBusConnection
    let handler: UUID
    let rule: String

    func release() async {
        _ = try? await compositor.call("CatchEscape", [.boolean(false)])
        connection.removeSignalHandler(handler)
        try? await connection.removeMatch(rule)
    }
}

extension SwayCompositor {
    /// Through a key binding that Sway has as long as it isn't in one of the user's own binding modes, whose
    /// Escape is theirs.
    func catchEscape(_ pressed: @escaping @Sendable () -> Void) async throws -> (any EscapeHold)? {
        try SwayEscape(socket: socket, pressed: pressed)
    }
}

/// Escape as Sway hands it out.
final class SwayEscape: EscapeHold {
    /// What of Sway's is known, and what is wanted of it.
    struct State: Equatable {
        var isWanted = true
        var isBound = false
        var mode = "default"

        /// What to have Sway do now; nil for nothing.
        mutating func next() -> String? {
            guard mode == "default", isWanted != isBound else { return nil }
            isBound = isWanted
            return isWanted ? "bindsym Escape \(SwayEscape.command)" : "unbindsym Escape"
        }

        /// Takes in an event; true when it was Escape.
        mutating func take(_ kind: String, change: String?, command: String?) -> Bool {
            switch kind {
            case "mode": mode = change ?? "default"
            case "workspace" where change == "reload": (isBound, mode) = (false, "default")
            case "binding": return isWanted && command == SwayEscape.command
            default: break
            }
            return false
        }
    }

    static let command = "nop \(HarnessProduct.linuxNameStem) stops listening"

    private let socket: String
    private let events: SwayEvents
    private let state = Mutex(State())
    private let guardian: (process: SpawnedProcess, input: Int32)

    init(socket: String, pressed: @escaping @Sendable () -> Void) throws {
        self.socket = socket
        events = try SwayEvents(["binding", "mode", "workspace"], socket: socket)
        let mode = (try SwayIPC.request(SwayIPC.getBindingState, socket: socket) as? [String: Any])?["name"] as? String
        guardian = try Self.guardian(socket: socket)
        state.withLock { $0.mode = mode ?? "default" }
        settle()
        Thread.detachNewThread { [self] in
            while let event = try? events.next() {
                let command = (event.body["binding"] as? [String: Any])?["command"] as? String
                if state.withLock({ $0.take(event.kind, change: event.body["change"] as? String, command: command) }) { pressed() }
                settle()
                if state.withLock({ !$0.isWanted && !$0.isBound }) { break }
            }
        }
    }

    /// Starts what gives the key back should the helper be killed: it waits for the end of its input.
    private static func guardian(socket: String) throws -> (process: SpawnedProcess, input: Int32) {
        let (read, write) = try UnixPipe.make()
        defer { UnixPipe.close(read) }
        var environment = ProcessInfo.processInfo.environment
        environment["SWAYSOCK"] = socket
        do {
            return (try Spawn.process("/bin/sh", arguments: ["-c", "read -r done || exec swaymsg -q unbindsym Escape"], environment: environment, stdin: read), write)
        } catch {
            UnixPipe.close(write)
            throw error
        }
    }

    private func settle() {
        guard let next = state.withLock({ $0.next() }) else { return }
        _ = try? SwayIPC.request(SwayIPC.command, next, socket: socket)
    }

    /// While the user is in a binding mode of their own, the key is given back once they leave it.
    func release() async {
        state.withLock { $0.isWanted = false }
        settle()
        UnixPipe.writeAll(Data("done\n".utf8), to: guardian.input)
        if state.withLock({ !$0.isBound }) { events.close() }
    }
}
