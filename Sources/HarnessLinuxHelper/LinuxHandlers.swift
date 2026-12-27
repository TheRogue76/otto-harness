import Foundation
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
        let status = helper.linuxStatus()
        let commandName = helper.variant.commandName
        let agentSteps = helper.talk.agentSteps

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
            return acting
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
            report.linux = status
            if await !DesktopNotifications.available() { report.linux?.pairingPrompt = nil }
            report.linux?.permissions = await LinuxPermissions.status()
            if await LinuxSession.isLocked() { report.screenLocked = true }
            if context.connection.restrictions.backgroundOnly == true { report.policy?.backgroundOnly = true }
            return report
        }

        router.register(PermissionsMethod.self) { params, context in
            try AgentClassifier.checkPermissionsChange(params.action, caller: context.caller, command: commandName)
            if params.action == .grant, AgentClassifier.isAgent(context.caller) { try await LinuxPermissions.checkStopKeysStay(params.item, command: commandName) }
            return try await LinuxPermissions.run(params)
        }

        router.register(StopMethod.self) { params, context in
            if params.resume {
                try AgentClassifier.checkResume(caller: context.caller, command: commandName)
                await activity.resumeAll()
                return StopMethod.Result(performed: "Agents can act again.")
            }
            await activity.stopAll()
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
            try AgentClassifier.checkOpensTalkBar(caller: context.caller)
            await helper.window.open()
            return TowerOpenMethod.Result()
        }

        router.register(TowerTalkMethod.self) { params, context in
            try await helper.tower.check(params.token, caller: context.caller)
            return TowerTalkMethod.Result(problem: await helper.talk.change(params))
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
        router.register(TalkOpenMethod.self) { _, context in
            try AgentClassifier.checkOpensTalkBar(caller: context.caller)
            try await helper.talk.toggle()
            return TalkOpenMethod.Result()
        }

        router.register(RestrictMethod.self) { params, context in
            var params = params
            params.dryRun = nil
            return RestrictMethod.Result(restrictions: context.connection.restrict(params))
        }

        router.register(AndroidMethod.self) { params, context in try await AndroidControl.run(params, context: actionContext(context)) }
        router.register(AppsMethod.self) { params, _ in try await LinuxDesktop.apps(params) }
        router.register(WindowsMethod.self) { params, _ in
            if let query = params.app, Target.androidDevice(in: query) != nil {
                return WindowsMethod.Result(windows: [try await AndroidService.window(query)])
            }
            return try await LinuxDesktop.windows(params)
        }
        router.register(SnapshotMethod.self) { params, _ in
            if params.target.androidDevice != nil { return try await AndroidService.snapshot(params) }
            return try await LinuxDesktop.snapshot(params)
        }
        router.register(FindMethod.self) { params, _ in
            if params.target.androidDevice != nil { return try await AndroidService.find(params) }
            return try await LinuxDesktop.find(params)
        }
        router.register(ReadMethod.self) { params, _ in
            if params.target.androidDevice != nil { return try await AndroidService.read(params) }
            return try await LinuxDesktop.read(params)
        }
        router.register(TabsMethod.self) { params, _ in try await LinuxDesktop.tabs(params) }
        router.register(NavigateMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                return try await LinuxDesktop.navigate(params, context: acting)
            }
        }
        router.register(CloseTabMethod.self) { params, _ in throw CloseTabMethod.unsupported(params.tab, key: "ctrl") }
        router.register(ScreenshotMethod.self) { params, _ in
            if params.target.androidDevice != nil { return try await AndroidService.screenshot(params) }
            return try await LinuxDesktop.screenshot(params)
        }
        router.register(ActMethod.self) { params, context in
            if params.target.androidDevice != nil { return try await AndroidService.act(params, context: actionContext(context)) }
            return try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                return try await LinuxDesktop.act(params, context: acting)
            }
        }
        router.register(CollectMethod.self) { params, context in
            if params.target.androidDevice == nil { return try await LinuxDesktop.collect(params, context: actionContext(context)) }
            try CollectService.check(params)
            return try await AndroidService.collect(params, context: actionContext(context))
        }
        router.register(PointerMethod.self) { params, context in
            if params.target.androidDevice != nil { return try await AndroidService.pointer(params, context: actionContext(context)) }
            return try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                return try await LinuxDesktop.pointer(params, context: acting)
            }
        }
        router.register(WaitMethod.self) { params, _ in
            if params.target.androidDevice != nil { return try await AndroidService.wait(params) }
            return try await LinuxDesktop.wait(params)
        }

        router.register(MenuMethod.self) { params, _ in try await LinuxDesktop.menu(params) }
        router.register(MenuSelectMethod.self) { params, context in
            try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                return try await LinuxDesktop.menuSelect(params, context: acting)
            }
        }
        router.register(WindowActionMethod.self) { params, context in
            if params.target.androidDevice != nil {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "An Android device has one screen and no windows to arrange; window is for desktop apps.")
            }
            return try await EarlyReply.run(context: context) { early in
                var acting = actionContext(context)
                acting.early = early
                return try await LinuxDesktop.window(params, context: acting)
            }
        }
        router.register(LaunchMethod.self) { params, context in
            let restrictions = context.connection.restrictions
            return try await LinuxApps.launch(params, context: actionContext(context)) {
                await PolicyEnforcer.refusalToAct(in: params.app, store: policy, restrictions: restrictions)
            }
        }
        router.register(QuitMethod.self) { params, _ in try await LinuxApps.quit(params) }
        router.register(ClipboardMethod.self) { _, _ in try await LinuxClipboard.shared.read() }
        router.register(RecordStartMethod.self) { params, context in
            try await LinuxRecording.shared.start(params, owner: context.caller.instanceKey)
        }
        router.register(RecordStopMethod.self) { params, context in
            RecordStopMethod.Result(recordings: try await LinuxRecording.shared.stop(id: params.id, owner: context.caller.instanceKey))
        }
        router.register(SimulatorMethod.self) { _, _ in
            throw RPCError(code: RPCErrorCode.failed, message: "iOS Simulators need macOS.")
        }
    }
}
