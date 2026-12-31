import Foundation
import HarnessCore
import HarnessProtocol

/// Which process the app a request names is, for requests that wait for a window still settling.
public enum AppLookup {
    /// How long an app or the bus gets to answer: a lookup that would take longer isn't worth it.
    static let timeout = Duration.milliseconds(250)

    /// The process of the running app that `query` means, by the rules `place` goes by, or by its
    /// desktop entry or path; nil when none or several could be meant, or it can't be told quickly.
    public static func pid(of query: String) async -> Int32? {
        let query = query.trimmingCharacters(in: .whitespaces)
        if let pid = Int32(query), LinuxApps.isAlive(pid) { return pid }
        guard !query.isEmpty, Target.androidDevice(in: query) == nil, let connection = try? await ATSPIBus.shared.connection(),
              let apps = try? await ATSPI.apps(on: connection, timeout: timeout) else { return nil }
        if let app = try? await LinuxDesktop.pick(query, from: apps, orUnlisted: true) { return app.pid }
        guard let program = LinuxApps.command(for: query)?.executable else { return nil }
        return pid(running: program, among: apps.compactMap(\.pid)) { LinuxProcesses().snapshot(of: $0)?.path }
    }

    /// Every name a policy may know the app by that `query` means, the one to show first: what
    /// accessibility, its program and its desktop entry call it, whether it runs or is only installed.
    public static func names(for query: String) async -> [String?] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let apps = await (try? ATSPI.apps(on: ATSPIBus.shared.connection())) ?? []
        let isKnown = (try? LaunchTarget.pick(query, from: apps)) != nil
        return names(for: query, among: isKnown ? apps : apps + (await UnlistedWindows.apps(besides: apps)))
    }

    static func names(
        for query: String, among apps: [ATSPIApp], installed: InstalledApps = .shared, processes: LinuxProcesses = LinuxProcesses(),
        command: (String) -> LinuxApps.Command? = { LinuxApps.command(for: $0) }
    ) -> [String?] {
        var names: [String] = []
        var entries: [InstalledApp] = []
        var programs: [String] = []
        let running = try? LaunchTarget.pick(query, from: apps, processes: processes, installed: installed)
        if let running {
            names = [LinuxDesktop.displayName(running)] + LinuxDesktop.names(of: running)
        } else if let pid = Int32(query), let past = LinuxDepartures.shared.past(pid) {
            names = [past.app.name, past.app.bundleIdentifier].compactMap(\.self)
            programs = [past.command?.executable].compactMap(\.self)
        }
        if let pid = running?.pid ?? Int32(query) {
            entries = installed.identities(of: pid)
            programs += [processes.program(of: pid)].compactMap(\.self)
        }
        if Int32(query) == nil {
            entries += installed.called(query)
            programs += [command((query as NSString).expandingTildeInPath)?.executable].compactMap(\.self)
        }
        entries += programs.flatMap(installed.starting)
        names += entries.flatMap(\.names) + programs.map { ($0 as NSString).lastPathComponent } + programs + [query]
        var seen: Set<String> = []
        return names.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// The only one of `pids` whose program is the one at `path`, through links too.
    static func pid(running path: String, among pids: [Int32], program: (Int32) -> String?) -> Int32? {
        let wanted = resolved(path)
        let running = pids.filter { program($0).map(resolved) == wanted }
        return running.count == 1 ? running[0] : nil
    }

    private static func resolved(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }
}
