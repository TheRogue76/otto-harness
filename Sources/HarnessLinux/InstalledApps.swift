import Foundation
import Synchronization

/// An app as its desktop entry describes it.
struct InstalledApp: Sendable, Equatable {
    /// The desktop entry's ID, such as `org.gnome.TextEditor`.
    var id: String
    /// The name people know it by, such as Text Editor.
    var name: String
    /// The program it starts, with links followed; empty when it isn't there.
    var program: String
    /// What the entry gives that program, without field codes.
    var arguments: [String] = []
    /// What its windows are called when that isn't the ID.
    var windowClass: String?
    /// The snap it belongs to.
    var snap: String?
    /// Whether menus show it on this desktop.
    var isShown = true

    /// What the app may be asked for by: its name, its ID and the ID's last part.
    var names: [String] {
        [name, id, id.split(separator: ".").last.map(String.init) ?? id].reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Whether `query` is one of its names, ignoring case, spaces, dashes and underscores.
    func isCalled(_ query: String) -> Bool { names.contains { LinuxApps.matches(query, $0) } }
}

/// The apps the desktop entries describe, read again when a folder of them changes.
final class InstalledApps: Sendable {
    static let shared = InstalledApps()

    /// How long entries are trusted without their folder changing, since one can be edited in place.
    private static let trusted: TimeInterval = 60

    private struct Reading {
        var folders: [String: Date?]
        var date: Date
        var apps: [InstalledApp]
    }

    private let environment: [String: String]
    private let processes: LinuxProcesses
    private let reading = Mutex<Reading?>(nil)

    init(environment: [String: String] = ProcessInfo.processInfo.environment, processes: LinuxProcesses = LinuxProcesses()) {
        self.environment = environment
        self.processes = processes
    }

    /// Every app with a desktop entry, those that menus hide too.
    var all: [InstalledApp] {
        let folders = Dictionary(uniqueKeysWithValues: LinuxApps.applicationDirectories(environment).map { folder in
            (folder, (try? FileManager.default.attributesOfItem(atPath: folder))?[.modificationDate] as? Date)
        })
        if let known = reading.withLock({ $0 }), known.folders == folders, Date().timeIntervalSince(known.date) < Self.trusted { return known.apps }
        let apps = Self.read(environment)
        reading.withLock { $0 = Reading(folders: folders, date: Date(), apps: apps) }
        return apps
    }

    /// The apps that `query` names, exactly but for case and separators.
    func called(_ query: String) -> [InstalledApp] { all.filter { $0.isCalled(query) } }

    /// The apps that the program at `path` belongs to.
    func starting(_ path: String) -> [InstalledApp] {
        let program = LaunchTarget.resolved(path)
        return LaunchTarget.isInterpreter(program) ? [] : all.filter { $0.program == program }
    }

    /// The apps the process `pid` may be a running copy of: usually one; several when their entries
    /// can't be told apart by it, and none for a program without an entry.
    func identities(of pid: Int32) -> [InstalledApp] {
        let environment = processes.environment(of: pid)
        if environment["GIO_LAUNCHED_DESKTOP_FILE_PID"] == String(pid), let file = environment["GIO_LAUNCHED_DESKTOP_FILE"], file.hasSuffix(".desktop") {
            let id = String((file as NSString).lastPathComponent.dropLast(".desktop".count))
            let launched = all.filter { $0.id == id }
            if !launched.isEmpty { return launched }
        }
        if let package = processes.package(of: pid) {
            return all.filter { $0.id == package.name || ($0.snap != nil && $0.snap == package.name) }
        }
        guard let program = processes.program(of: pid).map(LaunchTarget.resolved) else { return [] }
        return Self.matching(program, arguments: Array(processes.arguments(of: pid).dropFirst()), among: all)
    }

    /// Those of `apps` that a process running `program` with `arguments` may be: with several of the
    /// same program, those whose own arguments it was given, the most of them.
    static func matching(_ program: String, arguments: [String], among apps: [InstalledApp]) -> [InstalledApp] {
        let isInterpreter = LaunchTarget.isInterpreter(program)
        let script = isInterpreter ? arguments.first { !$0.hasPrefix("-") }.map(LaunchTarget.resolved) : nil
        let found = apps.filter { app in
            guard !app.program.isEmpty else { return false }
            if app.program == program { return !isInterpreter || (!app.arguments.isEmpty && Set(app.arguments).isSubset(of: arguments)) }
            if let script { return app.program == script }
            return LaunchTarget.leads(app.program, to: program)
        }
        guard found.count > 1 else { return found }
        let fitting = found.filter { Set($0.arguments).isSubset(of: arguments) }
        let most = fitting.map(\.arguments.count).max()
        return fitting.filter { $0.arguments.count == most }
    }

    private static func read(_ environment: [String: String]) -> [InstalledApp] {
        let desktops = (environment["XDG_CURRENT_DESKTOP"] ?? "").split(separator: ":").map(String.init)
        var seen: Set<String> = []
        var apps: [InstalledApp] = []
        for folder in LinuxApps.applicationDirectories(environment) {
            for file in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() where file.hasSuffix(".desktop") {
                let id = String(file.dropLast(".desktop".count))
                guard !seen.contains(id), let text = try? String(contentsOfFile: "\(folder)/\(file)", encoding: .utf8), let entry = LinuxApps.DesktopEntry(text) else { continue }
                seen.insert(id)
                guard !entry.hidden, let name = entry.name, let exec = entry.exec else { continue }
                let words = command(LinuxApps.execWords(exec))
                let program = words.first.flatMap { LinuxApps.resolve($0, environment: environment) }
                let isThere = entry.tryExec.map { LinuxApps.resolve($0, environment: environment) != nil } ?? true
                apps.append(InstalledApp(
                    id: id, name: name, program: program.map(LaunchTarget.resolved) ?? "", arguments: Array(words.dropFirst()),
                    windowClass: entry.windowClass, snap: entry.snap, isShown: program != nil && isThere && entry.isShown(on: desktops)
                ))
            }
        }
        return apps
    }

    /// The words of a command without `env` and the variables it sets.
    private static func command(_ words: [String]) -> [String] {
        guard let first = words.first, (first as NSString).lastPathComponent == "env" else { return words }
        return Array(words.dropFirst().drop { $0.contains("=") || $0.hasPrefix("-") })
    }
}

extension LinuxProcesses {
    /// The Flatpak app or the snap a process belongs to; nil for one that is in neither.
    func package(of pid: pid_t) -> (sandbox: LinuxSandbox, name: String)? {
        switch sandbox(of: pid) {
        case .flatpak:
            let info = (try? String(contentsOfFile: "\(procRoot)/\(pid)/root/.flatpak-info", encoding: .utf8)) ?? ""
            let name = info.split(separator: "\n").first { $0.hasPrefix("name=") }.map { String($0.dropFirst("name=".count)) }
            return name.map { (.flatpak, $0) }
        case .snap:
            let label = Self.contents(of: "\(procRoot)/\(pid)/attr/current").map { String(decoding: $0, as: UTF8.self) } ?? ""
            let parts = label.split(separator: ".")
            return parts.count > 1 ? (.snap, String(parts[1])) : nil
        case nil: return nil
        }
    }
}
