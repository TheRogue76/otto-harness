import Foundation
import Glibc
import HarnessCore
import HarnessDBus
import HarnessProtocol
import HarnessWayland

/// The variables that say where the user's graphical session is. A helper that systemd runs keeps those it
/// was started with, while the user may log out and in to a session with others.
public enum SessionEnvironment {
    /// The variables a session has of its own.
    static let names = [
        "WAYLAND_DISPLAY", "DISPLAY", "XAUTHORITY", "SWAYSOCK", "XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP", "XDG_SESSION_TYPE",
        "DESKTOP_SESSION", "KDE_FULL_SESSION", "KDE_SESSION_VERSION",
    ]

    /// Takes over the variables of the session the user is in now, as systemd's user manager has them, when
    /// the one this process knows has ended; says whether it did. Where systemd names no display that answers
    /// either, the display is looked for.
    @discardableResult
    public static func renew() async -> Bool {
        let current = ProcessInfo.processInfo.environment
        guard hasEnded(current) else { return false }
        let offered = await offered() ?? [:]
        var changes = changes(from: current, to: offered)
        if changes.isEmpty, !hasDisplay(current, answers: answers) {
            let known = current.merging(offered.filter { names.contains($0.key) }) { $1 }
            if let found = await DisplaySearch.look().session(from: known) { changes = self.changes(from: current, to: found) }
        }
        for (name, value) in changes {
            if let value { unsafe setenv(name, value, 1) } else { unsafe unsetenv(name) }
        }
        return !changes.isEmpty
    }

    /// Whether the session that `environment` names isn't there: its display or Sway doesn't answer, or its
    /// key to X apps is gone.
    static func hasEnded(_ environment: [String: String], answers: (String) -> Bool = answers, exists: (String) -> Bool = exists) -> Bool {
        guard hasDisplay(environment, answers: answers) else { return true }
        if let sway = SwayIPC.socketPath(environment: environment), !answers(sway) { return true }
        return environment["XAUTHORITY"].map { !$0.isEmpty && !exists($0) } ?? false
    }

    /// What has to change in `current` for the session `offered` names: a new value, or nil for a variable
    /// that has to go; nothing when that session isn't there either.
    static func changes(
        from current: [String: String], to offered: [String: String], answers: (String) -> Bool = answers
    ) -> [String: String?] {
        guard hasDisplay(offered.merging(runtime(of: current)) { $1 }, answers: answers) else { return [:] }
        var changes: [String: String?] = [:]
        for name in names {
            let wanted = name == "SWAYSOCK" ? offered[name].flatMap { answers($0) ? $0 : nil } : offered[name]
            if wanted != current[name] { changes.updateValue(wanted, forKey: name) }
        }
        return changes
    }

    private static func runtime(of environment: [String: String]) -> [String: String] { environment.filter { $0.key == "XDG_RUNTIME_DIR" } }

    private static func hasDisplay(_ environment: [String: String], answers: (String) -> Bool) -> Bool {
        guard environment["WAYLAND_DISPLAY"].map({ !$0.isEmpty }) == true, let path = WaylandConnection.socketPath(environment: environment) else { return false }
        return answers(path)
    }

    /// Whether something takes connections at the socket; the file alone stays after a crash.
    static func answers(_ path: String) -> Bool { (try? LineSocket.connect(path: path)) != nil }

    private static func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    /// The environment systemd's user manager starts services with, or nil without one.
    private static func offered() async -> [String: String]? {
        guard let connection = try? await SessionBus.shared.connection(),
              let list = try? await connection.property(
                  "org.freedesktop.systemd1", "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager", "Environment"
              ).elements else { return nil }
        return variables(in: list.compactMap(\.string))
    }

    /// The variables in lines of `NAME=value`.
    static func variables(in lines: [String]) -> [String: String] {
        lines.reduce(into: [:]) { found, line in
            guard let sign = line.firstIndex(of: "=") else { return }
            found[String(line[..<sign])] = String(line[line.index(after: sign)...])
        }
    }
}
