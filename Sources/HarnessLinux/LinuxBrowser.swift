import Foundation
import HarnessProtocol

/// A running web browser as `/proc` shows it: its program and the profile it has open, by which its
/// own command hands it files and addresses.
struct LinuxBrowser: Equatable {
    /// What a browser is built on, which says how its command names a profile.
    enum Engine: Equatable {
        case chromium, gecko
    }

    var engine: Engine
    var program: String
    /// The folder of the profile: Firefox's own, or the one Chromium keeps its profiles in.
    var profile: String

    /// The browsers known, by the name of their program's file.
    private static let engines: [String: Engine] = [
        "chrome": .chromium, "chromium": .chromium, "chromium-browser": .chromium, "brave": .chromium, "msedge": .chromium,
        "vivaldi-bin": .chromium, "opera": .chromium,
        "firefox": .gecko, "firefox-bin": .gecko, "librewolf": .gecko, "waterfox": .gecko,
    ]

    /// What the browser whose program is at `path` is built on; nil for a program that is no known
    /// browser.
    static func engine(of path: String) -> Engine? {
        engines[(path as NSString).lastPathComponent]
    }

    /// What the browser that runs as `pid` is built on; nil for a process that is no known browser.
    static func engine(of pid: pid_t, processes: LinuxProcesses = LinuxProcesses()) -> Engine? {
        processes.program(of: pid).flatMap(engine(of:))
    }

    /// The browser that runs as `pid`; nil when that is none. Throws, naming it `name`, when it runs
    /// in a sandbox or its profile can't be told.
    static func running(_ pid: pid_t, name: String, processes: LinuxProcesses = LinuxProcesses()) throws -> LinuxBrowser? {
        guard let program = processes.program(of: pid), let engine = engine(of: program) else { return nil }
        if let sandbox = processes.sandbox(of: pid) {
            throw refusal("\(name) runs in \(sandbox.name)'s sandbox, where its own command can't be run from outside")
        }
        guard let profile = profile(of: engine, pid: pid, files: processes.openFiles(of: pid)) else {
            throw refusal("Which profile \(name) (pid \(pid)) has open can't be told, and another one would open in a browser of its own")
        }
        return LinuxBrowser(engine: engine, program: program, profile: profile)
    }

    /// The profile a browser that runs as `pid` has open, by the paths of the `files` it holds open:
    /// the folder of Firefox's lock, or the one above them whose lock names Chromium's process; nil
    /// when there is none or more than one.
    static func profile(of engine: Engine, pid: pid_t, files: [String]) -> String? {
        var found: Set<String> = []
        switch engine {
        case .gecko:
            for file in files where (file as NSString).lastPathComponent == ".parentlock" { found.insert((file as NSString).deletingLastPathComponent) }
        case .chromium:
            var seen: Set<String> = []
            for file in files where file.hasPrefix("/") {
                var folder = (file as NSString).deletingLastPathComponent
                while folder != "/", seen.insert(folder).inserted {
                    if isLocked(folder, by: pid) { found.insert(folder) }
                    folder = (folder as NSString).deletingLastPathComponent
                }
            }
        }
        return found.count == 1 ? found.first : nil
    }

    private static func isLocked(_ folder: String, by pid: pid_t) -> Bool {
        let lock = try? FileManager.default.destinationOfSymbolicLink(atPath: "\(folder)/SingletonLock")
        return lock?.hasSuffix("-\(pid)") ?? false
    }

    /// The command that starts the browser with its profile, or has the one that runs open a window.
    var command: LinuxApps.Command {
        switch engine {
        case .chromium: LinuxApps.Command(executable: program, arguments: ["--user-data-dir=\(profile)"])
        case .gecko: LinuxApps.Command(executable: program, arguments: ["--profile", profile])
        }
    }

    /// The commands that have the browser open `items`, files by their whole path or addresses, each
    /// in a tab of the same window: Firefox opens a new window for several at once.
    func commands(opening items: [String]) -> [LinuxApps.Command] {
        let addresses = items.map { LaunchMethod.isURL($0) || $0 == "about:blank" ? $0 : URL(fileURLWithPath: $0).absoluteString }
        let groups = engine == .gecko ? addresses.map { [$0] } : [addresses]
        return groups.map { LinuxApps.Command(executable: program, arguments: command.arguments + $0) }
    }

    private static func refusal(_ reason: String) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(reason), so nothing was opened. An address can be put in its address bar by hand: key ctrl+l, key ctrl+a, type real \"<address>\" and key return."
        )
    }
}

/// What keeps a process apart from the rest of the system.
enum LinuxSandbox: Equatable {
    case flatpak, snap

    /// Its name as people know it.
    var name: String {
        switch self {
        case .flatpak: "Flatpak"
        case .snap: "snap"
        }
    }
}

extension LinuxProcesses {
    /// The path of a process's program, also after an update has replaced it; nil when it can't be
    /// read.
    func program(of pid: pid_t) -> String? {
        guard let path = try? FileManager.default.destinationOfSymbolicLink(atPath: "\(procRoot)/\(pid)/exe"), !path.isEmpty else { return nil }
        let gone = " (deleted)"
        return path.hasSuffix(gone) ? String(path.dropLast(gone.count)) : path
    }

    /// What the files a process holds open are called, sockets and pipes among them.
    func openFiles(of pid: pid_t) -> [String] {
        let folder = "\(procRoot)/\(pid)/fd"
        let numbers = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return numbers.compactMap { try? FileManager.default.destinationOfSymbolicLink(atPath: "\(folder)/\($0)") }
    }

    /// The sandbox a process runs in; nil when it runs in none known.
    func sandbox(of pid: pid_t) -> LinuxSandbox? {
        if FileManager.default.fileExists(atPath: "\(procRoot)/\(pid)/root/.flatpak-info") { return .flatpak }
        let label = Self.contents(of: "\(procRoot)/\(pid)/attr/current").map { String(decoding: $0, as: UTF8.self) }
        return label?.hasPrefix("snap.") == true ? .snap : nil
    }

    /// The variables to run the command of the app `pid` with: those it was started with, or the
    /// helper's own for an app that has written over them or runs in a sandbox, without the tokens
    /// that brought its window to the front.
    func environmentForCommand(of pid: pid_t, own: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let its = environment(of: pid)
        var environment = its["HOME"] == nil || sandbox(of: pid) != nil ? own : its
        for token in ["XDG_ACTIVATION_TOKEN", "DESKTOP_STARTUP_ID"] { environment[token] = nil }
        return environment
    }
}
