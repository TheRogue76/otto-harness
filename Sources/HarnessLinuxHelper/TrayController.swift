import Foundation
import HarnessCore
import HarnessHelperCore
import HarnessLinux
import HarnessProtocol
import Observation

/// The icon, as the Mac's menu bar icon: in GNOME's top bar through the harness's extension, or
/// a tray icon elsewhere; an orange dot while agents act or are stopped, a pairing request waits,
/// or a permission is missing. A click opens the panel; the tray icon's menu (a right-click, or
/// any click without the panel installed) has the sessions, Stop all and setup.
@MainActor
final class TrayController {
    let helper: LinuxHelper
    private var icon: TrayIcon?
    private var topBar: TopBarIcon?
    /// Which of the two is shown, as what shows them comes and goes.
    private lazy var keeper = IconKeeper(preference: helper.tower.isInstalled ? [.topBar, .tray] : [.tray], stage: self)
    private var watch: BusNameWatch?
    /// The permissions as last checked, every 30 s and after setting up.
    private(set) var permissions: [PermissionsMethod.Item] = []
    /// The keys that stop every agent, as last checked with the permissions.
    private var stopKeys: String?
    var permissionsMissing: Bool { permissions.contains { $0.state == .missing } }

    init(helper: LinuxHelper) {
        self.helper = helper
    }

    /// Shows the icon wherever something shows icons, now or later, and keeps it and the permissions current.
    func start() async {
        await watchHosts()
        await checkPermissions()
        if permissionsMissing, await DesktopPresence.check() { helper.tower.openSetup() }
        observe()
        Task { [weak self] in
            while let self {
                try? await Task.sleep(for: .seconds(30))
                await self.followSession()
                await self.watchHosts()
                await self.checkPermissions()
            }
        }
    }

    /// Follows what can show the icon, unless that is being done.
    private func watchHosts() async {
        if let watch, !watch.hasEnded { return }
        if watch != nil {
            watch = nil
            await keeper.lostAll()
        }
        guard let watch = try? await BusNameWatch.start([TopBarIcon.hostName, TrayIcon.hostName]) else { return }
        self.watch = watch
        Task { [weak self] in
            for await news in watch.news {
                guard let self else { return }
                let host = news.name == TrayIcon.hostName ? IconHost.tray : .topBar
                Task { await self.keeper.heard(host, isThere: news.isOwned) }
            }
        }
    }

    /// Opens the panel by the icon that was clicked, in the session the user is in now.
    private func clicked(_ x: Int32, _ y: Int32) async {
        await followSession()
        helper.tower.open(near: x, y)
    }

    /// Moves on to the user's new session when the one the helper knew has ended, and starts the bar and binds
    /// the shortcuts there.
    func followSession() async {
        guard await SessionEnvironment.renew() else { return }
        helper.talk.update()
        await LinuxShortcuts.shared.tend()
    }

    private func observe() {
        withObservationTracking {
            _ = look()
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh()
                self?.observe()
            }
        }
    }

    /// Checks the permissions again, and updates the icon when one changed.
    func checkPermissions() async {
        let checked = await LinuxPermissions.status()
        let keys = await LinuxShortcuts.shared.stopKeys
        if checked != permissions || keys != stopKeys {
            (permissions, stopKeys) = (checked, keys)
            refresh()
        }
    }

    /// Asks for every missing permission, as `permissions grant` does, or just `item`.
    func setUp(item: String? = nil) async {
        _ = try? await LinuxPermissions.run(.init(action: .grant, item: item))
        await checkPermissions()
    }

    func refresh() {
        let current = look()
        icon?.update(current)
        if let topBar { Task { try? await topBar.update(title: current.tooltip, attention: current.attention) } }
    }

    /// What the icon and its menu show now.
    func look() -> TrayIcon.Look {
        let activity = helper.activity
        let name = helper.variant.appName
        let driving = activity.sessions.count
        let state = activity.allStopped ? "Stopped" : driving == 0 ? "Idle" : "● \(driving) driving"
        var items: [TrayIcon.Item] = [TrayIcon.Item("\(name) — \(state)", enabled: false)]
        if !helper.pairing.pending.isEmpty {
            items.append(TrayIcon.Item("Waiting for you to allow \(helper.pairing.pending.map(\.caller.displayName).joined(separator: ", "))", enabled: false))
        }
        for session in activity.sessions.sorted(by: { $0.lastActivity > $1.lastActivity }) {
            let place = session.lastApp.map { " in \($0)" } ?? ""
            items.append(TrayIcon.Item("\(activity.fullName(of: session))\(place) · step \(session.steps)", enabled: false))
            items.append(TrayIcon.Item("      \(session.last.shortSummary)", enabled: false))
        }
        let idleStopped = activity.stoppedAgents.filter { key, _ in !activity.sessions.contains { $0.agentKey == key } }
        for stopped in idleStopped.values.sorted() {
            items.append(TrayIcon.Item("\(stopped) · stopped", enabled: false))
        }
        items.append(.separatorLine)
        if helper.tower.isInstalled { items.append(TrayIcon.Item("Open \(name)", action: "open")) }
        if activity.allStopped || !activity.stoppedAgents.isEmpty {
            items.append(TrayIcon.Item("Resume all agents", action: "resume"))
        }
        if !activity.allStopped {
            items.append(TrayIcon.Item("Stop all agents\(stopKeys.map { "    \($0)" } ?? "")", action: "stop"))
        }
        if permissionsMissing {
            items.append(TrayIcon.Item("Set up permissions…", action: "setup"))
        }
        items.append(TrayIcon.Item("Show journal", action: "journal"))
        items.append(.separatorLine)
        items.append(TrayIcon.Item("Quit \(name)", action: "quit"))
        let attention = driving > 0 || activity.allStopped || !activity.stoppedAgents.isEmpty || !helper.pairing.pending.isEmpty || permissionsMissing
        return TrayIcon.Look(tooltip: "\(name) — \(state)", attention: attention, items: items)
    }

    private func perform(_ action: String) async {
        switch action {
        case "open":
            await followSession()
            helper.window.open()
        case "stop":
            helper.stopAll()
        case "resume":
            helper.activity.resumeAll()
        case "setup":
            await followSession()
            if helper.tower.isInstalled { helper.tower.openSetup() } else { await setUp() }
        case "journal":
            await followSession()
            _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/xdg-open"), arguments: [helper.journal.directory])
        case "quit":
            icon?.close()
            exit(0)
        default:
            break
        }
    }
}

extension TrayController: IconStage {
    func ask(_ host: IconHost) async -> IconAnswer {
        await followSession()
        switch host {
        case .tray: return .ready
        case .topBar: return await TopBarIcon.isOffered().map { $0 ? .ready : .refused } ?? .silent
        }
    }

    func show(on host: IconHost) async -> Bool {
        let current = look()
        switch host {
        case .topBar:
            topBar = await TopBarIcon.show(title: current.tooltip, attention: current.attention) { [weak self] x, y in
                Task { await self?.clicked(x, y) }
            }
        case .tray:
            icon = try? await TrayIcon.show(
                id: "\(HarnessProduct.linuxNameStem)\(helper.variant == .dev ? "-dev" : "")", title: helper.variant.appName,
                isMenu: !helper.tower.isInstalled, look: current,
                onAction: { [weak self] action in Task { await self?.perform(action) } },
                onActivate: { [weak self] x, y in Task { await self?.clicked(x, y) } }
            )
        }
        refresh()
        return icon != nil || topBar != nil
    }

    func takeAway() {
        icon?.close()
        topBar?.close()
        (icon, topBar) = (nil, nil)
    }
}
