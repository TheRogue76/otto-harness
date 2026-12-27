import Foundation
import Glibc
import HarnessDBus
import HarnessProtocol

/// Finds the user's display when the variables name none that answers: another desktop that ran in a window
/// may have left the name of its own.
struct DisplaySearch: Equatable, Sendable {
    /// A display that takes connections, and the process that listens there.
    struct Display: Equatable, Sendable {
        var name: String
        var listener: pid_t?
    }

    /// The program that is the desktop, by its name on the session bus, and the process that started it, which
    /// listens in its place when it is KWin's wrapper.
    struct Keeper: Equatable, Sendable {
        var desktop: LinuxPermissions.Desktop
        var pid: pid_t
        var parent: pid_t?
    }

    var displays: [Display]
    var keepers: [Keeper]

    /// The keeper of the desktop that is named, or the only one there is.
    func keeper(for named: LinuxPermissions.Desktop) -> Keeper? {
        keepers.first { $0.desktop == named } ?? (keepers.count == 1 ? keepers[0] : nil)
    }

    /// The user's display: the keeper's own, or without a keeper the only one that answers.
    func display(for named: LinuxPermissions.Desktop) -> String? {
        guard !keepers.isEmpty else { return displays.count == 1 ? displays[0].name : nil }
        guard let keeper = keeper(for: named) else { return nil }
        return displays.first { $0.listener == keeper.pid }?.name
            ?? displays.first { $0.listener != nil && $0.listener == keeper.parent }?.name
    }

    /// The variables of the session that was found, on top of those that are known; nil when none was.
    func session(from known: [String: String]) -> [String: String]? {
        let named = LinuxPermissions.Desktop.named(known["XDG_CURRENT_DESKTOP"])
        guard let display = display(for: named) else { return nil }
        var session = known
        session["WAYLAND_DISPLAY"] = display
        if let keeper = keeper(for: named), keeper.desktop != named { session["XDG_CURRENT_DESKTOP"] = keeper.desktop.label }
        return session
    }

    /// Why there is no desktop although displays answer, in words for the user; nil when none does, as in a session
    /// of X11.
    func trouble(given name: String?) -> String? {
        guard !displays.isEmpty, !keepers.isEmpty || displays.count > 1, !displays.contains(where: { $0.name == name }) else { return nil }
        let desktop = keepers.count == 1 ? "\(keepers[0].desktop.label) runs, but " : ""
        let given = name.flatMap { $0.isEmpty ? nil : $0 }.map { "It was given \($0), which isn't there" } ?? "It was given no name"
        let found = "\(displays.map(\.name).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))) \(displays.count == 1 ? "answers" : "answer")"
        return "\(desktop)\(HarnessProduct.displayName) can't tell which display is yours. \(given), and \(found)."
    }

    /// Looks at the sockets named `wayland-<number>` in the runtime folder, and at who holds the desktops' names.
    static func look(in folder: String? = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"]) async -> DisplaySearch {
        DisplaySearch(displays: folder.map(displays) ?? [], keepers: await keepers())
    }

    static func displays(in folder: String) -> [Display] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter(isDisplay).sorted().compactMap { name in
            let path = "\(folder)/\(name)"
            guard isOwn(path), let socket = try? LineSocket.connect(path: path) else { return nil }
            return Display(name: name, listener: LinuxProcesses().peerPID(ofSocket: socket.fd))
        }
    }

    /// Whether a file's name is one that compositors give a display by themselves.
    static func isDisplay(_ name: String) -> Bool {
        name.hasPrefix("wayland-") && name.count > 8 && name.dropFirst(8).allSatisfy { ("0"..."9").contains($0) }
    }

    private static func isOwn(_ path: String) -> Bool {
        var status = stat()
        return unsafe lstat(path, &status) == 0 && status.st_uid == getuid() && status.st_mode & S_IFMT == S_IFSOCK
    }

    private static func keepers() async -> [Keeper] {
        guard let bus = try? await SessionBus.shared.connection() else { return [] }
        var found: [Keeper] = []
        for desktop in [LinuxPermissions.Desktop.gnome, .kde] {
            guard let name = DesktopPresence.keeper(of: desktop),
                  let reply = try? await bus.call(
                      "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID", [.string(name)], timeout: .seconds(2)
                  ), let pid = reply.first?.int.map({ pid_t(truncatingIfNeeded: $0) }) else { continue }
            found.append(Keeper(desktop: desktop, pid: pid, parent: LinuxProcesses().parentPID(of: pid)))
        }
        return found
    }
}
