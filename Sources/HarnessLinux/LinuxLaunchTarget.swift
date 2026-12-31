import Foundation
import HarnessCore
import HarnessProtocol

/// What a launch is for: the running app its name, its program's path or its process ID means, or
/// what to start.
struct LaunchTarget {
    /// The running app; nil when it has to be started.
    var running: ATSPIApp?
    /// The name or path to start it by.
    var query: String
    /// What starts it, when that is known from a copy that has ended.
    var command: LinuxApps.Command?

    /// Finds what `query` means, waiting for a copy that is closing to be gone and then looking
    /// again, since another may run. A process ID means that copy alone: when it has ended while
    /// another runs, that is an error rather than a launch in the other.
    static func find(_ query: String, context: ActionContext) async throws -> LaunchTarget {
        for _ in 0..<5 {
            guard var app = await running(query), let pid = app.pid else { break }
            if app.name.isEmpty { app.name = LinuxDepartures.shared.past(pid)?.app.name ?? LinuxProcesses().program(of: pid).map { ($0 as NSString).lastPathComponent } ?? "" }
            LinuxDepartures.shared.remember(LinuxDesktop.ref(of: app))
            guard try await LinuxDepartures.shared.hasLeft(pid, context: context) else { return LaunchTarget(running: app, query: query) }
            if pid_t(query) != nil { break }
        }
        guard let pid = pid_t(query) else { return LaunchTarget(query: query) }
        guard !LinuxApps.isAlive(pid) else {
            throw RPCError(code: RPCErrorCode.notFound, message: "The process \(pid) runs but shows no window to accessibility. Name the app to start instead.")
        }
        guard let past = LinuxDepartures.shared.past(pid) else {
            throw RPCError(code: RPCErrorCode.notFound, message: "No app runs as pid \(pid), and which one did isn't known. Name the app to start instead.")
        }
        let apps = (try? await ATSPI.apps(on: ATSPIBus.shared.connection())) ?? []
        if let other = apps.first(where: { $0.pid != nil && LinuxDesktop.displayName($0) == past.app.name })?.pid {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(past.app.name) (pid \(pid)) has quit, and another copy of it runs as pid \(other), so nothing was started. Name the app to use that one, or start a copy of its own with launch new."
            )
        }
        return LaunchTarget(query: past.app.bundleIdentifier ?? past.app.name, command: past.command)
    }

    /// The running app `query` means, on the accessibility bus or with a window that the compositor alone tells of.
    private static func running(_ query: String) async -> ATSPIApp? {
        guard let apps = try? await ATSPI.apps(on: ATSPIBus.shared.connection()) else { return nil }
        if let app = try? pick(query, from: apps) { return app }
        return try? pick(query, from: await UnlistedWindows.apps(besides: apps))
    }

    /// The running app of `apps` that `query` means: a process ID, a name, or the path of the program
    /// it runs or was started by.
    static func pick(
        _ query: String, from apps: [ATSPIApp], processes: LinuxProcesses = LinuxProcesses(), installed: InstalledApps = .shared
    ) throws -> ATSPIApp {
        let query = query.trimmingCharacters(in: .whitespaces)
        if let pid = pid_t(query) {
            guard let app = apps.first(where: { $0.pid == pid }) else {
                throw RPCError(code: RPCErrorCode.notFound, message: "No app with an accessibility tree runs as pid \(pid).")
            }
            return app
        }
        guard query.contains("/") else { return try LinuxDesktop.pick(query, from: apps, installed: installed) }
        let path = (query as NSString).expandingTildeInPath
        if let app = apps.first(where: { app in app.pid.map { runs(path, as: $0, processes: processes) } ?? false }) { return app }
        throw RPCError(code: RPCErrorCode.notFound, message: "No app with an accessibility tree runs from \(path).")
    }

    /// Whether the process `pid` runs the program or script at `path`, or the program that the script
    /// there, beside it, starts.
    private static func runs(_ path: String, as pid: pid_t, processes: LinuxProcesses) -> Bool {
        guard let program = processes.program(of: pid).map(resolved) else { return false }
        let asked = resolved(path)
        if asked == program { return true }
        if isInterpreter(program) { return processes.arguments(of: pid).dropFirst().first { !$0.hasPrefix("-") }.map(resolved) == asked }
        return leads(asked, to: program)
    }

    /// Whether a script at `path` starts the `program` beside it.
    static func leads(_ path: String, to program: String) -> Bool {
        guard (path as NSString).deletingLastPathComponent == (program as NSString).deletingLastPathComponent, let script = script(at: path) else { return false }
        return script.contains("/" + (program as NSString).lastPathComponent)
    }

    /// The start of the script at `path`; nil when the file is none.
    private static func script(at path: String) -> String? {
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        guard let head = try? file.read(upToCount: 65_536), head.starts(with: Data("#!".utf8)) else { return nil }
        return String(decoding: head, as: UTF8.self)
    }

    /// The process IDs of the copies of `app` that run: those with its program and its name.
    static func copies(of app: ATSPIApp, among apps: [ATSPIApp], processes: LinuxProcesses = LinuxProcesses()) -> [pid_t] {
        let program = app.pid.flatMap(processes.program(of:))
        return Set(apps.filter { $0.name == app.name }.compactMap(\.pid).filter { processes.program(of: $0) == program }).sorted()
    }

    /// A path with its links followed.
    static func resolved(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    /// The command that starts the running `app` again, which `query` named: of what starts an app by
    /// that or one of its own names, the one that runs the same program or may lead to it, such as a
    /// script, or else the program itself; nil when none can be told.
    static func command(
        for app: ATSPIApp, named query: String, processes: LinuxProcesses = LinuxProcesses(),
        find: (String) -> LinuxApps.Command? = { LinuxApps.command(for: $0) }
    ) -> LinuxApps.Command? {
        guard let pid = app.pid else { return nil }
        let program = processes.program(of: pid)
        let asked = pid_t(query) == nil ? [(query as NSString).expandingTildeInPath] : []
        let names = asked + [app.name, LinuxDesktop.displayName(app)] + [program.map { ($0 as NSString).lastPathComponent }].compactMap(\.self)
        let commands = names.filter { !$0.isEmpty }.compactMap(find).filter { !$0.arguments.isEmpty || !isInterpreter(resolved($0.executable)) }
        if let program, let same = commands.first(where: { resolved($0.executable) == resolved(program) }) { return same }
        if let leading = commands.first(where: { mayLead($0.executable) }) { return leading }
        guard let program, processes.sandbox(of: pid) == nil, !isInterpreter(program) else { return nil }
        return LinuxApps.Command(executable: program, arguments: [])
    }

    /// Whether the program at `path` runs others: a script, or a launcher of sandboxed apps.
    private static func mayLead(_ path: String) -> Bool {
        if ["env", "snap", "flatpak"].contains((resolved(path) as NSString).lastPathComponent) { return true }
        return script(at: path) != nil
    }

    /// Whether the program at `path` runs what its arguments name, so that a file given to it alone
    /// would be run rather than opened.
    static func isInterpreter(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return ["python", "node", "gjs", "gjs-console", "java", "perl", "ruby", "bash", "dash", "sh", "electron", "mono", "dotnet", "wine", "php", "lua"]
            .contains { name == $0 || name.hasPrefix($0) && name.dropFirst($0.count).allSatisfy { $0.isNumber || ".-_".contains($0) } }
    }
}
