import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Menus, windows and app lifecycle.
public enum AppControl {
    /// Chooses a menu item, or one from a menu bar extra, as one turn with the mouse and keyboard.
    /// Without `looking`, for Otto's own use of Device Hub's menus, it returns once the item is
    /// chosen, without reading what that changed.
    public static func menuSelect(
        _ params: MenuSelectMethod.Params, context: ActionContext = .unattended, looking: Bool = true
    ) async throws -> ActionResult {
        if params.extras == true, params.real == true {
            var result = try await MenuExtras.select(params, context: context)
            ActionEffect.judge(&result, step: .menu, checked: result.settledMilliseconds > 0)
            return result
        }
        let turn = try await context.takeTurn()
        do {
            var result = params.extras == true ? try await MenuExtras.select(params, context: context) : try await chooseFromMenuBar(params, context: context, looking: looking)
            if let notice = turn.notice { result.notices.insert(notice, at: 0) }
            ActionEffect.judge(&result, step: .menu, checked: result.settledMilliseconds > 0)
            await context.endTurn(turn.token)
            return result
        } catch {
            await context.endTurn(turn.token)
            throw error
        }
    }

    static func chooseFromMenuBar(_ params: MenuSelectMethod.Params, context: ActionContext, looking: Bool) async throws -> ActionResult {
        guard !params.path.isEmpty else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Give the menu path, e.g. File \"Export as PDF…\".")
        }
        let app = try await TargetResolver.app(Target(app: params.app))
        try OwnUI.refuse(app)
        try WindowService.requireAccessibility()
        let appElement = AX.application(app.pid)
        AX.setTimeout(appElement, seconds: 2)
        var notices: [Notice] = []
        try await ActionService.checkKeyWindow(of: app, context: context, sending: params.path.joined(separator: " › "))

        let focusTaken = Date()
        var tookFocus = false
        if params.activate, context.backgroundOnly, await frontmostPID() != app.pid {
            notices.append(Notice(
                kind: "backgroundOnly",
                message: "\(app.name) wasn't brought to the front, since agents work in the background only here; items that act on its windows may be disabled until it is."
            ))
        } else if params.activate, await frontmostPID() != app.pid {
            try await UserActivity.guardFocusChange(for: app.name)
            tookFocus = true
            _ = AX.set(appElement, "AXFrontmost", kCFBooleanTrue)
            try? await Task.sleep(for: .milliseconds(300))
            if await frontmostPID() == app.pid {
                notices.append(Notice(kind: "activated", message: "Brought \(app.name) to the front (menu items act on its key window)."))
            } else {
                notices.append(Notice(kind: "notFrontmost", message: "Couldn't bring \(app.name) to the front; a system dialog may be in the way."))
            }
        }

        let window = try? await TargetResolver.resolve(Target(app: params.app)).window
        if let window { try await context.claim(window, app: app) }
        let before = looking ? window.map { Settle.Capture.take(window: $0, app: app) } : nil

        guard let items = AX.element(appElement, "AXMenuBar").map(AX.children) else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(app.name) has no menu bar. If it's a menu bar app, choose from its menu bar extras instead (menu extras > <name>)."
            )
        }
        let path = params.path.joined(separator: " › ")
        let item = try await Settle.lookingAgain(in: Target(app: params.app), context: context) {
            let item = try MenuService.item(at: params.path, from: items, in: app.name)
            guard (AX.attribute(item, "AXEnabled") as? Bool) ?? true else {
                let frontmost = await frontmostPID() == app.pid
                throw RPCError(code: RPCErrorCode.disabled, message: MenuService.disabledMessage(params.path, appName: app.name, frontmost: frontmost))
            }
            return item
        }
        var changes: ChangeWatch?
        if let window {
            changes = await ActionService.watchChanges(for: context.early, window: window, app: app)
        }
        let focusBefore = Settle.FocusBefore(app: app)
        try ActionService.check(AX.perform(item, "AXPress"), doing: "choose \(path)", notices: &notices)

        var result = ActionResult(app: app, window: window?.info, element: nil, performed: "chose \(path) in \(app.name)", via: "AX", notices: notices)
        if let before, let window {
            await Settle.finish(&result, before: before, window: window, app: app, changes: changes, early: context.early, focusBefore: focusBefore)
        }
        if tookFocus, let typed = UserActivity.typedSince(focusTaken, appName: app.name) {
            result.notices.append(typed)
        }
        return result
    }

    public static func window(_ params: WindowActionMethod.Params, context: ActionContext = .unattended) async throws -> ActionResult {
        let (app, window) = try await TargetResolver.resolve(params.target)
        try OwnUI.refuse(app)
        try await context.claim(window, app: app)
        let element = window.element
        AX.setTimeout(element, seconds: 2)
        var notices: [Notice] = []
        let name = "window \(window.info.id) “\(window.info.title)”"
        let performed: String

        switch params.action {
        case .activate:
            let grant = try await RealInput.Lease.shared.acquire(owner: context.owner, name: context.ownerName)
            defer { Task { await RealInput.Lease.shared.release(grant.token) } }
            if let wait = grant.wait, wait.seconds >= 0.3 {
                notices.append(Notice(
                    kind: "waitedForInput",
                    message: String(format: "Waited %.1f s for %@ to finish with the mouse and keyboard.", wait.seconds, wait.behind)
                ))
            }
            if await frontmostPID() != app.pid {
                try await UserActivity.guardFocusChange(for: app.name)
            }
            _ = AX.set(AX.application(app.pid), "AXFrontmost", kCFBooleanTrue)
            if window.info.minimized { _ = AX.set(element, "AXMinimized", kCFBooleanFalse) }
            let raised = AX.perform(element, "AXRaise")
            _ = AX.set(element, "AXMain", kCFBooleanTrue)
            let canRaise = raiseOutcome(raised) != .focusInstead
            if !canRaise { _ = AX.set(element, "AXFocused", kCFBooleanTrue) }
            var inFront = await isInFront(window, of: app)
            if !inFront {
                await MainActor.run { _ = NSRunningApplication(processIdentifier: app.pid)?.activate() }
                if canRaise { AX.perform(element, "AXRaise") }
                _ = AX.set(element, "AXMain", kCFBooleanTrue)
                _ = AX.set(element, "AXFocused", kCFBooleanTrue)
                inFront = await isInFront(window, of: app, timeout: 1.5)
            }
            guard inFront else {
                throw RPCError(
                    code: RPCErrorCode.failed,
                    message: "\(app.name) \(name) didn't come to the front; \(await whatIsInFront(insteadOf: app)). A dialog may be holding it back, or the app may not let it come forward."
                )
            }
            if let dialog = dialogInFront(of: window, app: app) { notices.append(dialog) }
            if !canRaise {
                notices.append(Notice(
                    kind: "raisedByFocus",
                    message: "\(app.name) doesn't support raising windows through accessibility (AX error \(raised.rawValue)), so the window was made main and focused instead."
                ))
            }
            performed = "brought \(app.name) \(name) to the front"
        case .move:
            guard let x = params.x, let y = params.y else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "move needs an x and a y (global points, top-left).")
            }
            var point = CGPoint(x: x, y: y)
            let value = AXValueCreate(.cgPoint, &point)!
            try ActionService.check(AX.set(element, "AXPosition", value), doing: "move \(name)", notices: &notices)
            performed = "moved \(name) to (\(Int(bounded: x)), \(Int(bounded: y)))"
        case .resize:
            guard let width = params.width, let height = params.height else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "resize needs a width and a height (points).")
            }
            var size = CGSize(width: width, height: height)
            let value = AXValueCreate(.cgSize, &size)!
            try ActionService.check(AX.set(element, "AXSize", value), doing: "resize \(name)", notices: &notices)
            performed = "resized \(name) to \(Int(bounded: width))x\(Int(bounded: height))"
        case .minimize, .restore:
            let minimize = params.action == .minimize
            try ActionService.check(AX.set(element, "AXMinimized", minimize ? kCFBooleanTrue : kCFBooleanFalse), doing: "\(params.action.rawValue) \(name)", notices: &notices)
            performed = "\(minimize ? "minimized" : "restored") \(name)"
        case .fullscreen, .exitFullscreen:
            let on = params.action == .fullscreen
            try ActionService.check(AX.set(element, "AXFullScreen", on ? kCFBooleanTrue : kCFBooleanFalse), doing: "\(params.action.rawValue) \(name)", notices: &notices)
            performed = on ? "made \(name) full screen" : "took \(name) out of full screen"
        case .close:
            guard let button = AX.element(element, "AXCloseButton") else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) has no close button.")
            }
            try ActionService.check(AX.perform(button, "AXPress"), doing: "close \(name)", notices: &notices)
            performed = "closed \(name)"
        }

        context.early?.wait.begin(in: app, window: params.action == .close ? nil : window.info.id)
        /// The window as it is now, and what that says of the action.
        func outcome() -> ActionResult {
            let listed = (try? WindowService.windows(of: app))?.first { $0.info.id == window.info.id }?.info
            let away = window.info.otherSpace == true ? WindowService.onOtherSpaces(of: app, besides: []).first { $0.id == window.info.id } : nil
            let now = listed ?? away.flatMap { WindowService.reach($0, app: app)?.info }
            let stillOpen = params.action == .close && now != nil
            let asking = Notice(kind: "stillOpen", message: "The window is still open; it may be asking to save changes. look shows it.")
            let judged = ActionEffect.window(params, before: window.info, now: now, fullScreen: AX.attribute(element, "AXFullScreen") as? Bool)
            return ActionResult(
                app: app, window: now ?? window.info, element: nil,
                performed: params.action == .close ? ActionEffect.closed(name, stillOpen: stillOpen) : performed, via: "AX",
                notices: notices + (stillOpen ? [asking] : []), effect: judged.effect, suggestion: judged.suggestion
            )
        }
        let acted = Date()
        var result = outcome()
        while result.effect != "confirmed", Date().timeIntervalSince(acted) < 0.3 {
            try? await Task.sleep(for: .milliseconds(30))
            result = outcome()
        }
        guard let early = context.early else { return result }
        early.reply(Settle.unlessConfirmed(result))
        let target = Target(app: String(app.pid), window: params.action == .close ? nil : window.info.id)
        _ = await Settle.untilStill(target, limit: .seconds(2), wait: early.wait)
        early.wait.markSettled()
        var settled = outcome()
        let left: [WindowService.Window] = (try? WindowService.windows(of: app)) ?? []
        if params.action == .close, left.isEmpty, let quit = await Settle.quitNotice(app, wait: early.wait) {
            settled.notices.append(quit)
        }
        return settled
    }

    /// Has requests that read the app a launch started, or opened something in, wait until its
    /// windows hold still.
    public static func settle(_ launched: LaunchMethod.Result, by params: LaunchMethod.Params, owner: String) {
        guard !launched.windows.isEmpty, !launched.alreadyRunning || !params.open.isEmpty || params.openWindow != false else { return }
        let target = Target(app: String(launched.app.pid))
        SettlingWait.start(owner: owner, app: launched.app, window: nil) { wait in
            _ = await Settle.untilStill(target, limit: .seconds(2), wait: wait)
        }
    }

    /// Starts an app, or opens files and addresses with it when it runs, in a window no other session
    /// works in and with the user's app left in front unless asked for the front; one that runs with
    /// no window is asked to open one, unless `refusal` says why this caller may not act in it, and
    /// one that is closing is waited for and started afresh.
    @MainActor
    public static func launch(
        _ params: LaunchMethod.Params, context: ActionContext = .unattended, refusal: @Sendable () async -> RPCError? = { nil }
    ) async throws -> LaunchMethod.Result {
        if let device = Target.simulatorDevice(in: params.app) {
            throw RPCError(
                code: RPCErrorCode.invalidParams,
                message: "To start an app on a simulator, use device launch <app id> on app sim:\(device)."
            )
        }
        if let device = Target.androidDevice(in: params.app) {
            throw RPCError(
                code: RPCErrorCode.invalidParams,
                message: "To start an app on Android, use device launch <app id> on app android:\(device)."
            )
        }
        let started = Date()
        let files = params.open.map { item in
            LaunchMethod.isURL(item) ? URL(string: item) ?? URL(fileURLWithPath: item) : URL(fileURLWithPath: (item as NSString).expandingTildeInPath)
        }
        let newInstance = params.newInstance == true
        let found = newInstance ? LaunchTarget() : try await LaunchTarget.find(params.app, context: context)
        let running = found.running
        let presets = try LaunchArguments.presets(params)
        var notices: [Notice] = []
        if let running, !params.arguments.isEmpty || !params.environment.isEmpty || !presets.isEmpty {
            notices.append(Notice(
                kind: "launchArgumentsIgnored",
                message: "\(running.name) was already running, so its launch arguments, environment, appearance and language weren't applied. launch new starts another copy with them."
            ))
        }
        let reopening = running.map { files.isEmpty && params.openWindow != false && Self.hasNoWindowAnywhere($0) } ?? false
        if let running, files.isEmpty, !reopening {
            var windows: [WindowInfo] = []
            if params.activate {
                NSRunningApplication(processIdentifier: running.pid)?.activate()
                let switching = !WindowService.onOtherSpaces(of: running, besides: []).isEmpty
                let deadline = Date().addingTimeInterval(switching ? 2 : 0)
                repeat {
                    windows = (try? WindowService.windows(of: running))?.map(\.info) ?? []
                    if !windows.isEmpty || Date() >= deadline { break }
                    try? await Task.sleep(for: .milliseconds(100))
                } while true
            } else {
                windows = (try? WindowService.windows(of: running))?.map(\.info) ?? []
            }
            return LaunchMethod.Result(
                app: running, windows: windows, alreadyRunning: true, milliseconds: Int(Date().timeIntervalSince(started) * 1000),
                notices: notices.isEmpty ? nil : notices
            )
        }

        if reopening, let refused = await refusal() { throw refused }
        if running == nil, params.window != nil {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "A window to open in only applies when \(params.app) is already running.")
        }
        if let running, !files.isEmpty, let bundle = running.bundleIdentifier {
            let copies = LaunchTarget.copies(of: bundle)
            if copies.count > 1 {
                throw RPCError(
                    code: RPCErrorCode.failed,
                    message: "Several copies of \(running.name) are running (pids \(copies.map(String.init).joined(separator: ", "))), and macOS picks which one opens files and URLs, so nothing was opened. Open it from inside the window you want: in a browser, `set-value` puts an address in the address bar and `key return` loads it."
                )
            }
        }
        let isBrowser = running != nil && LaunchWindow.isBrowser(found.bundle)
        let front = await FrontKeeper()
        var place: (window: WindowService.Window, before: UInt32?)?
        if let running, !files.isEmpty {
            place = try await LaunchWindow.prepare(running, named: params.window, isBrowser: isBrowser, context: context)
        }
        defer {
            if let running, let before = place?.before { LaunchWindow.giveBack(before, of: running) }
        }
        guard let url = found.bundle ?? appURL(for: params.app) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Can't find an app called “\(params.app)”. Give its name as shown in /Applications, its bundle ID, or a path to the .app.")
        }
        let engine = HiddenTrees.detect(bundle: url)
        let facts = running == nil ? LaunchArguments.facts(of: url) : nil
        let nap = facts.map { LaunchArguments.napApplies(params, engine: engine, facts: $0, remembered: NapQuitters.shared.all) } ?? false
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = params.activate
        configuration.arguments = try LaunchArguments.all(params, engine: engine, nap: nap)
        configuration.environment = params.environment
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = newInstance

        var keeping: Task<Void, Never>?
        defer { keeping?.cancel() }
        let limit = params.timeout + 15
        var launchedApp: NSRunningApplication?
        var launchedAt = Date()
        var napStage: NapStage = nap && !newInstance ? .firstStart : .off
        var runningBefore: Set<pid_t> = []
        for attempt in 0..<3 where launchedApp == nil {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(500)) }
            try await context.throwIfStopped()
            if napStage == .firstStart { runningBefore = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier)) }
            let outcome = LaunchOutcome()
            Task { @MainActor in
                do {
                    let app = files.isEmpty
                        ? try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                        : try await NSWorkspace.shared.open(files, withApplicationAt: url, configuration: configuration)
                    outcome.finish(.success(app.processIdentifier))
                } catch {
                    outcome.finish(.failure(error))
                }
            }
            let waitUntil = Date().addingTimeInterval(limit)
            while outcome.result == nil, Date() < waitUntil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            switch outcome.result {
            case .success(let pid)?:
                keeping?.cancel()
                keeping = params.activate ? nil : front.watch(pid)
                if let running = NSRunningApplication(processIdentifier: pid), !running.isTerminated {
                    launchedAt = Date()
                    switch napStage {
                    case .firstStart:
                        if await quitsBeforeWindow(running), !Self.handedOn(from: pid, besides: runningBefore) {
                            configuration.arguments = try LaunchArguments.all(params, engine: engine)
                            napStage = .startWithout
                            continue
                        }
                        napStage = .off
                    case .startWithout:
                        napStage = await quitsBeforeWindow(running) ? .off : .dropped
                    case .off, .dropped:
                        break
                    }
                    launchedApp = running
                } else if napStage == .firstStart, Self.handedOn(from: pid, besides: runningBefore) {
                    napStage = .off
                } else if napStage == .firstStart {
                    configuration.arguments = try LaunchArguments.all(params, engine: engine)
                    napStage = .startWithout
                } else if napStage == .startWithout {
                    napStage = .off
                }
            case .failure(let error)?:
                if napStage == .firstStart {
                    configuration.arguments = try LaunchArguments.all(params, engine: engine)
                    napStage = .startWithout
                    continue
                }
                throw RPCError(code: RPCErrorCode.failed, message: "Couldn't launch \(url.lastPathComponent): \(error.localizedDescription)")
            case nil:
                throw RPCError(code: RPCErrorCode.failed, message: "\(url.deletingPathExtension().lastPathComponent) didn't finish launching within \(Int(limit)) s.")
            }
        }
        guard let launched = launchedApp else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(url.deletingPathExtension().lastPathComponent) quit right after launching, three times.")
        }
        let app = AppRef(
            name: launched.localizedName ?? url.deletingPathExtension().lastPathComponent,
            bundleIdentifier: launched.bundleIdentifier, pid: launched.processIdentifier
        )
        if napStage == .dropped {
            if let identifier = facts?.identifier ?? launched.bundleIdentifier { NapQuitters.shared.remember(identifier) }
            notices.append(Notice(
                kind: "napArgumentDropped",
                message: "\(app.name) quit when started with -NSAppSleepDisabled YES, so it was started again without it; macOS may slow it while other windows cover it."
            ))
        }

        var windows: [WindowInfo] = []
        let deadline = launchedAt.addingTimeInterval(reopening ? 2 : params.timeout)
        while Date() < deadline, !Departures.isGone(app.pid) {
            windows = (try? WindowService.windows(of: app))?.map(\.info) ?? []
            if !windows.isEmpty { break }
            if ScreenLock.isLocked {
                notices.append(Notice(kind: "screenLocked", message: "The screen is locked, so \(app.name)'s windows won't show until it's unlocked."))
                break
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        if reopening, Departures.isGone(app.pid) { return try await launch(params, context: context, refusal: refusal) }
        if running != nil, isBrowser || files.contains(where: { !$0.isFileURL }), let opened = await TabsService.opened(by: app, in: place?.window.info.id) {
            notices.append(opened)
        }
        await BrowserWatch.shared.acted(in: place?.window.info)
        return LaunchMethod.Result(
            app: app, windows: windows, alreadyRunning: running != nil,
            milliseconds: Int(Date().timeIntervalSince(started) * 1000), notices: notices.isEmpty ? nil : notices
        )
    }

    /// Where a fresh launch stands with the App Nap argument.
    enum NapStage {
        /// The argument isn't given, or nothing more is watched for.
        case off
        /// The first start, given the argument: a failure to launch, a process already gone, or one
        /// gone before it shows a window all count as quitting with the argument.
        case firstStart
        /// The first start quit under the watch, so this start is made without the argument and
        /// watched the same way.
        case startWithout
        /// The start without the argument outlived the watch, so the argument made the first quit.
        case dropped
    }

    /// How long after its start an app given the App Nap argument is watched for quitting before
    /// it shows a window.
    static let napWatch: TimeInterval = 2

    /// Whether an app just started with the App Nap argument is gone again before it shows a
    /// window, within `napWatch`.
    @MainActor
    static func quitsBeforeWindow(_ started: NSRunningApplication) async -> Bool {
        let pid = started.processIdentifier
        let app = AppRef(name: started.localizedName ?? "", bundleIdentifier: started.bundleIdentifier, pid: pid)
        let deadline = Date().addingTimeInterval(napWatch)
        while Date() < deadline {
            if started.isTerminated || NSRunningApplication(processIdentifier: pid) == nil { return true }
            if !((try? WindowService.windows(of: app))?.isEmpty ?? true) { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return started.isTerminated
    }

    /// Whether an app that wasn't running before, other than the one just started, is running now:
    /// what a launcher that handed on to another process leaves behind.
    @MainActor
    static func handedOn(from started: pid_t, besides before: Set<pid_t>) -> Bool {
        NSWorkspace.shared.runningApplications.contains { app in
            app.processIdentifier != started && !before.contains(app.processIdentifier) && !app.isTerminated
                && app.activationPolicy != .prohibited
        }
    }

    /// Whether a running app is an ordinary one with no window anywhere: none in accessibility's
    /// list, none on a desktop that isn't showing, and not hidden.
    @MainActor
    static func hasNoWindowAnywhere(_ app: AppRef) -> Bool {
        guard let running = NSRunningApplication(processIdentifier: app.pid), running.activationPolicy == .regular, !running.isHidden else {
            return false
        }
        return ((try? WindowService.windows(of: app))?.isEmpty ?? false) && WindowService.onOtherSpaces(of: app, besides: []).isEmpty
    }

    /// An app by path, bundle ID, or name in the usual folders.
    @MainActor
    static func appURL(for query: String) -> URL? {
        let expanded = (query as NSString).expandingTildeInPath
        if expanded.hasSuffix(".app"), FileManager.default.fileExists(atPath: expanded) {
            return URL(fileURLWithPath: expanded)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: query) {
            return url
        }
        let name = query.hasSuffix(".app") ? query : query + ".app"
        let folders = [
            "/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
            "\(HarnessPaths.homeDirectory)/Applications", "/System/Library/CoreServices",
        ]
        for folder in folders {
            let path = "\(folder)/\(name)"
            if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        }
        for folder in folders {
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            if let entry = entries.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                return URL(fileURLWithPath: "\(folder)/\(entry)")
            }
        }
        return nil
    }

    @MainActor
    public static func quit(_ params: QuitMethod.Params) async throws -> QuitMethod.Result {
        if let device = Target.simulatorDevice(in: params.app) {
            throw RPCError(
                code: RPCErrorCode.invalidParams,
                message: "To stop an app on a simulator, use device quit <app id> on app sim:\(device)."
            )
        }
        if let device = Target.androidDevice(in: params.app) {
            throw RPCError(
                code: RPCErrorCode.invalidParams,
                message: "To stop an app on Android, use device quit <app id> on app android:\(device)."
            )
        }
        guard let app = try? AppResolver.resolve(params.app) else {
            return QuitMethod.Result(app: AppRef(name: params.app, bundleIdentifier: nil, pid: 0), quit: true, message: "\(params.app) wasn't running.")
        }
        guard let running = NSRunningApplication(processIdentifier: app.pid) else {
            return QuitMethod.Result(app: app, quit: true, message: "\(app.name) wasn't running.")
        }
        Departures.shared.note(app.pid)
        _ = params.force ? running.forceTerminate() : running.terminate()
        let deadline = Date().addingTimeInterval(params.timeout)
        func hasQuit() -> Bool { running.isTerminated || !ProcessInspector.exists(app.pid) }
        while Date() < deadline, !hasQuit() {
            try? await Task.sleep(for: .milliseconds(150))
        }
        if hasQuit() {
            return QuitMethod.Result(app: app, quit: true, message: "\(app.name) quit.")
        }
        return QuitMethod.Result(
            app: app, quit: false,
            message: "\(app.name) is still running; it may be asking to save changes. look shows what it asks; quit force kills it, and unsaved work is lost."
        )
    }

    public static func wait(_ params: WaitMethod.Params) async throws -> WaitMethod.Result {
        try checkRecognizable(params.element)
        if params.target.androidDevice != nil { return try await AndroidService.wait(params) }
        let started = Date()
        guard !params.element.isEmpty else {
            guard !params.gone else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "Say what is to go: a ref, a label in double quotes or an identifier.")
            }
            let (app, window) = try await TargetResolver.resolve(params.target)
            try await Snapshotter.ready(window, app: app)
            let isStill = await Settle.untilStill(params.target, limit: .seconds(params.timeout))
            if isStill, !window.isSimulator { await Settle.untilPixelsHoldStill(params.target, limit: .seconds(1)) }
            let now = (try? await TargetResolver.resolve(params.target))?.window.info
            return WaitMethod.Result(satisfied: isStill, node: nil, window: now, milliseconds: Int(Date().timeIntervalSince(started) * 1000))
        }
        let deadline = started.addingTimeInterval(params.timeout)
        var lastWindow: WindowInfo?
        var lastRead: [String]?
        var lastPass: TimeInterval = 0
        var toolbarOnly: AppRef?
        let target = await TargetResolver.target(params.target, holding: params.element.ref)
        let simulator = params.target.simulatorDevice == nil ? nil : try await TargetResolver.resolve(params.target)
        repeat {
            var app = simulator?.app
            if app == nil { app = try? await MainActor.run(body: { try AppResolver.resolve(params.target.app) }) }
            if let app, let window = try? simulator?.window ?? WindowService.resolve(target, app: app) {
                if simulator == nil { _ = await HiddenTrees.shared.prepare(app, window: window.info, ElementKey(window.element)) }
                lastWindow = window.info
                let found: UINode?
                if params.element.ocr == true {
                    let passStarted = Date()
                    let read = try await OCRService.read(params.element.text, exact: params.element.exact, in: window, app: app)
                    lastPass = Date().timeIntervalSince(passStarted) + read.reused
                    lastRead = read.lines
                    found = read.matches.first.map { OCRService.node($0, index: 1) }
                } else {
                    let located = locate(params.element, in: window, app: app)
                    found = located.node
                    toolbarOnly = located.toolbarOnly ? app : nil
                }
                if params.gone ? found == nil : found != nil {
                    return WaitMethod.Result(
                        satisfied: true, node: found, window: window.info,
                        milliseconds: Int(Date().timeIntervalSince(started) * 1000)
                    )
                }
            } else if params.gone {
                return WaitMethod.Result(satisfied: true, node: nil, window: nil, milliseconds: Int(Date().timeIntervalSince(started) * 1000))
            }
            try? await Task.sleep(for: .milliseconds(200))
        } while Date().addingTimeInterval(lastPass) < deadline
        return WaitMethod.Result(
            satisfied: false, node: nil, window: lastWindow, milliseconds: Int(Date().timeIntervalSince(started) * 1000), lastRead: lastRead,
            notices: params.gone ? nil : toolbarOnly.map { [Self.toolbarOnly($0)] }
        )
    }

    /// Throws when a selector asks for text recognition without text to look for.
    static func checkRecognizable(_ selector: ElementSelector) throws {
        guard selector.ocr == true, selector.text?.isEmpty ?? true else { return }
        throw RPCError(code: RPCErrorCode.invalidParams, message: "Text recognition needs the text to look for.")
    }

    /// The element `selector` names in the window. Text in a browser window counts only inside the
    /// page; `toolbarOnly` says when it's in the browser's own toolbar, tabs or address bar instead.
    static func locate(_ selector: ElementSelector, in window: WindowService.Window, app: AppRef) -> (node: UINode?, toolbarOnly: Bool) {
        let shaper = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
        if let ref = selector.ref {
            guard let element = try? Snapshotter.element(for: ref, app: app) else { return (nil, false) }
            let resolved = ElementResolver.single(element, clip: window.space.frame)
            return (shaper.makeNode(resolved.raw, visible: resolved.visible), false)
        }
        let raw = AXReader(maxNodes: 8000, maxDepth: 80, timeBudget: 2).read(window.content)
        if ElementSearch.pageOnly(selector), let page = ElementSearch.page(in: raw) {
            if let hit = ElementSearch.search(page, for: selector, clip: window.space.frame, limit: 1).first {
                return (shaper.makeNode(hit.raw, visible: hit.visible), false)
            }
            return (nil, !ElementSearch.search(raw, for: selector, clip: window.space.frame, limit: 1).isEmpty)
        }
        guard let hit = ElementSearch.search(raw, for: selector, clip: window.space.frame, limit: 1).first else { return (nil, false) }
        return (shaper.makeNode(hit.raw, visible: hit.visible), false)
    }

    /// The notice for text a wait found only in a browser's own toolbar, tabs or address bar.
    static func toolbarOnly(_ app: AppRef) -> Notice {
        Notice(
            kind: "toolbarOnly",
            message: "The text is only in \(app.name)'s own toolbar, tabs or address bar, not the page, so it didn't count; a wait for page text matches inside the page only."
        )
    }

    /// What to do after asking a window to raise: nothing more, report it unconfirmed, or fall
    /// back to focusing it and checking it came to the front.
    enum RaiseOutcome: Equatable {
        case raised, unconfirmed, focusInstead
    }

    static func raiseOutcome(_ error: AXError) -> RaiseOutcome {
        switch error {
        case .success: .raised
        case .cannotComplete: .unconfirmed
        default: .focusInstead
        }
    }

    /// Whether the app is frontmost with this window as its main or focused window, waiting
    /// briefly for the change to land.
    static func isInFront(_ window: WindowService.Window, of app: AppRef, timeout: Double = 0.5) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if await frontmostPID() == app.pid,
               WindowService.focusedWindowID(of: app) == window.info.id || (AX.attribute(window.element, "AXMain") as? Bool) == true { return true }
            try? await Task.sleep(for: .milliseconds(50))
        } while Date() < deadline
        return false
    }

    /// The notice for a sheet or dialog of the app that has the focus instead of `window`; nil when
    /// the window has it, or another kind of window does.
    static func dialogInFront(of window: WindowService.Window, app: AppRef) -> Notice? {
        guard let focused = AX.element(AX.application(app.pid), "AXFocusedWindow"), !CFEqual(focused, window.element) else { return nil }
        return dialogNotice(role: AX.role(focused), subrole: AX.string(focused, "AXSubrole"), title: AX.string(focused, "AXTitle"), appName: app.name)
    }

    /// The `dialogInFront` notice for a focused window with this role and subrole, when it is a
    /// sheet or dialog.
    static func dialogNotice(role: String, subrole: String?, title: String?, appName: String) -> Notice? {
        let isSheet = role == "AXSheet"
        guard isSheet || ["AXDialog", "AXSystemDialog"].contains(subrole ?? "") else { return nil }
        let named = title.map { "“\($0)”" } ?? (isSheet ? "sheet" : "dialog")
        return Notice(kind: "dialogInFront", message: "\(appName)'s \(named) has the focus in front of it.")
    }

    /// What is in front now, for a window of `app` that isn't: `its window 12 “Notes” is in front`,
    /// or `Finder is in front`.
    static func whatIsInFront(insteadOf app: AppRef) async -> String {
        guard await frontmostPID() == app.pid else {
            let name = await MainActor.run { NSWorkspace.shared.frontmostApplication?.localizedName }
            return "\(name ?? "nothing") is in front"
        }
        guard let front = (try? WindowService.windows(of: app))?.first(where: { $0.info.focused || $0.info.main })?.info else {
            return "the app is in front, without a focused window"
        }
        return "its window \(front.id) “\(front.title)” is in front"
    }

    static func frontmostPID() async -> pid_t? {
        await MainActor.run { frontmostProcessID() }
    }

    /// The frontmost app's process ID, with Device Hub looked up by its executable when
    /// LaunchServices lists it without one.
    @MainActor
    static func frontmostProcessID() -> pid_t? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return processID(of: app)
    }

    /// An app's process ID, with Device Hub looked up by its executable when LaunchServices lists
    /// it without one.
    @MainActor
    static func processID(of app: NSRunningApplication) -> pid_t {
        guard app.processIdentifier <= 0, app.bundleIdentifier == SimulatorScreens.deviceHubBundleID,
              let hub = SimulatorScreens.runningHub() else { return app.processIdentifier }
        return hub.pid
    }
}

/// The result of a launch that's still in progress.
final class LaunchOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Result<pid_t, Error>?

    var result: Result<pid_t, Error>? { lock.withLock { value } }

    func finish(_ result: Result<pid_t, Error>) {
        lock.withLock { value = result }
    }
}
