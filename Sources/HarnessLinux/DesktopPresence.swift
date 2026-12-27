import Foundation
import HarnessDBus
import HarnessWayland

/// Whether a desktop is there now for Otto's windows and shortcuts. Between a logout and the next login, and
/// while the desktop starts again, there is none, and nothing may call the portal: the call would start it.
public enum DesktopPresence {
    /// The program each desktop can't do without, by its name on the session bus.
    static func keeper(of desktop: LinuxPermissions.Desktop) -> String? {
        switch desktop {
        case .gnome: "org.gnome.Shell"
        case .kde: "org.kde.KWin"
        case .none, .sway, .other: nil
        }
    }

    /// Whether `desktop` is there, by whether its display takes a connection and its keeper is on the bus; nil
    /// for what can't be told, which counts as there.
    static func isThere(_ desktop: LinuxPermissions.Desktop, displayAnswers: Bool?, keeperRuns: Bool?) -> Bool {
        guard desktop != .none, displayAnswers != false else { return false }
        return keeper(of: desktop) == nil || keeperRuns != false
    }

    /// Looks whether a desktop is there, in the session the user is in now.
    public static func check() async -> Bool {
        if await look() { return true }
        guard await SessionEnvironment.renew() else { return false }
        return await look()
    }

    /// Why no desktop is found although one runs, in words for the user; nil when one is found or none runs.
    static func trouble() async -> String? {
        guard await !check() else { return nil }
        return await DisplaySearch.look().trouble(given: ProcessInfo.processInfo.environment["WAYLAND_DISPLAY"])
    }

    private static func look() async -> Bool {
        let desktop = LinuxPermissions.Desktop.current()
        guard desktop != .none else { return false }
        let answers = WaylandConnection.socketPath(environment: ProcessInfo.processInfo.environment).map(SessionEnvironment.answers)
        guard answers != false, let keeper = keeper(of: desktop) else { return isThere(desktop, displayAnswers: answers, keeperRuns: nil) }
        return isThere(desktop, displayAnswers: answers, keeperRuns: await runs(keeper))
    }

    private static func runs(_ name: String) async -> Bool? {
        guard let bus = try? await SessionBus.shared.connection(),
              let reply = try? await bus.call(
                  "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", [.string(name)], timeout: .seconds(2)
              ) else { return nil }
        return reply.first == .boolean(true)
    }
}
