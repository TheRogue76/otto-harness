import Foundation
import HarnessCore
import HarnessProtocol

/// Launching Linux desktop apps.
extension LinuxApps {
    /// Starts an app and waits for its first window, or opens files and addresses with it when it
    /// runs, in a window no other session works in; one that runs with no window is asked to open
    /// one, unless `refusal` says why this caller may not act in it, and one that is closing is
    /// waited for and started afresh.
    public static func launch(
        _ params: LaunchMethod.Params, context: ActionContext = .unattended, refusal: @Sendable () async -> RPCError? = { nil }
    ) async throws -> LaunchMethod.Result {
        try refuseDevices(params.app, verb: "launch", android: "android launch", simulator: "sim launch")
        let started = Date()
        let items = params.open.map { LaunchMethod.openItem($0) }
        let target = params.newInstance == true ? LaunchTarget(query: params.app) : try await LaunchTarget.find(params.app, context: context)
        guard let running = target.running else {
            guard params.window == nil else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "A window to open in only applies when \(params.app) is already running.")
            }
            return try await start(target, params, opening: items, since: started, context: context)
        }
        let app = LinuxDesktop.ref(of: running)
        try OwnUI.refuse(app)
        let windows: [WindowInfo]
        do {
            windows = try await self.windows(of: app)
        } catch where !isAlive(app.pid) {
            return try await launch(params, context: context, refusal: refusal)
        }
        var result = LaunchMethod.Result(app: app, windows: windows, alreadyRunning: true, milliseconds: 0)
        if !items.isEmpty {
            result = try await LinuxOpening(app: running, query: params.app, context: context).open(items, in: params.window, windows: windows, timeout: params.timeout)
        } else if windows.isEmpty, params.openWindow != false {
            if let refused = await refusal() { throw refused }
            result = try await LinuxOpening(app: running, query: params.app, context: context).openWindow(timeout: params.timeout)
        }
        if result.alreadyRunning, !params.arguments.isEmpty || !params.environment.isEmpty {
            result.notices = [Notice(
                kind: "launchArgumentsIgnored",
                message: "\(app.name) was already running, so its launch arguments and environment weren't applied. launch new starts another copy with them."
            )] + (result.notices ?? [])
        }
        if !items.isEmpty || windows.isEmpty { settle(result, owner: context.owner) }
        result.notices = (result.notices ?? []) + notApplied(params, isRunning: result.alreadyRunning)
        if result.notices?.isEmpty == true { result.notices = nil }
        result.milliseconds = milliseconds(since: started)
        return result
    }

    /// The notice that names the options of a launch that do nothing on Linux.
    static func notApplied(_ params: LaunchMethod.Params, isRunning: Bool) -> [Notice] {
        let named = [("appearance", params.appearance), ("language", params.language), ("locale", params.locale)].filter { $0.1 != nil }.map(\.0)
        let options = named.isEmpty ? [] : ["\(named.joined(separator: ", ")) \(named.count == 1 ? "does" : "do") nothing on Linux; apps go by their own settings or what env= gives them"]
        let front = isRunning && params.activate ? ["launch doesn't bring a running app forward on Linux; window activate does"] : []
        return (options + front).map { Notice(kind: "launchOptionsIgnored", message: "\($0).") }
    }

    /// Starts what `target` means and waits for its first window.
    private static func start(
        _ target: LaunchTarget, _ params: LaunchMethod.Params, opening items: [String], since started: Date, context: ActionContext
    ) async throws -> LaunchMethod.Result {
        let query = target.query.contains("/") ? (target.query as NSString).expandingTildeInPath : target.query
        guard let command = target.command ?? command(for: query) else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "Can't find an app called “\(target.query)”. Give the name its desktop entry shows, its desktop file ID, a command on PATH, or a path to the program."
            )
        }
        try OwnUI.refuse(starting: command, arguments: params.arguments)
        let (extra, treeNotice) = HiddenTrees.launchArguments(for: command.executable, given: command.arguments + params.arguments)
        let named = InstalledApps.shared.called(target.query).first?.name ?? (target.query as NSString).lastPathComponent
        try await context.ask(before: AskedStep(.other(LinuxOpening.question(opening: items, with: named)), in: AppRef(name: named, bundleIdentifier: nil, pid: 0)))
        try await context.throwIfStopped()
        let pid: pid_t
        do {
            pid = try Spawn.app(
                command.executable, arguments: command.arguments + extra + items + params.arguments,
                environment: UnlistedWindows.launchEnvironment(params.environment)
            ).pid
        } catch {
            throw RPCError(code: RPCErrorCode.failed, message: "Couldn't start \(command.executable): \(error.localizedDescription)")
        }
        let deadline = started.addingTimeInterval(params.timeout > 0 ? params.timeout : 10)
        var shown: Date?
        while Date() < deadline {
            try await Task.sleep(for: .milliseconds(200))
            try await context.throwIfStopped()
            let query = isAlive(pid) ? String(pid) : query
            if let app = try? await runningApp(query), let windows = try? await windows(of: app), !windows.isEmpty {
                let since = shown ?? Date()
                shown = since
                let hasContent = await hasContent(String(app.pid))
                let isLate = Date().timeIntervalSince(since) > UnlistedWindows.launchPatience
                guard hasContent || isLate else { continue }
                if !hasContent, !(await UnlistedWindows.isUnlisted(app.pid)) { continue }
                LinuxDepartures.shared.remember(app)
                let launched = LaunchMethod.Result(
                    app: app, windows: windows, alreadyRunning: false, milliseconds: milliseconds(since: started),
                    notices: [treeNotice, hasContent ? nil : UnlistedWindows.notice(of: app.name)].compactMap(\.self) + notApplied(params, isRunning: false)
                )
                settle(launched, owner: context.owner)
                return launched
            }
        }
        let name = (command.executable as NSString).lastPathComponent
        return LaunchMethod.Result(
            app: AppRef(name: name, bundleIdentifier: nil, pid: pid), windows: [], alreadyRunning: false,
            milliseconds: milliseconds(since: started),
            notices: [Notice(kind: "noWindow", message: "\(name) started but showed no window with an accessibility tree in time.")]
        )
    }

    /// The windows of the copy of an app that `app` names.
    static func windows(of app: AppRef) async throws -> [WindowInfo] {
        try await LinuxDesktop.windows(WindowsMethod.Params(app: String(app.pid))).windows
    }

    /// Has requests that read the app a launch started or opened something in wait until its windows
    /// hold still.
    private static func settle(_ launched: LaunchMethod.Result, owner: String) {
        guard !launched.windows.isEmpty else { return }
        let target = Target(app: String(launched.app.pid))
        SettlingWait.start(owner: owner, app: launched.app, window: nil) { wait in
            _ = await LinuxDesktop.untilStill(target, limit: SettlePace.limit, wait: wait)
        }
    }

    private static func milliseconds(since start: Date) -> Int {
        Int(Date().timeIntervalSince(start) * 1000)
    }
}
