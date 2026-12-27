import Foundation
import Glibc
import HarnessCore
import HarnessHelperCore
import HarnessLinux
import HarnessProtocol
import Synchronization

/// When an agent last began a step that acts in an app.
final class AgentSteps: Sendable {
    private let last = Mutex<ContinuousClock.Instant?>(nil)

    func note() { last.withLock { $0 = .now } }

    /// Whether one began at most `ago` ago.
    func isRecent(_ ago: Duration = .seconds(10)) -> Bool { last.withLock { $0.map { .now - $0 <= ago } } ?? false }
}

/// The bar the user asks Otto things in: an app the helper keeps running while it is turned on, whose
/// requests are the person's. The helper opens it over the window the user is in, gives that window the
/// focus back while a request runs, and keeps agents' real input out while the bar has the keyboard.
@MainActor
final class TalkBar {
    private unowned let helper: LinuxHelper
    private let executable: String
    private let appID = OwnUI.barAppID
    let agentSteps = AgentSteps()

    private let secrets: SecretService
    private var key: (address: String, isKept: Bool, problem: String?)?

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
    private var isWatched = false
    /// The windows there were when the bar last got the focus, and the ones it was taken back from.
    private var listed: Set<String> = []
    private var sentBack: Set<String> = []
    private var turn: Task<Void, Never>?
    private var isPrepared = false

    private var unavailable: (reason: String?, asked: Date)?

    init(helper: LinuxHelper, executable: String) {
        self.helper = helper
        self.executable = URL(fileURLWithPath: executable).resolvingSymlinksInPath().path
        secrets = SecretService(owner: helper.variant.rawValue)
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
        refreshThinker()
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
        let id = try await prepareOpening(window, fromPanel: fromPanel)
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

    /// Keeps real input out, notes the window in front and begins an opening, whose number it returns.
    private func prepareOpening(_ window: BarWindow, fromPanel: Bool) async throws -> Int {
        let bar = pass?.pid
        do {
            guard await keepInputOut() else { throw Self.ended }
            front = try await window.front() ?? (fromPanel ? beforePanel : nil)
            listed = try await window.listed()
            sentBack = []
            guard let bar, bar == pass?.pid else { throw Self.ended }
        } catch {
            letInputThrough()
            throw error
        }
        opening += 1
        isUp = true
        return opening
    }

    private static let ended = RPCError(code: RPCErrorCode.failed, message: "The bar ended as it was opened. Try again.")

    /// Waits a moment for a bar that is just starting.
    private func isReady() async -> Bool {
        let deadline = ContinuousClock.now + .seconds(4)
        while waiter == nil, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        return pass != nil && (waiter != nil || pass?.hasControl == true)
    }

    /// Does what the bar says it needs, and answers once it is done, with whether real input is kept out.
    func say(_ params: TowerBarSayMethod.Params, context: RequestContext) async throws -> Bool {
        guard let pass else { throw BarPass.refusal }
        try pass.checkControl(context.caller, context.connection)
        guard params.opening == opening else { return false }
        switch params.event {
        case .gotFocus: await inTurn { await self.gotFocus() }
        case .lostFocus: await inTurn { await self.lostFocus() }
        case .working: await inTurn { await self.giveFocusBack() }
        case .needsFocus: await inTurn { await self.takeFocus() }
        case .closed:
            isUp = false
            await inTurn { await self.closed() }
        }
        return isShut
    }

    /// Keeps real input out for a bar that the user went back to by themselves.
    private func gotFocus() async {
        guard isUp, !isShut, await keepInputOut() else { return }
        guard let window = await BarWindow(appID: appID), (try? await window.holder()) == .bar else { return letInputThrough() }
        if let now = try? await window.listed() { (listed, sentBack) = (now, []) }
    }

    /// Lets real input through once the focus is seen to be elsewhere, or takes the focus back from a
    /// window the user didn't go to.
    private func lostFocus() async {
        guard isShut, let window = await BarWindow(appID: appID) else { return }
        guard let taker = try? await window.taker(since: listed) else {
            if (try? await window.holder()) != .bar { letInputThrough() }
            return
        }
        guard isUp, takesBack(from: taker) else { return letInputThrough() }
        if await !window.show(over: front, timeout: .milliseconds(500)) { letInputThrough() }
    }

    /// Whether the focus was taken by a window that came up by itself: one Otto marks its work with, or,
    /// once for each, a new one soon after an agent's step.
    private func takesBack(from taker: BarWindow.Taker) -> Bool {
        switch taker {
        case .nobody: false
        case .marker: true
        case .window(let mark, let isNew): isNew && agentSteps.isRecent() && sentBack.insert(mark).inserted
        }
    }

    /// Puts the user's window in front again before a request runs in it, unless the focus has moved on by
    /// itself. When the window is gone the bar keeps the focus, and real input is let through all the same,
    /// since the request may need it and the bar takes no keys now.
    private func giveFocusBack() async {
        guard let window = await BarWindow(appID: appID) else { return }
        if let taker = try? await window.taker(since: listed), !takesBack(from: taker) { return letInputThrough() }
        if let front { _ = await window.giveFocus(to: front) }
        letInputThrough()
    }

    private func takeFocus() async {
        guard isUp, let window = await BarWindow(appID: appID), await keepInputOut(), isUp else { return }
        if let now = try? await window.front() { front = now }
        if let now = try? await window.listed() { (listed, sentBack) = (now, []) }
        if await !window.show(over: front) { letInputThrough() }
    }

    /// Puts the user's window in front when the bar had the focus as it went. The desktop may have given it
    /// to another by then, such as the newest or one that Otto marks its work with.
    private func closed() async {
        guard isShut, !isUp else { return }
        guard let window = await BarWindow(appID: appID) else { return letInputThrough() }
        _ = await window.gone()
        if let front { _ = await window.giveFocus(to: front) }
        if !isUp { letInputThrough() }
    }

    /// Holds agents' real input back, and returns once none is on its way; false when the bar has ended
    /// meanwhile, which lets it through again.
    private func keepInputOut() async -> Bool {
        guard let bar = pass?.pid else { return false }
        isShut = true
        if !isWatched {
            isWatched = true
            Task { await self.watch() }
        }
        await OwnUI.keyboard.close(for: bar)
        return isShut && pass?.pid == bar
    }

    private func letInputThrough() {
        isShut = false
        OwnUI.keyboard.open()
    }

    /// Looks now and then whether the bar still has the focus while real input is kept out for it. Its
    /// process outlives its window, so the gate would stay closed for good if the bar didn't hear that the
    /// focus had gone. When the windows can't be told, the bar goes.
    private func watch() async {
        while isShut {
            try? await Task.sleep(for: .seconds(2))
            guard isShut, turn == nil else { continue }
            let holder = try? await BarWindow(appID: appID)?.holder()
            guard isShut, turn == nil, holder != .bar else { continue }
            guard holder == nil else {
                await inTurn { await self.lostFocus() }
                continue
            }
            tell { $0.closes = true }
            letInputThrough()
        }
        isWatched = false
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

    /// Tells the bar what works out the requests Otto doesn't know, with the model's key.
    private func refreshThinker() {
        let (kind, model) = (settings.talkThinker, settings.talkModel)
        Task {
            var thinker = TowerBarMethod.Thinker(kind: kind.rawValue)
            if kind == .model { thinker = .init(kind: kind.rawValue, address: model.address, model: model.name, key: (try? await secrets.key(for: model.address)) ?? "") }
            guard kind == self.settings.talkThinker, model == self.settings.talkModel else { return }
            self.tell { $0.thinker = thinker }
        }
    }

    /// Changes the bar's settings, and says what went wrong when something did.
    func change(_ params: TowerTalkMethod.Params) async -> String? {
        var problem: String?
        if params.address != nil || params.model != nil {
            func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
            settings.talkModel = (trimmed(params.address ?? settings.talkModel.address), trimmed(params.model ?? settings.talkModel.name))
        }
        if let given = params.key {
            do {
                try await secrets.keep(given.trimmingCharacters(in: .whitespacesAndNewlines), for: settings.talkModel.address)
            } catch {
                problem = (error as? RPCError)?.message ?? "The keyring didn't take the key, so it wasn't kept."
            }
            key = nil
        }
        if let thinker = params.thinker {
            guard let kind = TalkThinkerKind(rawValue: thinker), kind != .openCode else { return "That can't be used on this computer yet." }
            if kind == .claudeCode { (settings.talkToolModel, settings.talkProvider) = ("", "claude") }
            settings.talkThinker = kind
        }
        if params.thinker != nil || params.address != nil || params.model != nil || params.key != nil, pass != nil { refreshThinker() }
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
        guard isOn else { return await LinuxShortcuts.shared.drop(.ask) }
        guard await !LinuxShortcuts.shared.isBound(.ask), await LinuxShortcuts.canBind() else { return }
        _ = try? await LinuxShortcuts.shared.bind(.ask)
        if !settings.talkBar { await LinuxShortcuts.shared.drop(.ask) }
    }

    /// The bar as the panel's settings show it.
    func state() async -> TowerState.Talk {
        if unavailable.map({ Date().timeIntervalSince($0.asked) > 5 }) ?? true { unavailable = (await BarWindow.problem(), Date()) }
        let address = settings.talkModel.address
        if settings.talkThinker == .model, key?.address != address {
            let problem = await secrets.problem()
            let isKept = problem == nil ? await secrets.hasKey(for: address) : false
            key = (address, isKept, problem)
        }
        let isInstalled = FileManager.default.isExecutableFile(atPath: executable)
        let problem = settings.talkBar ? await LinuxShortcuts.shared.askProblem(command: helper.variant.commandName) : nil
        Task { await LinuxShortcuts.shared.readOwners() }
        return TowerState.Talk(
            isOn: settings.talkBar, keys: await LinuxShortcuts.shared.keys(of: .ask), suggestedKeys: LinuxShortcut.ask.suggestedKeys,
            unavailable: isInstalled ? unavailable?.reason : "The panel app isn't installed.", thinker: settings.talkThinker.rawValue,
            provider: settings.talkProvider, address: address, hasKey: key?.isKept ?? false, keyProblem: settings.talkThinker == .model ? key?.problem : nil,
            shortcutProblem: problem
        )
    }
}
