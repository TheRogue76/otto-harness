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
        if let app = try? LinuxDesktop.pick(query, from: apps) { return app.pid }
        guard let program = LinuxApps.command(for: query)?.executable else { return nil }
        return pid(running: program, among: apps.compactMap(\.pid)) { LinuxProcesses().snapshot(of: $0)?.path }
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
