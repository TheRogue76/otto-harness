import AppKit
import Foundation
import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessMac
import HarnessProtocol

/// Lets debug commands open the helper's own UI; set once the UI exists.
@MainActor
final class UIHooks {
    var showPanel: () -> Void = {}
    var showProvider: (String?) -> Void = { _ in }
    var showWindow: (WindowPage?, TalkSetupStep?) -> Void = { _, _ in }
    var talk: (String) -> String = { _ in "" }
    var talkRecording: (String, Double?) -> String = { _, _ in "" }
    var showSetup: () -> Void = {}
    var previewMissing: (Bool) -> Void = { _ in }

    func openPanel() { showPanel() }
    func openWindow(_ page: WindowPage?, setup: TalkSetupStep? = nil, provider: String? = nil) {
        showProvider(provider)
        showWindow(page, setup)
    }
    func playToTalk(_ path: String, alwaysFor seconds: Double?) -> String { talkRecording(path, seconds) }
    func demonstrateTalk(_ request: String) -> String { talk(request) }
    func openSetup(previewMissing missing: Bool = false) {
        previewMissing(missing)
        showSetup()
    }
}

/// Wires RPC methods to HarnessCore services.
enum HelperHandlers {
    static func register(
        on router: Router, pairing: PairingCoordinator, activity: ActivityCenter, overlay: OverlayController, ui: UIHooks,
        policy: PolicyStore, journalDirectory: String, asking: AskCenter
    ) {
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "unbundled"

        @Sendable func callerInfo(_ context: RequestContext) async -> CallerInfo {
            let paired = await pairing.isApproved(context.caller)
            let stopped = await activity.isStopped(context.caller)
            let instance = await activity.instanceName(for: context.caller)
            return CallerInfo(context.caller, paired: paired, stopped: stopped, instance: instance)
        }

        router.register(HelloMethod.self) { _, context in
            HelloMethod.Result(
                helperVersion: HarnessVersion.string,
                protocolVersion: HarnessVersion.protocolVersion,
                bundleIdentifier: bundleIdentifier,
                caller: await callerInfo(context)
            )
        }

        router.register(DoctorMethod.self) { _, context in
            var report = DoctorMethod.Result(
                helperVersion: HarnessVersion.string,
                protocolVersion: HarnessVersion.protocolVersion,
                bundleIdentifier: bundleIdentifier,
                bundlePath: Bundle.main.bundlePath,
                helperPID: getpid(),
                macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                permissions: .init(
                    accessibility: Permissions.accessibility,
                    screenRecording: Permissions.screenRecording
                ),
                secureInputEnabled: Permissions.secureInputEnabled,
                caller: await callerInfo(context),
                policy: policy.status,
                journalDirectory: journalDirectory,
                deviceHub: await MainActor.run { SimulatorScreens.deviceHubVersion() },
                settings: SettingsStore.shared.summary
            )
            report.screenLocked = ScreenLock.isLocked ? true : nil
            report.clipboardAccess = await MainActor.run { Clipboard.access() }
            if context.connection.restrictions.backgroundOnly == true { report.policy?.backgroundOnly = true }
            return report
        }

        router.register(StopMethod.self) { params, context in
            let variant = HarnessVariant(bundleIdentifier: bundleIdentifier) ?? .release
            if params.resume {
                try AgentClassifier.checkResume(caller: context.caller, command: variant.commandName)
                await activity.resumeAll()
                return StopMethod.Result(performed: "Agents can act again.")
            }
            await activity.stopAll()
            return StopMethod.Result(performed: "Stopped every agent. Resume them from the menu bar, or run `\(variant.commandName) resume`.")
        }

        router.register(PermissionsMethod.self) { params, context in
            let variant = HarnessVariant(bundleIdentifier: bundleIdentifier) ?? .release
            try AgentClassifier.checkPermissionsChange(params.action, caller: context.caller, command: variant.commandName)
            return try await MacPermissions.run(params, bundleIdentifier: bundleIdentifier, appName: variant.appName)
        }

        router.register(RestrictMethod.self) { params, context in
            RestrictMethod.Result(restrictions: context.connection.restrict(params))
        }

        router.register(AppsMethod.self) { params, context in
            AppsMethod.Result(apps: PolicyEnforcer.visible(
                await AppsService.runningApps(includeBackground: params.includeBackground), store: policy,
                restrictions: context.connection.restrictions
            ))
        }

        router.register(WindowsMethod.self) { params, context in
            let apps: [AppRef]
            @Sendable func claimed(_ window: WindowInfo) async -> WindowInfo {
                var window = window
                window.claimedBy = await WindowClaims.shared.holder(of: WindowClaims.key(for: window), besides: context.caller.instanceKey)?.ownerName
                return window
            }
            if let query = params.app, Target.androidDevice(in: query) != nil {
                return WindowsMethod.Result(windows: [await claimed(try await AndroidService.window(query))])
            }
            if let query = params.app, Target.simulatorDevice(in: query) != nil {
                return WindowsMethod.Result(windows: [await claimed(try await TargetResolver.resolve(Target(app: query)).window.info)])
            }
            if let query = params.app {
                apps = [try await MainActor.run { try AppResolver.resolve(query) }]
            } else {
                apps = PolicyEnforcer.visible(
                    await AppsService.runningApps(includeBackground: false), store: policy, restrictions: context.connection.restrictions
                ).map {
                    AppRef(name: $0.name, bundleIdentifier: $0.bundleIdentifier, pid: $0.pid)
                }
            }
            var windows: [WindowInfo] = []
            for app in apps {
                let listed = ((try? WindowService.windows(of: app)) ?? []).map(\.info)
                windows += listed + WindowService.onOtherSpaces(of: app, besides: Set(listed.map(\.id)))
            }
            var listed: [WindowInfo] = []
            for window in windows {
                listed.append(await claimed(window))
            }
            return WindowsMethod.Result(windows: listed)
        }

        router.register(SnapshotMethod.self) { params, _ in try await Snapshotter.snapshot(params) }
        router.register(FindMethod.self) { params, _ in try await Snapshotter.find(params) }
        router.register(ReadMethod.self) { params, _ in try await ReadService.read(params) }
        router.register(TabsMethod.self) { params, _ in try await TabsService.tabs(params) }
        router.register(ScreenshotMethod.self) { params, _ in try await ScreenshotService.capture(params) }
        @Sendable func actionContext(_ request: RequestContext) -> ActionContext {
            let caller = request.caller
            let name = caller.folder.map { "\(caller.displayName) · \($0)" } ?? caller.displayName
            let backgroundOnly = PolicyEnforcer.isBackgroundOnly(store: policy, restrictions: request.connection.restrictions)
            var acting = ActionContext(owner: caller.instanceKey, ownerName: name, backgroundOnly: backgroundOnly) { await activity.isStopped(caller) }
            acting.unsettled = request.unsettled
            acting.isDryRun = SettingsStore.shared.dryRun || request.connection.restrictions.dryRun == true
            acting.asking = { await asking.ask(before: $0, for: name, isPerson: caller.isPerson) }
            return acting
        }
        @Sendable func appName(_ said: String) -> String {
            let running = pid_t(said).flatMap(NSRunningApplication.init(processIdentifier:))?.localizedName
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: said)?.deletingPathExtension().lastPathComponent
            return running ?? installed ?? URL(filePath: said).deletingPathExtension().lastPathComponent
        }
        @Sendable func askToo(_ question: String, in app: String?, context: ActionContext) async throws {
            try await context.ask(before: AskedStep(.other(question), app: AppRef(name: app ?? "", bundleIdentifier: nil, pid: 0)))
        }
        router.register(ActMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                let done = acting
                return try await DryRunStop.result { try await Aftermath.of { try await ActionService.act(params, context: done) } }
            }
        }
        router.register(NavigateMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                let done = acting
                return try await DryRunStop.result {
                    try await askToo("Go to \(params.url)?", in: params.target.app, context: done)
                    return try await Aftermath.of { try await BrowserNavigation.navigate(params, context: done) }
                }
            }
        }
        router.register(CloseTabMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                let done = acting
                return try await DryRunStop.result {
                    try await askToo("Close the tab “\(params.tab)”?", in: params.target.app, context: done)
                    return try await Aftermath.of { try await TabClosing.close(params, context: done) }
                }
            }
        }
        router.register(CollectMethod.self) { params, context in try await CollectService.collect(params, context: actionContext(context)) }
        router.register(ClipboardMethod.self) { _, _ in try await MainActor.run { try Clipboard.read() } }
        router.register(PointerMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                let done = acting
                return try await DryRunStop.result { try await Aftermath.of { try await PointerService.pointer(params, context: done) } }
            }
        }
        router.register(MenuMethod.self) { params, context in try await MenuService.menu(params, context: actionContext(context)) }
        router.register(MenuSelectMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                let done = acting
                return try await DryRunStop.result { try await Aftermath.of { try await AppControl.menuSelect(params, context: done) } }
            }
        }
        router.register(RecordStartMethod.self) { params, context in
            try await RecordingService.shared.start(params, owner: context.caller.instanceKey)
        }
        router.register(RecordStopMethod.self) { params, context in
            RecordStopMethod.Result(recordings: try await RecordingService.shared.stop(id: params.id, owner: context.caller.instanceKey))
        }
        router.register(WindowActionMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                let done = acting
                return try await DryRunStop.result {
                    if params.action == .close || done.isDryRun {
                        let what = params.action == .close ? "Close" : params.action.rawValue.capitalized
                        try await askToo("\(what) the window of \(appName(params.target.app))?", in: params.target.app, context: done)
                    }
                    return try await AppControl.window(params, context: done)
                }
            }
        }
        router.register(LaunchMethod.self) { params, context in
            let restrictions = context.connection.restrictions
            try await DryRunStop.refusal { try await askToo("Open \(appName(params.app))?", in: params.app, context: actionContext(context)) }
            let launched = try await AppControl.launch(params, context: actionContext(context)) {
                await PolicyEnforcer.refusalToAct(in: params.app, store: policy, restrictions: restrictions)
            }
            AppControl.settle(launched, by: params, owner: context.caller.instanceKey)
            return launched
        }
        router.register(QuitMethod.self) { params, context in
            let app = AppRef(name: appName(params.app), bundleIdentifier: nil, pid: 0)
            let context = actionContext(context)
            try await DryRunStop.refusal { try await context.ask(before: AskedStep(params.force ? .quitForced : .other("Quit \(app.name)?"), app: app)) }
            return try await AppControl.quit(params)
        }
        router.register(WaitMethod.self) { params, _ in try await AppControl.wait(params) }
        router.register(SimulatorMethod.self) { params, context in
            if params.action != .list {
                try await DryRunStop.refusal { try await askToo("Do “\(params.action.rawValue)” on a simulator?", in: "Simulator", context: actionContext(context)) }
            }
            return try await SimulatorService.run(params, context: actionContext(context))
        }
        router.register(AndroidMethod.self) { params, context in
            if params.action != .list {
                try await DryRunStop.refusal { try await askToo("Do “\(params.action.rawValue)” on an Android device?", in: "Android", context: actionContext(context)) }
            }
            return try await AndroidControl.run(params, context: actionContext(context))
        }

        router.register(SpikeMethod.self) { params, context in
            switch params.name {
            case "overlay-demo":
                return SpikeMethod.Result(report: try await overlayDemo(params.arguments, overlay: overlay, activity: activity))
            case "appearance":
                return SpikeMethod.Result(report: await setAppearance(params.arguments.first))
            case "claim-demo":
                guard let id = params.arguments.first.flatMap(UInt32.init) else {
                    throw RPCError(code: RPCErrorCode.invalidParams, message: "usage: claim-demo <window ID>")
                }
                try await WindowClaims.shared.claim(
                    WindowClaims.key(window: id), place: "window \(id)", owner: "Demo Agent|DEMO123456|preview#1",
                    ownerName: "Demo Agent · demo-project"
                )
                return SpikeMethod.Result(report: "a made-up Demo Agent session is working in window \(id); its claim lapses in \(Int(WindowClaims.lifetime)) s")
            case "turn-demo":
                return SpikeMethod.Result(report: await RealInput.turnDemo())
            case "session-demo":
                return SpikeMethod.Result(report: await sessionDemo(for: context.caller, activity: activity))
            case "pairing-demo":
                await pairingDemo(pairing: pairing)
                return SpikeMethod.Result(report: "showing a pairing request from a made-up agent; nothing you choose is kept")
            case "press-stop-hotkey":
                RealInput.postCombo(keyCode: 47, flags: [.maskControl, .maskAlternate, .maskCommand], source: CGEventSource(stateID: .hidSystemState))
                return SpikeMethod.Result(report: "posted ⌃⌥⌘.")
            case "stop-all":
                await activity.stopAll()
                return SpikeMethod.Result(report: "stopped all agents; resume from the menu bar panel")
            case "panel":
                await ui.openPanel()
                return SpikeMethod.Result(report: "opened the menu bar panel")
            case "settings":
                await ui.openWindow(.settings)
                return SpikeMethod.Result(report: "opened the window's settings")
            case "window":
                let page = params.arguments.first.flatMap(WindowPage.init) ?? .home
                await ui.openWindow(page)
                return SpikeMethod.Result(report: "opened the window at \(page.title)")
            case "talk-setup":
                let step = params.arguments.first.flatMap(Int.init).flatMap { TalkSetupStep(rawValue: $0 - 1) } ?? .voice
                await ui.openWindow(nil, setup: step, provider: params.arguments.dropFirst().first)
                return SpikeMethod.Result(report: "opened the setup for talking at \(step.title)")
            case "ask-demo":
                let mode = params.arguments.first.flatMap(AskRules.Mode.init) ?? .chosen
                await asking.demonstrate(mode)
                return SpikeMethod.Result(report: "asking before \(mode == .chosen ? "steps that send, delete, pay or sign in" : "every step") for 20 s, each answered no after 3 s")
            case "talk-demo":
                return SpikeMethod.Result(report: await ui.demonstrateTalk(params.arguments.joined(separator: " ")))
            case "talk-apps":
                let said = params.arguments.joined(separator: " ")
                return SpikeMethod.Result(report: KnownApp.matching(said, in: await InstalledApps.shared.known()).map { "\($0.name) (\($0.id))" }.joined(separator: "\n"))
            case "talk-recording":
                return SpikeMethod.Result(report: await ui.playToTalk(params.arguments.first ?? "", alwaysFor: params.arguments.dropFirst().first.flatMap(Double.init)))
            case "hold-control":
                let seconds = min(params.arguments.first.flatMap(Double.init) ?? 3, 10)
                RealInput.holdControl(for: seconds)
                return SpikeMethod.Result(report: "Control is down for \(seconds) s")
            case "speech-files":
                switch params.arguments.first {
                case "get": await SpeechFiles.shared.get()
                case "remove": await SpeechFiles.shared.remove()
                default: break
                }
                return SpikeMethod.Result(report: await "\(SpeechFiles.shared.standing)")
            case "speech-pauses":
                let seconds = params.arguments.last.flatMap(Double.init) ?? 10
                return SpikeMethod.Result(report: await SpeechInput.pauses(in: URL(fileURLWithPath: params.arguments.first ?? ""), for: seconds))
            case "speech-trial":
                let given = params.arguments
                let file = given.dropFirst().first.map { URL(fileURLWithPath: $0) }
                let source: SpeechInput.Source = switch (given.first, file) {
                case ("file", let file?): .file(file)
                case ("cut", let file?): .cut(file, after: given.dropFirst(2).first.flatMap(Double.init) ?? 1)
                default: .nothing
                }
                return SpikeMethod.Result(report: await SpeechInput.trial(source, for: given.last.flatMap(Double.init) ?? 2))
            case "paired-demo":
                await pairing.addDemoPairing()
                return SpikeMethod.Result(report: "paired a made-up Demo Agent; revoke it from the panel's settings")
            case "setup":
                await ui.openSetup(previewMissing: params.arguments.first == "missing")
                return SpikeMethod.Result(report: "opened the setup window")
            default:
                return SpikeMethod.Result(
                    report: try await Spikes.run(params.name, arguments: params.arguments, caller: context.caller)
                )
            }
        }
    }

    /// Shows every overlay piece around an app's window, for checking the design.
    @MainActor
    private static func overlayDemo(_ arguments: [String], overlay: OverlayController, activity: ActivityCenter) throws -> String {
        guard let query = arguments.first else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "usage: overlay-demo <app or window ID>")
        }
        if let id = UInt32(query) {
            overlay.mark(window: id, caption: "Demo · press “Save” · step 14", duration: 6)
            let shown = OnScreenWindow.current(of: id, ignoring: getpid()) != nil
            return "marking window \(id) for 6 seconds; it's \(shown ? "on the screen" : "not on the screen, so nothing shows")"
        }
        let app = try AppResolver.resolve(query)
        let window = try WindowService.resolve(Target(app: query), app: app)
        let frame = window.info.frame
        overlay.mark(window: window.info.id, caption: "Demo · press “Save” · step 14", duration: 6)
        overlay.ripple(at: CGPoint(x: frame.x + frame.width * 0.75, y: frame.y + frame.height * 0.8), in: window.info.id)
        overlay.showHUD(
            agent: "Demo", detail: "\(app.name) · 14 steps · real input off", started: Date().addingTimeInterval(-134),
            pause: {}, stop: { [weak overlay] in overlay?.hideHUD() }
        )
        Task { @MainActor [weak overlay] in
            try? await Task.sleep(for: .seconds(6))
            overlay?.hideHUD()
        }
        return "showing the overlay around \(app.name) window \(window.info.id) for 6 seconds"
    }

    /// Adds a made-up second session of the caller's agent to the panel, working in another
    /// folder, so sessions told apart can be reviewed; it goes away when it goes quiet.
    @MainActor
    private static func sessionDemo(for caller: CallerIdentity, activity: ActivityCenter) -> String {
        let demo = CallerIdentity(
            displayName: caller.displayName, key: caller.key, chain: [], agentPID: 1, workingDirectory: "/tmp/demo-project"
        )
        let instance = activity.instanceName(for: demo)
        for summary in ["read TextEdit · 24 elements", "pressed button “Save”"] {
            activity.record(ActivityEntry(
                date: Date(), agentKey: demo.instanceKey, agentName: demo.displayName, method: ActMethod.name,
                summary: summary, kind: "AX", app: "TextEdit", instance: instance
            ))
        }
        return "added a made-up \(caller.displayName) session in “\(instance)” to the panel; it goes away after two quiet minutes"
    }

    /// Queues a pairing request from a fictional agent so the card can be reviewed.
    /// Whatever the user picks is undone right away.
    @MainActor
    private static func pairingDemo(pairing: PairingCoordinator) {
        let chain = [
            ProcessSnapshot(pid: 1, parentPID: 2, path: "/usr/local/bin/\(HarnessProduct.commandName)", arguments: [HarnessProduct.commandName, "apps"]),
            ProcessSnapshot(pid: 2, parentPID: 3, path: "/bin/zsh", arguments: ["zsh"], signingIdentifier: "com.apple.zsh", signer: "Apple"),
            ProcessSnapshot(pid: 3, parentPID: 4, path: "/opt/demo/bin/demo-agent", arguments: ["demo-agent"],
                            signingIdentifier: "com.example.demo-agent", teamIdentifier: "DEMO123456", signer: "Example Agents Inc."),
            ProcessSnapshot(pid: 4, parentPID: 1, path: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal",
                            arguments: ["Terminal"], signingIdentifier: "com.apple.Terminal", signer: "Apple"),
        ]
        let caller = CallerIdentity(displayName: "Demo Agent", key: PairingCoordinator.demoKey, chain: chain, agentPID: 3)
        Task { @MainActor in
            _ = await pairing.requestApproval(for: caller)
            pairing.revoke(key: caller.key)
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(15))
            if let request = pairing.pending.first(where: { $0.caller.instanceKey == caller.instanceKey }) {
                pairing.resolve(request.id, .deny)
            }
        }
    }

    /// Forces light or dark for the helper's own UI (not the system), for checking both themes.
    @MainActor
    private static func setAppearance(_ name: String?) -> String {
        switch name {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
        return "helper appearance: \(name ?? "system")"
    }
}
