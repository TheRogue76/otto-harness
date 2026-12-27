import Foundation
import Glibc
import HarnessCore
import HarnessHelperCore
import HarnessLinux
import HarnessProtocol

/// The bar the user asks Otto things in: an app the helper keeps running while it is turned on, whose
/// requests are the person's. The helper opens it over the window the user is in, gives that window the
/// focus back while a request runs, and keeps agents' real input out while the bar has the keyboard.
@MainActor
final class TalkBar {
    private unowned let helper: LinuxHelper
    private let executable: String
    let appID: String

    private var pass: BarPass?
    private var isWanted = false
    private var startedAt = Date.distantPast
    /// How long to wait before the bar is started again after it ended by itself.
    private var patience: Duration = TalkBar.shortestPatience
    private static let shortestPatience: Duration = .milliseconds(300)

    /// What the bar has yet to be told.
    private var pending = TowerBarMethod.Result()
    private var waiter: (id: Int, continuation: CheckedContinuation<TowerBarMethod.Result, Never>)?
    private var waiters = 0

    /// The opening that is shown, or was last.
    private var opening = 0
    private var isUp = false
    private var front: BarWindow.Front?
    /// The window in front before the panel opened, for its button.
    private var beforePanel: BarWindow.Front?
    /// Whether real input is kept out for the bar.
    private var isShut = false
    private var turn: Task<Void, Never>?
    private var isPrepared = false

    private var unavailable: (reason: String?, asked: Date)?
    private(set) var shortcutProblem: String?

    init(helper: LinuxHelper, executable: String) {
        self.helper = helper
        self.executable = URL(fileURLWithPath: executable).resolvingSymlinksInPath().path
        appID = "\(helper.variant.linuxAppID).Bar"
    }

    private var settings: HelperSettings { helper.settings }

    /// Runs the bar's app while the user has it turned on.
    func update() {
        isWanted = settings.talkBar && FileManager.default.isExecutableFile(atPath: executable)
        guard isWanted else { return end() }
        guard pass == nil else { return }
        start()
    }

    private func start() {
        let token = BarPass.secret()
        let environment = [
            HarnessProduct.environmentVariable("TOWER_BAR"): "1", HarnessProduct.environmentVariable("TOWER_TOKEN"): token,
            HarnessProduct.environmentVariable("TOWER_SOCKET"): HarnessPaths.socketPath(for: helper.variant),
            HarnessProduct.environmentVariable("VARIANT"): helper.variant.rawValue,
        ]
        pending = TowerBarMethod.Result()
        startedAt = Date()
        _ = try? TrayIcon.writeIcons()
        guard let pid = try? Tools.launch(executable, environment: environment, onEnd: { [weak self] in Task { @MainActor in self?.ended() } }) else { return }
        pass = BarPass(pid: pid, executable: executable, token: token)
        refreshApps()
        tell { $0.thinker = settings.talkThinker.rawValue }
    }

    private func end() {
        guard let pass else { return }
        kill(pass.pid, SIGTERM)
    }

    /// Takes in that the bar's app has ended: whatever it kept closed is opened, and it is started again
    /// while it is wanted, after longer each time it ends soon.
    private func ended() {
        pass = nil
        isUp = false
        letInputThrough()
        deliver(TowerBarMethod.Result())
        guard isWanted else { return }
        if Date().timeIntervalSince(startedAt) > 30 { patience = Self.shortestPatience }
        let wait = patience
        patience = min(patience * 2, .seconds(30))
        Task {
            try? await Task.sleep(for: wait)
            if self.isWanted, self.pass == nil { self.start() }
        }
    }

    /// Makes a connection one of the bar's.
    func join(_ params: TowerBarJoinMethod.Params, context: RequestContext) throws {
        guard pass != nil else { throw BarPass.refusal }
        try pass?.join(params.secret, as: params.part, caller: context.caller, connection: context.connection)
    }

    func ticket(context: RequestContext) throws -> String {
        guard let ticket = try pass?.ticket(caller: context.caller, connection: context.connection) else { throw BarPass.refusal }
        return ticket
    }

    /// What the bar should do next, or nothing after `timeout`.
    func next(context: RequestContext, timeout: Duration = .seconds(20)) async throws -> TowerBarMethod.Result {
        guard let pass else { throw BarPass.refusal }
        try pass.checkListener(context.caller, context.connection)
        if pending != TowerBarMethod.Result() {
            defer { pending = TowerBarMethod.Result() }
            return pending
        }
        deliver(TowerBarMethod.Result())
        waiters += 1
        let id = waiters
        return await withCheckedContinuation { continuation in
            waiter = (id, continuation)
            Task {
                try? await Task.sleep(for: timeout)
                if self.waiter?.id == id { self.deliver(TowerBarMethod.Result()) }
            }
        }
    }

    private func deliver(_ result: TowerBarMethod.Result) {
        guard let waiter else { return }
        self.waiter = nil
        waiter.continuation.resume(returning: result)
    }

    /// Tells the bar something, at once when it is waiting.
    private func tell(_ change: (inout TowerBarMethod.Result) -> Void) {
        change(&pending)
        guard waiter != nil else { return }
        let ready = pending
        pending = TowerBarMethod.Result()
        deliver(ready)
    }

    /// Stops the request the bar is running, if there is one.
    func stopRequest() {
        guard pass != nil, isUp else { return }
        tell { $0.stops = true }
    }

    /// Notes which window the user is in before the panel comes up.
    func noteFront() {
        Task {
            if let found = try? await BarWindow(appID: appID)?.front() { self.beforePanel = found }
        }
    }

    /// Opens the bar over the window the user is in, or closes it when it has the focus, as its shortcut
    /// does. Says why when it can't.
    func toggle(fromPanel: Bool = false) async throws {
        guard settings.talkBar else {
            throw RPCError(code: RPCErrorCode.failed, message: "The bar is turned off. Turn on Ask \(HarnessProduct.displayName) in the settings of the panel under the tray icon.")
        }
        update()
        try await inTurn { try await self.open(fromPanel: fromPanel) }
    }

    private func open(fromPanel: Bool) async throws {
        guard let window = await BarWindow(appID: appID) else {
            throw RPCError(code: RPCErrorCode.failed, message: await BarWindow.problem() ?? "The windows on this desktop can't be told.")
        }
        if isUp, try await window.holder() == .bar { return tell { $0.closes = true } }
        guard await isReady() else { throw RPCError(code: RPCErrorCode.failed, message: "The bar didn't start.") }
        if !isPrepared {
            await window.prepare()
            isPrepared = true
        }
        front = try await window.front() ?? (fromPanel ? beforePanel : nil)
        keepInputOut()
        opening += 1
        isUp = true
        let id = opening
        tell {
            $0.closes = false
            $0.opening = TowerBarMethod.Opening(id: id, app: front?.pid.map(String.init), name: front?.name)
        }
        refreshApps()
        guard await window.show(over: front) else {
            tell { $0.closes = true }
            letInputThrough()
            throw RPCError(code: RPCErrorCode.failed, message: "The desktop didn't give the bar the keyboard.")
        }
        tell { $0.placed = id }
    }

    /// Waits a moment for a bar that is just starting.
    private func isReady() async -> Bool {
        let deadline = ContinuousClock.now + .seconds(4)
        while waiter == nil, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        return pass != nil && (waiter != nil || pass?.hasControl == true)
    }

    /// Does what the bar says it needs, and answers once it is done.
    func say(_ params: TowerBarSayMethod.Params, context: RequestContext) async throws {
        guard let pass else { throw BarPass.refusal }
        try pass.checkControl(context.caller, context.connection)
        guard params.opening == opening else { return }
        switch params.event {
        case .gotFocus:
            if isUp { keepInputOut() }
        case .lostFocus: await inTurn { await self.lostFocus() }
        case .working: await inTurn { await self.giveFocusBack() }
        case .needsFocus: await inTurn { await self.takeFocus() }
        case .closed:
            isUp = false
            await inTurn { await self.closed() }
        }
    }

    /// Lets real input through once the focus is seen to be elsewhere.
    private func lostFocus() async {
        guard isShut, let window = await BarWindow(appID: appID) else { return }
        if (try? await window.holder()) != .bar { letInputThrough() }
    }

    /// Puts the user's window in front again before a request runs in it, unless the focus has moved on by
    /// itself. When the window is gone the bar keeps the focus, and real input stays out until something
    /// else has it.
    private func giveFocusBack() async {
        guard let window = await BarWindow(appID: appID) else { return }
        if let holder = try? await window.holder(), holder != .bar { return letInputThrough() }
        if let front, await window.giveFocus(to: front) { return letInputThrough() }
        await lostFocus()
    }

    private func takeFocus() async {
        guard isUp, let window = await BarWindow(appID: appID) else { return }
        if let now = try? await window.front() { front = now }
        keepInputOut()
        guard await window.show(over: front) else {
            letInputThrough()
            return
        }
    }

    /// Puts the user's window in front when the bar had the focus as it went.
    private func closed() async {
        guard isShut, !isUp else { return }
        guard let window = await BarWindow(appID: appID) else { return letInputThrough() }
        _ = await window.gone()
        if let front, (try? await window.holder()) != .other { _ = await window.giveFocus(to: front) }
        if !isUp { letInputThrough() }
    }

    private func keepInputOut() {
        OwnUI.keyboard.close()
        guard !isShut else { return }
        isShut = true
        Task { await self.watch() }
    }

    private func letInputThrough() {
        isShut = false
        OwnUI.keyboard.open()
    }

    /// Looks now and then whether the bar still has the focus while real input is kept out for it, so
    /// that nothing keeps it out for good. When the windows can't be told, the bar goes.
    private func watch() async {
        while isShut {
            try? await Task.sleep(for: .seconds(2))
            guard isShut, turn == nil else { continue }
            let holder = try? await BarWindow(appID: appID)?.holder()
            guard isShut, turn == nil, holder != .bar else { continue }
            if holder == nil { tell { $0.closes = true } }
            letInputThrough()
        }
    }

    /// Runs one change of the focus after another.
    private func inTurn<Value: Sendable>(_ work: @escaping @MainActor () async throws -> Value) async rethrows -> Value {
        let before = turn
        let (stream, done) = AsyncStream.makeStream(of: Void.self)
        let mine = Task<Void, Never> { for await _ in stream {} }
        turn = mine
        defer {
            done.finish()
            if turn == mine { turn = nil }
        }
        await before?.value
        return try await work()
    }

    private func refreshApps() {
        Task {
            let known = await AppLookup.known().map { TowerBarMethod.App(name: $0.name, id: $0.id, isRunning: $0.isRunning) }
            self.tell { $0.apps = known }
        }
    }

    /// Changes the bar's settings, and says what went wrong when something did.
    func change(_ params: TowerTalkMethod.Params) async -> String? {
        var problem: String?
        if let thinker = params.thinker {
            guard let kind = TalkThinkerKind(rawValue: thinker), kind == .none || kind == .claudeCode else { return "That can't be used on this computer yet." }
            if kind == .claudeCode { (settings.talkToolModel, settings.talkProvider) = ("", "claude") }
            settings.talkThinker = kind
            if pass != nil { tell { $0.thinker = kind.rawValue } }
        }
        if let isOn = params.isOn { await turn(on: isOn) }
        if params.opens {
            do {
                try await toggle(fromPanel: true)
            } catch {
                problem = (error as? RPCError)?.message ?? "\(error)"
            }
        }
        return problem
    }

    /// Turns the bar on, which asks the user for its shortcut, or off, which lets go of it. Without the
    /// shortcut it stays on, for the panel's button and `otto ask`.
    private func turn(on isOn: Bool) async {
        settings.talkBar = isOn
        update()
        shortcutProblem = nil
        guard isOn else { return await LinuxShortcuts.shared.drop(.ask) }
        guard await LinuxShortcuts.shared.currentTrigger(.ask) == nil else { return }
        guard await LinuxShortcuts.canBind() else {
            shortcutProblem = "This desktop hands out no shortcuts; bind a key to \(helper.variant.commandName) ask in its settings."
            return
        }
        do {
            try await LinuxShortcuts.shared.bind(.ask)
            if !settings.talkBar { await LinuxShortcuts.shared.drop(.ask) }
        } catch {
            shortcutProblem = "The desktop didn't give it a shortcut."
        }
    }

    /// The bar as the panel's settings show it.
    func state() async -> TowerState.Talk {
        if unavailable.map({ Date().timeIntervalSince($0.asked) > 5 }) ?? true { unavailable = (await BarWindow.problem(), Date()) }
        let isInstalled = FileManager.default.isExecutableFile(atPath: executable)
        return TowerState.Talk(
            isOn: settings.talkBar, keys: await LinuxShortcuts.shared.currentTrigger(.ask), suggestedKeys: LinuxShortcut.ask.suggestedKeys,
            unavailable: isInstalled ? unavailable?.reason : "The panel app isn't installed.", thinker: settings.talkThinker.rawValue,
            provider: settings.talkProvider, address: settings.talkModel.address, shortcutProblem: settings.talkBar ? shortcutProblem : nil
        )
    }
}
