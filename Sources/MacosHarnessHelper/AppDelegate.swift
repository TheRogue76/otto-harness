import AppKit
import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessMac
import HarnessProtocol
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger(subsystem: "io.github.therogue76.macos-harness", category: "helper")
    private let variant = HarnessVariant(bundleIdentifier: Bundle.main.bundleIdentifier ?? "") ?? .dev
    private let activity = ActivityCenter()
    private let pairing = PairingCoordinator(store: PairingStore(), approvesEveryone: AppDelegate.isUnattendedChild)
    private let permissions = PermissionsModel()
    private let settings = HelperSettings()
    private let navigation = WindowNavigation()
    private var mainWindow: MainWindowController?
    private let thumbnails = WindowThumbnails()
    private let overlay = OverlayController()
    private var server: SocketServer?
    private var statusItem: StatusItemController?
    private var onboarding: OnboardingWindowController?
    private var hotkey: Hotkey?
    private var talkBar: TalkBarController?
    private lazy var asking = AskCenter(settings: settings)
    private let hooks = UIHooks()
    private let policy = PolicyStore.mac()
    private lazy var journal = Journal(directory: HarnessPaths.journalDirectory(for: variant))

    func applicationDidFinishLaunching(_ notification: Notification) {
        ScreenImagingProvider.use(MacScreenImaging())
        let router = Router(gate: pairing, observer: HelperObserver(activity: activity, policy: policy, journal: journal)) { app in
            await MainActor.run { try? AppResolver.resolve(app).pid }
        }
        HelperHandlers.register(
            on: router, pairing: pairing, activity: activity, overlay: overlay, ui: hooks, policy: policy,
            journalDirectory: journal.directory, asking: asking
        )
        let journal = self.journal
        Task { await journal.prune() }

        let server = SocketServer(path: HarnessPaths.socketPath(for: variant), router: router, identify: { .orPerson(SocketServer.identifyPeer($0)) })
        do {
            try server.start()
        } catch {
            log.error("could not start: \(String(describing: error), privacy: .public)")
            let alert = NSAlert()
            alert.messageText = "\(variant.appName) couldn't start"
            alert.informativeText = String(describing: error)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        self.server = server
        do {
            try LoginItem.follow()
        } catch {
            log.error("could not move the login item to this app: \(String(describing: error), privacy: .public)")
        }

        let onboarding = OnboardingWindowController(permissions: permissions, appName: variant.appName, restart: Self.restart)
        self.onboarding = onboarding
        let talkBar = TalkBarController(settings: settings, socketPath: HarnessPaths.socketPath(for: variant), variant: variant)
        self.talkBar = talkBar
        let actions = TowerActions(
            openWindow: { [weak self] in self?.mainWindow?.show($0) },
            openSetup: { onboarding.show() },
            editPolicy: { [policy] in Self.editPolicy(at: policy.path) },
            showJournal: { [journal] in Self.reveal(directory: journal.directory) },
            restart: Self.restart,
            quit: { NSApp.terminate(nil) }
        )
        let mainWindow = MainWindowController(models: WindowModels(
            activity: activity, pairing: pairing, permissions: permissions, settings: settings, navigation: navigation, thumbnails: thumbnails,
            policy: policy, journalDirectory: journal.directory, talk: talkBar, update: UpdateNotice(settings: settings),
            title: variant.appName, actions: actions
        ))
        self.mainWindow = mainWindow
        onboarding.next = { [settings] in mainWindow.show(.home, setup: settings.talkBar ? nil : .voice) }
        let view = ControlTowerView(
            activity: activity, pairing: pairing, permissions: permissions, thumbnails: thumbnails, title: variant.appName, actions: actions
        )
        let statusItem = StatusItemController(view: view, activity: activity, pairing: pairing, permissions: permissions, thumbnails: thumbnails)
        self.statusItem = statusItem
        hooks.showPanel = { statusItem.show() }
        hooks.showProvider = { [navigation] in navigation.provider = $0 }
        hooks.showWindow = { mainWindow.show($0, setup: $1) }
        hooks.showSetup = { onboarding.show() }
        hooks.previewMissing = { [permissions] missing in
            permissions.preview = missing ? (accessibility: false, screenRecording: true) : nil
            permissions.refresh()
        }

        activity.onEntry = { [weak self] entry in self?.showOnScreen(entry) }
        let overlay = self.overlay
        let activity = self.activity
        RealInputHooks.shared.willAct = { point, description, owner, ownerName in
            guard SettingsStore.shared.drivingPanel else { return }
            let turns = await RealInput.turns()
            await MainActor.run {
                overlay.ripple(at: point)
                overlay.showHUD(
                    agent: ownerName, detail: ActivityEntry.withoutRefs(description) + " · real input", started: Date(),
                    waitingFor: turns.holder, queue: turns.waiting,
                    pause: { activity.stop(key: owner, name: ownerName) },
                    stop: { activity.stopAll() }
                )
            }
            try? await Task.sleep(for: .milliseconds(180))
        }
        Pointing.shared.draw = { frame, note in await overlay.point(at: frame, note: note) }
        hotkey = Hotkey(.stop) { [weak self] in
            self?.activity.stopAll()
            self?.talkBar?.stop()
            self?.asking.refuseAll()
            self?.overlay.hideHUD()
            statusItem.show(activate: false)
        }

        hooks.talkRecording = { [weak self] path, seconds in
            seconds.map { self?.talkBar?.demonstrateAlways(recording: path, for: $0) ?? "" } ?? self?.talkBar?.demonstrate(recording: path) ?? ""
        }
        hooks.talk = { [weak self] in self?.talkBar?.demonstrate($0) ?? "" }

        if !permissions.allGranted {
            onboarding.show()
        } else if isOpenedByUser {
            mainWindow.show()
        }
    }

    /// Whether a person started the app, and not a command, a test or the login.
    private var isOpenedByUser: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        return !isLogin && !Self.isUnattendedChild && !CommandLine.arguments.contains(HarnessConnection.backgroundArgument)
    }

    /// Opening the app again, as from the Finder or the Dock, shows its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindowIfOpenedByUser()
        return false
    }

    /// Shows the window when the app came to the front as it was opened, which it does for a person
    /// and not for the command line, which opens it in the background.
    private func showWindowIfOpenedByUser() {
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            if NSApp.isActive { mainWindow?.show() }
        }
    }

    /// Has the actions still settling a window give back the clipboard and the front first, for 3 s
    /// at most.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard SettlingWindows.shared.isBusy else { return .terminateNow }
        Task {
            await SettlingWindows.shared.endAll(within: .seconds(3))
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        server?.stop()
    }

    private var hudTask: Task<Void, Never>?

    /// Marks the window an agent just touched; for actions, also a ripple and the driving panel.
    /// Each is left out while the user has it turned off in the settings.
    private func showOnScreen(_ entry: ActivityEntry) {
        let isOwnApp = entry.app == variant.appName
        guard !entry.failed, !isOwnApp else { return }
        let session = activity.sessions.first { $0.agentKey == entry.agentKey }
        let name = activity.label(agentKey: entry.agentKey, agentName: entry.agentName, instance: entry.instance)
        if entry.isAction {
            if settings.drivingPanel, let point = entry.screenPoint {
                overlay.ripple(at: CGPoint(x: point.x, y: point.y), in: entry.windowID)
            }
            if settings.windowOutline, let window = entry.windowID {
                overlay.mark(window: window, caption: "\(name) · \(entry.shortSummary) · step \(session?.steps ?? 1)")
            }
            if settings.drivingPanel {
                showDrivingPanel(for: entry, session: session, name: name)
            }
        } else if settings.windowOutline, settings.outlineReads, let window = entry.windowID, ["reading", "screenshot"].contains(entry.kind) {
            overlay.mark(window: window, caption: "\(name) · \(entry.shortSummary)")
        }
    }

    /// "<agent> is driving" with Pause (stop this agent) and Stop (stop everyone),
    /// shown while an agent acts and for a few seconds after.
    private func showDrivingPanel(for entry: ActivityEntry, session: AgentSession?, name: String) {
        let key = entry.agentKey
        let steps = session?.steps ?? 1
        overlay.showHUD(
            agent: name,
            detail: "\(entry.app ?? "an app") · \(steps) step\(steps == 1 ? "" : "s") · \(entry.kind)",
            started: session?.startedAt ?? entry.date,
            queue: activity.turns.waiting,
            pause: { [weak self] in
                guard let self else { return }
                let stopped = self.activity.sessions.first { $0.agentKey == key }.map(self.activity.fullName(of:)) ?? name
                self.activity.stop(key: key, name: stopped)
                self.overlay.hideHUD()
            },
            stop: { [weak self] in
                self?.activity.stopAll()
                self?.overlay.hideHUD()
            }
        )
        hudTask?.cancel()
        hudTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.overlay.hideHUD() }
        }
    }

    /// Whether this helper was started as a child process (CI) and asked to approve agents without
    /// prompting. A child helper only has the permissions of whatever started it.
    nonisolated static var isUnattendedChild: Bool {
        HarnessProduct.environmentValue("LAUNCH") == "child" && HarnessProduct.environmentValue("AUTO_APPROVE") == "1"
    }

    /// Opens the policy file in the user's editor, creating it from a template first.
    static func editPolicy(at path: String) {
        let url = URL(fileURLWithPath: path)
        if !FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Policy.template.write(to: url, atomically: true, encoding: .utf8)
        }
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Shows a folder in Finder, creating it first.
    static func reveal(directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        NSWorkspace.shared.open(URL(fileURLWithPath: directory))
    }

    /// Relaunches the helper.
    static func restart() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}
