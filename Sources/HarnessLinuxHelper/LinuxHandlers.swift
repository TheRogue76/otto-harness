import Foundation
import Glibc
import HarnessCore
import HarnessHelperCore
import HarnessLinux
import HarnessProtocol

/// Wires RPC methods to what the Linux helper can do: desktop apps through AT-SPI and the
/// compositor, Android targets, pairing and diagnostics. What needs macOS says so.
@MainActor
enum LinuxHandlers {
    static func register(on router: Router, helper: LinuxHelper) {
        let pairing = helper.pairing
        let activity = helper.activity
        let policy = helper.policy
        let journalDirectory = helper.journal.directory
        let bundleIdentifier = helper.variant.bundleIdentifier
        let executable = CommandLine.arguments.first ?? HarnessProduct.helperName
        let commandName = helper.variant.commandName
        let agentSteps = helper.talk.agentSteps
        let store = helper.store

        @Sendable func callerInfo(_ context: RequestContext) async -> CallerInfo {
            let paired = await pairing.isApproved(context.caller)
            let stopped = await activity.isStopped(context.caller)
            let instance = await activity.instanceName(for: context.caller)
            return CallerInfo(context.caller, paired: paired, stopped: stopped, instance: instance)
        }

        @Sendable func actionContext(_ request: RequestContext) -> ActionContext {
            let caller = request.caller
            if !caller.isPerson { agentSteps.note() }
            let name = caller.folder.map { "\(caller.displayName) · \($0)" } ?? caller.displayName
            let backgroundOnly = PolicyEnforcer.isBackgroundOnly(store: policy, restrictions: request.connection.restrictions)
            var acting = ActionContext(owner: caller.instanceKey, ownerName: name, backgroundOnly: backgroundOnly) { await activity.isStopped(caller) }
            acting.unsettled = request.unsettled
            acting.isDryRun = isDryRun(request)
            let asking = caller.chain.first?.pid
            acting.asking = { step in
                guard store.askRules.asks(about: step) else { return .yes }
                return await helper.questions.ask(before: step, for: name, isPerson: caller.isPerson) { asking.map { kill($0, 0) == 0 || errno == EPERM } ?? true }
            }
            return acting
        }

        @Sendable func isDryRun(_ request: RequestContext) -> Bool { store.dryRun || request.connection.restrictions.dryRun == true }

        @Sendable func looking<T>(_ request: RequestContext, _ look: () async throws -> T) async throws -> T {
            try await LinuxDryRun.$isOn.withValue(isDryRun(request)) { try await look() }
        }

        @Sendable func acting<T>(_ request: RequestContext, early: EarlyReply? = nil, _ action: (ActionContext) async throws -> T) async throws -> T {
            var context = actionContext(request)
            context.early = early
            let ready = context
            return try await LinuxDryRun.$isOn.withValue(ready.isDryRun) {
                try await AndroidService.$keepsStill.withValue(ready.isDryRun) { try await LinuxAsking.freshly(ready, action) }
            }
        }

        @Sendable func changing(_ request: RequestContext, _ action: @escaping @Sendable (ActionContext) async throws -> ActionResult) async throws -> ActionResult {
            try await EarlyReply.run(context: request) { early in
                try await DryRunStop.result { try await acting(request, early: early, action) }
            }
        }

        router.register(HelloMethod.self) { _, context in
            HelloMethod.Result(
                helperVersion: HarnessVersion.string, protocolVersion: HarnessVersion.protocolVersion,
                bundleIdentifier: bundleIdentifier, caller: await callerInfo(context)
            )
        }

        router.register(DoctorMethod.self) { _, context in
            var report = DoctorMethod.Result(
                helperVersion: HarnessVersion.string, protocolVersion: HarnessVersion.protocolVersion,
                bundleIdentifier: bundleIdentifier, bundlePath: executable, helperPID: getpid(),
                macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                permissions: .init(accessibility: false, screenRecording: false), secureInputEnabled: false,
                caller: await callerInfo(context), policy: policy.status, journalDirectory: journalDirectory
            )
            let permissions = await LinuxPermissions.status()
            report.linux = await helper.linuxStatus()
            report.linux?.permissions = permissions
            if await !DesktopNotifications.available() { report.linux?.pairingPrompt = nil }
            if await LinuxSession.isLocked() { report.screenLocked = true }
            if context.connection.restrictions.backgroundOnly == true { report.policy?.backgroundOnly = true }
            return report
        }

        router.register(PermissionsMethod.self) { params, context in
            try AgentClassifier.checkPermissionsChange(params.action, caller: context.caller, command: commandName)
            if params.action == .grant, AgentClassifier.isAgent(context.caller) { try await LinuxPermissions.checkStopKeysStay(params.item, command: commandName) }
            return try await looking(context) { try await LinuxPermissions.run(params) }
        }

        router.register(StopMethod.self) { params, context in
            if params.resume {
                try AgentClassifier.checkResume(caller: context.caller, command: commandName)
                await activity.resumeAll()
                return StopMethod.Result(performed: "Agents can act again.")
            }
            await helper.stopAll()
            return StopMethod.Result(performed: "Stopped every agent. Run `\(commandName) resume` to let them act again.")
        }

        router.register(TowerStateMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            let shortcut = await LinuxShortcuts.shared.stopKeys
            let talk = await helper.talk.state()
            return await helper.tower.state(shortcut: shortcut, talk: talk)
        }
        router.register(TowerMarkMethod.self) { params, context in
            try await helper.tower.next(params, caller: context.caller)
        }
        router.register(TowerActionMethod.self) { params, context in
            try await helper.tower.act(params, caller: context.caller)
            return TowerActionMethod.Result()
        }
        router.register(TowerAnswerMethod.self) { params, context in
            try await helper.tower.checkMarker(params.token, caller: context.caller)
            await helper.questions.take(params.id, isYes: params.isYes)
            return TowerAnswerMethod.Result()
        }
        router.register(TowerPointedMethod.self) { params, context in
            try await helper.tower.checkMarker(params.token, caller: context.caller)
            await PointingWindow.shared.took(params)
            return TowerPointedMethod.Result()
        }
        router.register(TowerRulesMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            await helper.change(params.rules)
            return TowerRulesMethod.Result()
        }

        router.register(TowerWindowMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            let shortcut = await LinuxShortcuts.shared.stopKeys
            let talk = await helper.talk.state(withKeys: true)
            return await helper.window.state(helper.tower.state(shortcut: shortcut, talk: talk))
        }
        router.register(TowerOnScreenMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            await helper.window.change(params.onScreen)
            return TowerOnScreenMethod.Result()
        }
        router.register(TowerModelsMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            return await helper.talk.models(params)
        }
        router.register(TowerOpenMethod.self) { _, context in
            try AgentClassifier.checkOpensWindow(caller: context.caller)
            try OwnUI.refuseWindowAfterShellStep()
            await helper.window.open()
            return TowerOpenMethod.Result()
        }

        router.register(TowerTalkMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            return TowerTalkMethod.Result(problem: await helper.talk.change(params))
        }
        router.register(TowerPracticeMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            return TowerPracticeMethod.Result(key: await helper.talk.practise(isOver: params.isOver))
        }
        router.register(TowerBarJoinMethod.self) { params, context in
            try await helper.talk.join(params, context: context)
            return TowerBarJoinMethod.Result()
        }
        router.register(TowerBarTicketMethod.self) { _, context in TowerBarTicketMethod.Result(ticket: try await helper.talk.ticket(context: context)) }
        router.register(TowerBarMethod.self) { _, context in try await helper.talk.next(context: context) }
        router.register(TowerBarSayMethod.self) { params, context in
            TowerBarSayMethod.Result(isGuarded: try await helper.talk.say(params, context: context))
        }
        router.register(TalkOpenMethod.self) { params, context in
            try AgentClassifier.checkOpensTalkBar(caller: context.caller)
            if params.key != .released { await helper.followSession() }
            switch params.key {
            case nil: try await helper.talk.toggle()
            case .pressed: try await helper.talk.pressed(at: params.at)
            case .released: await helper.talk.released(at: params.at)
            }
            return TalkOpenMethod.Result()
        }

        router.register(RestrictMethod.self) { params, context in
            RestrictMethod.Result(restrictions: context.connection.restrict(params))
        }

        router.register(AndroidMethod.self) { params, context in
            let acting = actionContext(context)
            if params.action != .list {
                let step = AskedStep(.other("Do “\(params.action.rawValue)” on an Android device?"), app: AppRef(name: "Android", bundleIdentifier: nil, pid: 0))
                try await DryRunStop.refusal { try await acting.ask(before: step) }
            }
            return try await AndroidControl.run(params, context: acting)
        }
        router.register(AppsMethod.self) { params, context in try await looking(context) { try await LinuxDesktop.apps(params) } }
        router.register(WindowsMethod.self) { params, context in
            if let query = params.app, Target.androidDevice(in: query) != nil {
                return WindowsMethod.Result(windows: [try await AndroidService.window(query)])
            }
            return try await looking(context) { try await LinuxDesktop.windows(params) }
        }
        router.register(SnapshotMethod.self) { params, context in
            if params.target.androidDevice != nil { return try await AndroidService.snapshot(params) }
            return try await looking(context) { try await LinuxDesktop.snapshot(params) }
        }
        router.register(FindMethod.self) { params, context in
            if params.target.androidDevice != nil { return try await AndroidService.find(params) }
            return try await looking(context) { try await LinuxDesktop.find(params) }
        }
        router.register(ReadMethod.self) { params, context in
            if params.target.androidDevice != nil { return try await AndroidService.read(params) }
            return try await looking(context) { try await LinuxDesktop.read(params) }
        }
        router.register(TabsMethod.self) { params, context in try await looking(context) { try await LinuxDesktop.tabs(params) } }
        router.register(NavigateMethod.self) { params, context in try await changing(context) { try await LinuxDesktop.navigate(params, context: $0) } }
        router.register(CloseTabMethod.self) { params, _ in throw CloseTabMethod.unsupported(params.tab, key: "ctrl") }
        router.register(ScreenshotMethod.self) { params, context in
            if params.target.androidDevice != nil { return try await AndroidService.screenshot(params) }
            return try await looking(context) { try await LinuxDesktop.screenshot(params) }
        }
        router.register(ActMethod.self) { params, context in
            if params.target.androidDevice != nil {
                return try await DryRunStop.result { try await acting(context) { try await AndroidService.act(params, context: $0) } }
            }
            return try await changing(context) { try await LinuxDesktop.act(params, context: $0) }
        }
        router.register(CollectMethod.self) { params, context in
            try await DryRunStop.refusal {
                try await acting(context) { acting in
                    if params.target.androidDevice == nil { return try await LinuxDesktop.collect(params, context: acting) }
                    try CollectService.check(params)
                    if acting.isDryRun {
                        try await acting.ask(before: AskedStep(.other("Scroll through a list on an Android device?"), app: AppRef(name: "Android", bundleIdentifier: nil, pid: 0)))
                    }
                    return try await AndroidService.collect(params, context: acting)
                }
            }
        }
        router.register(PointerMethod.self) { params, context in
            if params.target.androidDevice != nil {
                return try await DryRunStop.result { try await acting(context) { try await AndroidService.pointer(params, context: $0) } }
            }
            return try await changing(context) { try await LinuxDesktop.pointer(params, context: $0) }
        }
        router.register(WaitMethod.self) { params, context in
            if params.target.androidDevice != nil { return try await AndroidService.wait(params) }
            return try await looking(context) { try await LinuxDesktop.wait(params) }
        }

        router.register(MenuMethod.self) { params, context in
            try await DryRunStop.refusal { try await acting(context) { try await LinuxDesktop.menu(params, context: $0) } }
        }
        router.register(MenuSelectMethod.self) { params, context in try await changing(context) { try await LinuxDesktop.menuSelect(params, context: $0) } }
        router.register(WindowActionMethod.self) { params, context in
            if params.target.androidDevice != nil {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "An Android device has one screen and no windows to arrange; window is for desktop apps.")
            }
            return try await changing(context) { try await LinuxDesktop.window(params, context: $0) }
        }
        router.register(LaunchMethod.self) { params, context in
            let restrictions = context.connection.restrictions
            return try await DryRunStop.refusal {
                try await acting(context) { acting in
                    try await LinuxApps.launch(params, context: acting) {
                        await PolicyEnforcer.refusalToAct(in: params.app, store: policy, restrictions: restrictions)
                    }
                }
            }
        }
        router.register(QuitMethod.self) { params, context in
            try await DryRunStop.refusal { try await acting(context) { try await LinuxApps.quit(params, context: $0) } }
        }
        router.register(ClipboardMethod.self) { _, context in try await looking(context) { try await LinuxClipboard.shared.read() } }
        router.register(RecordStartMethod.self) { params, context in
            let acting = actionContext(context)
            if acting.isDryRun {
                try await DryRunStop.refusal { try await LinuxDryRun.$isOn.withValue(true) { try await acting.ask(before: LinuxRecording.asked(params)) } }
            }
            return try await LinuxRecording.shared.start(params, owner: context.caller.instanceKey)
        }
        router.register(RecordStopMethod.self) { params, context in
            RecordStopMethod.Result(recordings: try await LinuxRecording.shared.stop(id: params.id, owner: context.caller.instanceKey))
        }
        router.register(SimulatorMethod.self) { _, _ in
            throw RPCError(code: RPCErrorCode.failed, message: "iOS Simulators need macOS.")
        }
    }
}
