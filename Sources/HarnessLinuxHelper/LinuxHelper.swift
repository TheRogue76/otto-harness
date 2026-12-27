import Foundation
import HarnessCore
import HarnessHelperCore
import HarnessLinux
import HarnessProtocol

/// The headless Linux helper: serves the socket, asks the user to pair agents through a desktop
/// notification, and drives desktop apps (through AT-SPI and the compositor) and Android devices.
@MainActor
final class LinuxHelper {
    /// The argument that opens the app's window, in the helper that runs already when there is one.
    nonisolated static let windowArgument = "--window"

    let variant: HarnessVariant
    let activity: ActivityCenter
    let pairing: PairingCoordinator
    let policy = PolicyStore { await AppLookup.names(for: $0) }
    let journal: Journal
    let prompt: NotificationPrompt
    let server: SocketServer
    private var tray: TrayController?
    /// The user's settings, the same as the Mac's, with the dev and the released helper's kept apart.
    let settings: HelperSettings
    /// Where the settings are kept, for what doesn't run on the main actor.
    let store: SettingsStore
    private(set) lazy var questions = Questions(card: MarkerCard(tower: tower))
    private(set) lazy var tower = Tower(helper: self)
    private(set) lazy var window = AppWindow(helper: self)
    private(set) lazy var talk = TalkBar(helper: self, executable: tower.executable)

    /// The permissions as the tray last checked them.
    var trayPermissions: [PermissionsMethod.Item] { tray?.permissions ?? [] }

    /// Asks for every missing permission, or just `item`, from the tray or the panel.
    func setUpPermissions(item: String? = nil) async {
        await tray?.setUp(item: item)
    }
    private var offered: [String: Date] = [:]

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        variant = .ofHelper(environment: environment)
        let defaults = UserDefaults(suiteName: variant.bundleIdentifier) ?? .standard
        let unattended = HarnessProduct.environmentValue("LAUNCH", in: environment) == "child" && HarnessProduct.environmentValue("AUTO_APPROVE", in: environment) == "1"
        store = SettingsStore(defaults: defaults)
        settings = HelperSettings(store: store)
        LinuxSecrets.isHiding = store.hidesPasswords
        activity = ActivityCenter(defaults: defaults)
        pairing = PairingCoordinator(store: PairingStore(defaults: defaults), approvesEveryone: unattended)
        journal = Journal(directory: HarnessPaths.journalDirectory(for: variant))
        prompt = NotificationPrompt(appName: variant.appName)
        let observer = HelperObserver(activity: activity, policy: policy, journal: journal, whereStopped: "")
        let router = Router(gate: pairing, observer: observer) { await AppLookup.pid(of: $0) }
        let processes = LinuxProcesses()
        server = SocketServer(path: HarnessPaths.socketPath(for: variant), router: router) { processes.identifyPeer($0) }
        LinuxHandlers.register(on: router, helper: self)
        let pairing = pairing
        pairing.onNewRequest = { [prompt] request in
            Task { @MainActor in
                let decision = await prompt.ask(request.caller, timeout: PairingCoordinator.approvalTimeout)
                pairing.resolve(request.id, decision)
            }
        }
        activity.onEntry = { [weak self] entry in self?.showOnScreen(entry) }
        Task { [weak self] in
            await PointingWindow.shared.connect { [weak self] in await self?.tower.pointing }
        }
        LinuxPermissions.onMissing { [weak self] item in
            Task { @MainActor in await self?.offerSetup(item) }
        }
    }

    /// Outlines the window an agent acted in, shows a ripple where it clicked or pressed and the
    /// "is driving" panel, as the Mac's helper does, under the same settings; reads and screenshots
    /// are outlined only when outlines for reads are on.
    func showOnScreen(_ entry: ActivityEntry) {
        guard !entry.failed, entry.app != variant.appName, entry.kind != DryRunStop.route else { return }
        let name = activity.label(agentKey: entry.agentKey, agentName: entry.agentName, instance: entry.instance)
        var caption: String?
        var ripple: Point?
        if entry.isAction {
            let steps = activity.sessions.first { $0.agentKey == entry.agentKey }?.steps ?? 1
            if settings.windowOutline { caption = "\(name) · \(entry.shortSummary) · step \(steps)" }
            if settings.drivingPanel { ripple = entry.screenPoint }
        } else if settings.windowOutline, settings.outlineReads, ["reading", "screenshot"].contains(entry.kind) {
            caption = "\(name) · \(entry.shortSummary)"
        }
        let overlay = tower.overlay
        if let window = entry.windowID, caption != nil || ripple != nil {
            Task { await WindowMarks.show(window, caption: caption, ripple: ripple, overlay: overlay) }
        }
        if entry.isAction, settings.drivingPanel, let session = activity.sessions.first(where: { $0.agentKey == entry.agentKey }) {
            let steps = session.steps
            let driving = TowerMarkMethod.Driving(
                id: 0, agent: name, key: entry.agentKey, detail: "\(entry.app ?? "an app") · \(steps) step\(steps == 1 ? "" : "s") · \(entry.kind)",
                runningFor: Date().timeIntervalSince(session.startedAt), queue: activity.turns.waiting, stopShortcut: nil, placed: false
            )
            Task {
                var shown = driving
                shown.stopShortcut = await LinuxShortcuts.shared.stopKeys
                await WindowMarks.drive(shown, overlay: overlay)
            }
        }
    }

    /// Does what one of the user's shortcuts asks.
    func took(_ shortcut: LinuxShortcut, _ press: LinuxShortcut.Press) {
        switch (shortcut, press) {
        case (.stop, .pressed): Task { await stopFromShortcut() }
        case (.ask, .pressed): Task { await askFromShortcut() }
        case (.ask, .released): talk.released()
        case (.ask, .lost): talk.lostKeys()
        case (.stop, .released), (.stop, .lost): break
        }
    }

    /// Moves on to the user's new session when the one the helper knew has ended.
    func followSession() async { await tray?.followSession() }

    /// Opens the bar, or closes it, and says why when it can't.
    func askFromShortcut() async {
        do {
            try await talk.pressed()
        } catch {
            await prompt.tell("\(HarnessProduct.displayName) couldn't open its bar", (error as? RPCError)?.message ?? "\(error)")
        }
    }

    /// Stops every agent, says no to what the user is being asked and takes away what they are being shown.
    func stopAll() {
        activity.stopAll()
        questions.refuse()
        Task { await PointingWindow.shared.takeAway() }
    }

    /// The user's rules, for the panel.
    var rules: TowerState.Rules {
        let ask = settings.askRules
        return TowerState.Rules(mode: ask.mode.rawValue, kinds: ask.kinds.map(\.rawValue).sorted(), dryRun: settings.dryRun, hidesPasswords: settings.hidesPasswords)
    }

    /// Changes the user's rules, as they did in the panel.
    func change(_ rules: TowerState.Rules) {
        settings.askRules = AskRules(mode: AskRules.Mode(rawValue: rules.mode) ?? settings.askRules.mode, kinds: Set(rules.kinds.compactMap(AskKind.init)))
        settings.dryRun = rules.dryRun
        settings.hidesPasswords = rules.hidesPasswords
        LinuxSecrets.isHiding = rules.hidesPasswords
    }

    /// Stops every agent when the user presses the stop shortcut, and says how to resume.
    func stopFromShortcut() async {
        stopAll()
        talk.stopRequest()
        await prompt.tell("Stopped every agent", "Run `\(variant.commandName) resume` to let them act again.")
    }

    /// Offers through a notification to set up a permission an agent needed, at most every ten
    /// minutes for each, and runs `permissions grant` when the user chooses Set up.
    func offerSetup(_ item: PermissionsMethod.Item) async {
        guard item.state == .missing else { return }
        if let last = offered[item.id], Date().timeIntervalSince(last) < 600 { return }
        offered[item.id] = Date()
        guard await prompt.offerSetup(item) else { return }
        if tower.isInstalled {
            tower.openSetup()
            return
        }
        do {
            let result = try await LinuxPermissions.run(.init(action: .grant))
            let missing = result.items.filter { $0.state == .missing }.map(\.name)
            let body = (result.notices + (missing.isEmpty ? [] : ["Still missing: \(missing.joined(separator: ", "))."])).joined(separator: " ")
            await prompt.tell(missing.isEmpty ? "\(variant.appName) is set up" : "\(variant.appName) isn't fully set up", body.isEmpty ? "Agents can use your apps now." : body)
        } catch {
            await prompt.tell("\(variant.appName) isn't set up", (error as? RPCError)?.message ?? "\(error)")
        }
    }

    func start() throws {
        ScreenImagingProvider.use(LinuxScreenImaging())
        if let activated = SocketServer.activatedSocket() {
            server.start(adopting: activated)
        } else {
            try server.start()
        }
        Task { await journal.prune() }
        let tray = TrayController(helper: self)
        self.tray = tray
        if tower.isInstalled { Task { if await DesktopPresence.check() { tower.startMarker() } } }
        talk.update()
        let asks = settings.talkBar
        let appID = variant.linuxAppID
        let appName = variant.appName
        let folder = URL(fileURLWithPath: CommandLine.arguments.first ?? "").resolvingSymlinksInPath().deletingLastPathComponent().path
        let besideHelper = "\(folder)/\(variant.commandName)"
        let command = FileManager.default.isExecutableFile(atPath: besideHelper) ? besideHelper : variant.commandName
        Task { [weak self] in
            await LinuxShortcuts.shared.configure(appID: appID, appName: appName, command: command)
            await LinuxShortcuts.shared.removeDesktopEntry()
            await LinuxShortcuts.shared.start(asks: asks) { shortcut, press in
                Task { @MainActor in self?.took(shortcut, press) }
            } onChange: {
                Task { await tray.checkPermissions() }
            }
            await tray.start()
        }
    }

    /// The session, desktop and distribution `doctor` reports.
    func linuxStatus(environment: [String: String] = ProcessInfo.processInfo.environment) -> DoctorMethod.LinuxStatus {
        DoctorMethod.LinuxStatus(
            session: environment["XDG_SESSION_TYPE"], desktop: environment["XDG_CURRENT_DESKTOP"],
            distribution: Self.distribution(), pairingPrompt: "desktop notifications"
        )
    }

    /// The distribution's pretty name from os-release, e.g. "Ubuntu 26.04.1 LTS".
    nonisolated static func distribution(osRelease path: String = "/etc/os-release") -> String? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") where line.hasPrefix("PRETTY_NAME=") {
            return String(line.dropFirst("PRETTY_NAME=".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return nil
    }
}
