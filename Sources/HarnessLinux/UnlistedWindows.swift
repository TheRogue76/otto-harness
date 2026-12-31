import Foundation
import HarnessDBus
import HarnessProtocol
import Synchronization

/// The windows of apps that give accessibility none, as the compositor lists them: a Qt app that wasn't told that
/// accessibility is on, one in a sandbox that keeps it from asking, or one made with a toolkit that has none. Such an app is
/// a stand-in with a bus name of its own, whose items are its windows with nothing in them.
enum UnlistedWindows {
    private static let prefix = "org.otto.Unlisted.p"
    /// How long an app gets to publish a window the compositor has already.
    static let patience = Duration.milliseconds(150)

    /// How long an app that has just been started gets to publish its window once the compositor has it, in seconds.
    static let launchPatience: TimeInterval = 2

    /// What an app is started with: Otto's own environment with `given`, and Qt told to publish its windows without asking
    /// whether accessibility is on, which a sandbox may not let it.
    static func launchEnvironment(_ given: [String: String], own: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        ["QT_LINUX_ACCESSIBILITY_ALWAYS_ON": "1"].merging(own) { _, own in own }.merging(given) { _, given in given }
    }

    /// Whether no window of `pid` is on the accessibility bus though the compositor has one.
    static func isUnlisted(_ pid: Int32) async -> Bool {
        guard let connection = try? await ATSPIBus.shared.connection(), let apps = try? await ATSPI.apps(on: connection) else { return false }
        guard let app = apps.first(where: { $0.pid == pid }) else { return await has(pid) }
        return await Self.app(insteadOf: app, on: connection) != nil
    }

    /// The processes found to publish no window.
    private static let known = Mutex<Set<Int32>>([])

    /// The bus name of the stand-in for the process `pid`.
    static func bus(of pid: Int32) -> String { prefix + String(pid) }

    /// The process a stand-in's bus name is of; nil for the name of an app that is on the bus.
    static func pid(of bus: String) -> Int32? {
        bus.hasPrefix(prefix) ? Int32(bus.dropFirst(prefix.count)) : nil
    }

    /// The items of the stand-in for `pid`; it throws once the process has ended.
    static func items(of pid: Int32) async throws -> [ATSPIItem] {
        guard LinuxApps.isAlive(pid) else {
            throw RPCError(code: RPCErrorCode.notFound, message: "No app runs as pid \(pid).")
        }
        return items(of: pid, in: try await Compositors.current()?.windows() ?? [])
    }

    /// The app itself, and a frame for each window of `windows` that is `pid`'s.
    static func items(of pid: Int32, in windows: [CompositorWindow]) -> [ATSPIItem] {
        let own = windows.filter { $0.pid == pid && !OwnUI.current.owns($0) }
        let paths = own.map(path)
        func item(_ path: String, parent: String, index: Int, name: String, role: UInt32, states: [ATSPIState], children: [String]) -> ATSPIItem {
            ATSPIItem(
                path: path, parent: parent, index: index, childCount: children.count, interfaces: parent.isEmpty ? [] : ["org.a11y.atspi.Component"], name: name, role: role, description: "",
                states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: children
            )
        }
        let frames = zip(own, paths).enumerated().map { index, found in
            let (window, path) = found
            let states: [ATSPIState] = [.enabled, .sensitive, .visible] + (window.minimized ? [.iconified] : [.showing]) + (window.focused ? [.active] : [])
            return item(path, parent: ATSPI.root, index: index, name: window.title, role: PlainWindows.frame, states: states, children: [])
        }
        return [item(ATSPI.root, parent: "", index: 0, name: "", role: 75, states: [.enabled], children: paths)] + frames
    }

    private static func path(of window: CompositorWindow) -> String { "\(ATSPI.root)/\(window.key ?? String(window.id))" }

    /// How large the window at `path` of the stand-in for `pid` is, from its own corner.
    static func box(of path: String, pid: Int32) async -> CGRect? {
        let windows = (try? await Compositors.current()?.windows()) ?? []
        return windows.first { $0.pid == pid && Self.path(of: $0) == path }.map { CGRect(origin: .zero, size: $0.frame.size) }
    }

    /// The stand-in for `app`, which published no window, when the compositor has one of its; it gets a moment to publish
    /// it the first time.
    static func app(insteadOf app: ATSPIApp, on connection: DBusConnection) async -> ATSPIApp? {
        guard let pid = app.pid, Self.pid(of: app.bus) == nil, await has(pid) else { return nil }
        if !known.withLock({ $0.contains(pid) }) {
            try? await Task.sleep(for: patience)
            let items = (try? await ATSPI.walk(app.bus, on: connection, from: ATSPI.root, limit: 200, depth: 2)) ?? []
            guard !items.contains(where: AppWindows.isWindow) else { return nil }
            known.withLock { _ = $0.insert(pid) }
        }
        return ATSPIApp(bus: bus(of: pid), name: app.name, pid: pid)
    }

    private static func has(_ pid: Int32) async -> Bool {
        guard let windows = try? await Compositors.current()?.windows() else { return false }
        return items(of: pid, in: windows).contains(where: AppWindows.isWindow)
    }

    /// Stand-ins for the apps with a window that aren't in `apps` at all.
    static func apps(besides apps: [ATSPIApp]) async -> [ATSPIApp] {
        Self.apps(besides: apps, windows: (try? await Compositors.current()?.windows()) ?? [])
    }

    static func apps(
        besides apps: [ATSPIApp], windows: [CompositorWindow], installed: InstalledApps = .shared, program: (Int32) -> String? = { LinuxProcesses().program(of: $0) }
    ) -> [ATSPIApp] {
        var seen = Set(apps.compactMap(\.pid))
        return windows.compactMap { window in
            guard let pid = window.pid, !OwnUI.current.owns(window), seen.insert(pid).inserted else { return nil }
            let name = installed.identities(of: pid).first?.name ?? window.appID.flatMap { $0.isEmpty ? nil : $0 } ?? program(pid).map { ($0 as NSString).lastPathComponent }
            return ATSPIApp(bus: bus(of: pid), name: name ?? "", pid: pid)
        }
    }

    /// `listed`, apps with their windows, with those the compositor alone has windows for; when `isWhole`, also those that
    /// aren't listed. A sandboxed app may have another process on the bus than in the compositor, so a window with the
    /// title of one of such an app's is that one.
    static func completed(_ listed: [(app: ATSPIApp, windows: [ATSPIItem])], with windows: [CompositorWindow], isWhole: Bool) -> [(app: ATSPIApp, windows: [ATSPIItem])] {
        var published = Set(listed.filter { !$0.windows.isEmpty }.compactMap(\.app.pid))
        func own(_ pid: Int32) -> [ATSPIItem] { items(of: pid, in: windows).filter(AppWindows.isWindow) }
        let found = listed.map { entry in
            guard let pid = entry.app.pid, !published.contains(pid) else { return entry }
            let frames = own(pid)
            guard !frames.isEmpty else { return entry }
            published.insert(pid)
            return (app: ATSPIApp(bus: bus(of: pid), name: entry.app.name, pid: pid), windows: frames)
        }
        guard isWhole else { return found }
        let placed = Set(windows.compactMap(\.pid))
        let sandboxed = Set(listed.filter { entry in entry.app.pid.map { !placed.contains($0) } ?? true }.flatMap { $0.windows.map(\.name) })
        return found + apps(besides: listed.map(\.app), windows: windows.filter { !sandboxed.contains($0.title) }).map { app in (app: app, windows: app.pid.map(own) ?? []) }
    }

    /// What is said each time a window of the stand-in for the app called `name` is read.
    static func notice(of name: String) -> Notice {
        Notice(
            kind: "treeHidden",
            message: "\(name) gives accessibility nothing of its window, so what is in it can't be listed. Keys, typing and scroll reach it; for the rest work from pictures: see, then click <x>,<y>."
        )
    }
}
