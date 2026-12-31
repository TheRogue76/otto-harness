import Foundation
import Glibc
import HarnessClient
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
    private let speech: SpeechStore

    private let secrets: SecretService
    /// The addresses there are keys for and why none can be kept, as last looked up.
    private var keys: (kept: [String], problem: String?, asked: Date)?
    /// Why what works out other requests can't be used now.
    private var thinkerProblem: String?
    /// Whether the user has left the keyring locked, so that opening the bar doesn't ask again.
    private var isLeftLocked = false
    private var isUnlocking = false

    private var pass: BarPass?
    private var isWanted = false
    /// Waits for a desktop to start the bar in.
    private var arrival: Task<Void, Never>?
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
    /// Whether a request is being done, as far as the bar has told.
    private var isWorking = false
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

    private var presses = BarPresses()
    /// The press the bar was told of last.
    private var toldPress: Int?
    /// Whether the bar listens to one request after another, or was just told to.
    private var isListening = false

    private var unavailable: (reason: String?, asked: Date)?

    init(helper: LinuxHelper, executable: String) {
        self.helper = helper
        self.executable = URL(fileURLWithPath: executable).resolvingSymlinksInPath().path
        speech = SpeechStore(folder: SpeechStore.folder(for: helper.variant))
        secrets = SecretService(owner: helper.variant.rawValue)
        let tell: @MainActor @Sendable (Bool) -> Void = { [weak self] isWaiting in self?.tell { $0.awaitsKeys = isWaiting } }
        Task { await HeldKeys.shared.start { await tell($0) } }
    }

    private var settings: HelperSettings { helper.settings }

    /// Runs the bar's app while the user has it turned on.
    func update() {
        isWanted = settings.talkBar && FileManager.default.isExecutableFile(atPath: executable)
        guard isWanted else { return end() }
        guard pass == nil else { return }
        start()
    }

    /// Starts the bar's app as soon as a desktop is there. One started without would end at once, and starts the
    /// portal before it does.
    private func start() {
        guard arrival == nil else { return }
        arrival = Task {
            while self.isWanted, !(await DesktopPresence.check()) { try? await Task.sleep(for: .seconds(1)) }
            self.arrival = nil
            if self.isWanted, self.pass == nil { self.launch() }
        }
    }

    private func launch() {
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
        Task { await refreshThinker() }
    }

    private func end() {
        guard let pass else { return }
        kill(pass.pid, SIGTERM)
    }

    /// Takes in that the bar's app has ended: whatever it kept closed is opened, and it is started again
    /// while it is wanted, after longer each time it ends soon.
    private func ended() {
        pass = nil
        dropWaiting()
        (isUp, isWorking) = (false, false)
        stoppedListening()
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
        dropWaiting()
        tell { $0.stops = true }
    }

    /// Drops what the user asked for while it waits for them to let go of the keys.
    private func dropWaiting() { Task { await HeldKeys.shared.drop() } }

    /// Notes which window the user is in before the panel comes up.
    func noteFront() {
        Task {
            if let found = try? await BarWindow(appID: appID)?.front() { self.beforePanel = found }
        }
    }

    /// Whether a debug build is to use words from a script in place of an engine.
    private static var isScripted: Bool {
        #if DEBUG
        HarnessProduct.environmentValue("SPEECH_SCRIPT") != nil
        #else
        false
        #endif
    }

    /// Where the files are that turn speech into text; nil while the bar can't be spoken to.
    private var speechFolder: String? { Self.isScripted ? "" : speech.isReady ? speech.engine : nil }

    /// How far the files are for a user who wants to speak and can't without them; nil for everyone else.
    private var lacksForSpeech: TowerState.Talk.Speech.Standing? {
        guard settings.talkVoice, let standing = speechState?.standing, standing != .ready else { return nil }
        return standing
    }

    /// Speaking as the window shows it; nil on a computer there is no engine for.
    private var speechState: TowerState.Talk.Speech? {
        guard let kit = speech.kit else {
            return Self.isScripted ? .init(isOn: settings.talkVoice, microphone: settings.talkMicrophone, standing: .ready, isAlways: settings.talkAlways) : nil
        }
        var state = TowerState.Talk.Speech(isOn: settings.talkVoice, microphone: settings.talkMicrophone, download: kit.download, room: kit.room, folder: speech.engine, isAlways: settings.talkAlways, older: speech.older)
        switch speech.now {
        case .getting(let count): (state.standing, state.progress) = (.getting, Double(count) / Double(max(kit.download, 1)))
        case .checking: (state.standing, state.progress) = (.checking, 1)
        case .unpacking(let count): (state.standing, state.progress) = (.unpacking, Double(count) / Double(max(kit.room, 1)))
        case .failed(let why): (state.standing, state.problem) = (.absent, why)
        case .nothing: state.standing = speech.isReady || Self.isScripted ? .ready : .absent
        }
        return state
    }

    /// Does what the user wants with the files that turn speech into text. Speaking comes on by itself once
    /// they are there, since that is what they were fetched for, and goes off with them.
    private func take(_ step: TowerTalkMethod.Params.SpeechStep) async -> String? {
        switch step {
        case .get:
            speech.get { [weak self] in Task { @MainActor in self?.settings.talkVoice = true } }
            return nil
        case .cancel:
            await speech.cancel()
            return nil
        case .remove:
            settings.talkVoice = false
            stopListening()
            tell { $0.closes = true }
            return await speech.remove()
        }
    }

    /// The window's app, while the user practises there and it waits for the shortcut.
    private var practice: (id: Int, continuation: CheckedContinuation<TalkOpenMethod.Key?, Never>)?
    private var practices = 0
    private var practisedAt = ContinuousClock.Instant?.none
    private var pendingPractice: [TalkOpenMethod.Key] = []

    /// Waits for the next thing that happens to the shortcut's keys, which then don't open the bar.
    func practise(isOver: Bool, timeout: Duration = .seconds(20)) async -> TalkOpenMethod.Key? {
        endPractice(with: nil)
        practisedAt = isOver ? nil : .now
        guard !isOver else {
            pendingPractice = []
            return nil
        }
        if !pendingPractice.isEmpty { return pendingPractice.removeFirst() }
        practices += 1
        let id = practices
        return await withCheckedContinuation { continuation in
            practice = (id, continuation)
            Task {
                try? await Task.sleep(for: timeout)
                if self.practice?.id == id { self.endPractice(with: nil) }
            }
        }
    }

    private func endPractice(with key: TalkOpenMethod.Key?) {
        guard let practice else { return }
        self.practice = nil
        practisedAt = .now
        practice.continuation.resume(returning: key)
    }

    /// Hands the keys to the practice page; false when nobody practises. Between two questions of the page
    /// they are kept for the next.
    private func practises(_ key: TalkOpenMethod.Key) -> Bool {
        if practice != nil {
            endPractice(with: key)
            return true
        }
        guard let practisedAt, .now - practisedAt < .seconds(1) else { return false }
        pendingPractice.append(key)
        return true
    }

    /// Takes in that the keys of the shortcut went down: opens the bar, or closes it when it has the focus,
    /// and has it listen while they are held if the user speaks to it. Where it is to listen all the time, one
    /// press starts that and the next one stops it. Keys an agent sent just now don't turn on the microphone, and
    /// don't take the keyboard while a request is being done.
    func pressed(at time: Double? = nil) async throws {
        if practises(.pressed) { return }
        let press = presses.press(at: time ?? BarPresses.now)
        if isListening { return stopListening() }
        if let lacks = lacksForSpeech { return try await toggle(lacks: lacks) }
        let listens = settings.talkVoice && !OwnUI.keyboard.hasTyped(within: .milliseconds(500))
        if listens, settings.talkAlways { return try await listen() }
        if !listens, settings.talkVoice, isUp, isWorking { return }
        try await toggle(press: listens ? press : nil)
    }

    /// Does what a key does of which only the press is told: starts or stops the listening where the bar listens
    /// all the time, and opens the bar for typing or closes it otherwise.
    func pressedOnce() async throws {
        isListening || settings.talkVoice && settings.talkAlways ? try await pressed() : try await toggle()
    }

    /// Brings the bar up beside the window the user is in, without the keyboard, and has it listen to one request
    /// after another.
    private func listen() async throws {
        try checkIsOn()
        guard let folder = speechFolder else { return }
        try await readyThinker()
        try await inTurn {
            guard let window = await BarWindow(appID: self.appID) else {
                throw RPCError(code: RPCErrorCode.failed, message: await BarWindow.problem() ?? "The windows on this desktop can't be told.")
            }
            guard await self.isReady() else { throw RPCError(code: RPCErrorCode.failed, message: "The bar didn't start.") }
            await self.prepare(window)
            if let now = try await window.front() { self.front = now } else if !self.isUp { self.front = nil }
            self.opening += 1
            (self.isUp, self.isListening) = (true, true)
            let (id, front, keys) = (self.opening, self.front, await LinuxShortcuts.shared.keys(of: .ask))
            let catches = await EscapeKey.shared.take { Task { @MainActor in self.escapePressed() } }
            guard self.isListening else { return await EscapeKey.shared.release() }
            self.tell {
                ($0.closes, $0.stopsListening) = (false, false)
                $0.opening = self.described(id, front, keys)
                $0.listens = .init(microphone: self.settings.talkMicrophone, folder: folder, keys: keys ?? (catches ? "Escape" : nil))
            }
            self.refreshApps()
            _ = await window.showAside(over: front)
            self.tell { $0.placed = id }
            self.letInputThrough()
        }
    }

    /// Has the bar do what Escape does while it listens, and drops what waits for the user to let go of the keys.
    private func escapePressed() {
        dropWaiting()
        tell { $0.escapes = true }
    }

    /// Has the bar listen no longer.
    private func stopListening() {
        guard isListening else { return }
        tell { ($0.listens, $0.stopsListening) = (nil, true) }
        stoppedListening()
    }

    /// Takes in that the bar listens no longer.
    private func stoppedListening() {
        isListening = false
        Task { await EscapeKey.shared.release() }
    }

    private func described(_ id: Int, _ front: BarWindow.Front?, _ keys: String?, request: String? = nil, lacks: TowerState.Talk.Speech.Standing? = nil) -> TowerBarMethod.Opening {
        .init(id: id, app: front?.pid.map(String.init), name: front?.name, isDryRun: settings.dryRun, request: request, keys: keys, lacks: lacks)
    }

    /// Takes in that they came up again.
    func released(at time: Double? = nil) {
        if practises(.released) { return }
        guard let press = presses.release(at: time ?? BarPresses.now), press == toldPress else { return }
        tell { $0.released = press }
    }

    /// Takes in that nobody will say when the keys come up: a bar that listens to them closes and drops what it
    /// heard, since the user may not have finished.
    func lostKeys() {
        if practises(.released) { return }
        guard let press = presses.release(), press == toldPress else { return }
        tell { $0.closes = true }
    }

    /// What the bar is told of a press; nil once its keys are up.
    private func told(of press: Int?, wasOpen: Bool, isAside: Bool = false) -> TowerBarMethod.Press? {
        guard let press, let ago = presses.held(press), let folder = speechFolder else { return nil }
        toldPress = press
        return .init(number: press, ago: ago, wasOpen: wasOpen, isAside: isAside, microphone: settings.talkMicrophone, folder: folder)
    }

    /// Opens the bar over the window the user is in, or closes it when it has the focus, as a short press of
    /// its shortcut does. Says why when it can't. `lacks` is what the user can't speak without.
    func toggle(fromPanel: Bool = false, press: Int? = nil, request: String? = nil, lacks: TowerState.Talk.Speech.Standing? = nil) async throws {
        try checkIsOn()
        guard !isUnlocking else { return }
        guard !isListening else {
            if request == nil { return }
            throw RPCError(code: RPCErrorCode.failed, message: "The bar is listening. Say it, or stop the listening first.")
        }
        try await readyThinker()
        try await inTurn { try await self.open(fromPanel: fromPanel, press: press, request: request, lacks: lacks) }
    }

    /// Throws while the user has the bar turned off, and sees to it that it runs.
    private func checkIsOn() throws {
        guard settings.talkBar else {
            throw RPCError(code: RPCErrorCode.failed, message: "The bar is turned off. Turn it on in \(HarnessProduct.displayName)'s window, on the page Talk.")
        }
        update()
    }

    /// Tries what works out other requests again when it couldn't be used, before the bar comes up.
    private func readyThinker() async throws {
        guard thinkerProblem != nil, !isUp, !isUnlocking else { return }
        isUnlocking = true
        await refreshThinker(asks: !isLeftLocked)
        isUnlocking = false
    }

    private func prepare(_ window: BarWindow) async {
        guard !isPrepared else { return }
        await window.prepare()
        isPrepared = true
    }

    private func open(fromPanel: Bool, press: Int?, request: String?, lacks: TowerState.Talk.Speech.Standing?) async throws {
        guard let window = await BarWindow(appID: appID) else {
            throw RPCError(code: RPCErrorCode.failed, message: await BarWindow.problem() ?? "The windows on this desktop can't be told.")
        }
        if request == nil, isUp, try await window.holder() == .bar {
            let press = told(of: press, wasOpen: true)
            return tell { press == nil ? ($0.closes = true) : ($0.press = press) }
        }
        if press != nil, isUp, isWorking {
            guard let press = told(of: press, wasOpen: false, isAside: true) else { return }
            return tell { $0.press = press }
        }
        guard await isReady() else { throw RPCError(code: RPCErrorCode.failed, message: "The bar didn't start.") }
        await prepare(window)
        let id = try await prepareOpening(window, fromPanel: fromPanel)
        let keys = await LinuxShortcuts.shared.keys(of: .ask)
        let told = told(of: press, wasOpen: false)
        tell {
            $0.closes = false
            $0.press = told
            $0.opening = described(id, front, keys, request: request, lacks: lacks)
        }
        refreshApps()
        if told != nil { readLabels() }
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
        (isUp, isWorking) = (true, false)
        return opening
    }

    private static let ended = RPCError(code: RPCErrorCode.failed, message: "The bar ended as it was opened. Try again.")

    /// Waits a moment for a bar that is just starting.
    private func isReady() async -> Bool {
        let deadline = ContinuousClock.now + .seconds(4)
        while waiter == nil, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        return pass != nil && (waiter != nil || pass?.hasControl == true)
    }

    /// Does what the bar says it needs, and answers once it is done, with whether real input is kept out and the
    /// window the user is in when it asked for that.
    func say(_ params: TowerBarSayMethod.Params, context: RequestContext) async throws -> TowerBarSayMethod.Result {
        guard let pass else { throw BarPass.refusal }
        try pass.checkControl(context.caller, context.connection)
        guard params.opening == opening else { return .init(isGuarded: false) }
        switch params.event {
        case .gotFocus: await inTurn { await self.gotFocus() }
        case .lostFocus: await inTurn { await self.lostFocus() }
        case .working:
            isWorking = true
            await inTurn { await self.giveFocusBack() }
        case .rests: isWorking = false
        case .needsFocus:
            if !isWorking { helper.questions.refuse(onlyPersons: true) }
            await inTurn { await self.takeFocus() }
        case .stopped: await HeldKeys.shared.drop()
        case .closed:
            (isUp, isWorking) = (false, false)
            await HeldKeys.shared.drop()
            stoppedListening()
            helper.questions.refuse(onlyPersons: true)
            await inTurn { await self.closed() }
        case .speaks, .looks:
            await lookAgain()
            if params.event == .speaks { readLabels(always: true) }
            return .init(isGuarded: isShut, app: front?.pid.map(String.init), name: front?.name)
        case .stoppedListening: stoppedListening()
        case .handsBack: await inTurn { await self.handBack() }
        }
        return .init(isGuarded: isShut)
    }

    /// Notes which window the user is in now, unless that is the bar.
    private func lookAgain() async {
        guard let window = await BarWindow(appID: appID), (try? await window.holder()) != .bar else { return }
        front = try? await window.front()
    }

    /// Gives the window the user was in the focus back after a click in the bar.
    private func handBack() async {
        guard let window = await BarWindow(appID: appID), (try? await window.holder()) == .bar else { return }
        if let front { _ = await window.giveFocus(to: front) }
        letInputThrough()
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
        guard isUp, !isListening, takesBack(from: taker) else { return letInputThrough() }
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
    /// since the request may need it and the bar takes no keys now. A later part of the same request leaves
    /// the focus where the first ones put it.
    private func giveFocusBack() async {
        guard let window = await BarWindow(appID: appID) else { return }
        if !isShut, let holder = try? await window.holder(), holder != .bar { return }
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

    /// Tells the bar what the window in front shows to be pressed, unless the user's rules keep it out of
    /// that app. With `always` it is told too when there are none.
    private func readLabels(always: Bool = false) {
        guard let pid = front?.pid, case .success(let policy) = helper.policy.current() else {
            if always { tell { $0.labels = [] } }
            return
        }
        let opening = opening
        Task {
            let isBlocked = policy.access(await AppLookup.names(for: String(pid)) + [self.front?.name]) == .blocked
            let labels = isBlocked ? [] : await WindowLabels.short(of: pid)
            if always || !labels.isEmpty, self.isUp, self.opening == opening { self.tell { $0.labels = labels } }
        }
    }

    private func refreshApps() {
        Task {
            let known = await AppLookup.known().map { TowerBarMethod.App(name: $0.name, id: $0.id, isRunning: $0.isRunning) }
            self.tell { $0.apps = known }
        }
    }

    /// Tells the bar what works out the requests Otto doesn't know, with the model's key. A locked keyring
    /// asks the user only with `asks`.
    private func refreshThinker(asks: Bool = false) async {
        let (kind, model, tool) = (settings.talkThinker, settings.talkModel, settings.talkToolModel)
        var thinker = TowerBarMethod.Thinker(kind: kind.rawValue, model: tool)
        if kind == .model { thinker = await self.thinker(at: model.address, model: model.name, asks: asks) }
        guard kind == settings.talkThinker, model == settings.talkModel, tool == settings.talkToolModel else { return }
        thinkerProblem = thinker.problem
        tell { $0.thinker = thinker }
    }

    /// The model at `address` with its key from the keyring, or with why there is none.
    private func thinker(at address: String, model: String, asks: Bool) async -> TowerBarMethod.Thinker {
        var thinker = TowerBarMethod.Thinker(kind: TalkThinkerKind.model.rawValue, address: address, model: model)
        let provider = AIProvider.at(address)
        let name = provider == .local ? "your server" : provider.name
        switch await secrets.standing(of: address) {
        case .none where provider != .local:
            thinker.problem = "There is no key for \(name) in the keyring. Connect again on the page Talk in \(HarnessProduct.displayName)'s window."
        case .none: break
        case .locked where !asks: thinker.problem = Self.locked(name)
        case .locked, .readable:
            thinker.key = (try? await secrets.key(for: address)) ?? ""
            isLeftLocked = thinker.key.isEmpty
            if thinker.key.isEmpty { thinker.problem = Self.locked(name) }
        }
        return thinker
    }

    private static func locked(_ name: String) -> String {
        "The keyring is locked, so the key for \(name) can't be read. Press Connect on the page Talk in \(HarnessProduct.displayName)'s window to unlock it."
    }

    /// The models at an address, asked for with the key the user typed, which is kept once the address has
    /// taken it, or with the one kept for that address.
    func models(_ params: TowerModelsMethod.Params) async -> TowerModelsMethod.Result {
        let address = Self.trimmed(params.address)
        let typed = Self.trimmed(params.key ?? "")
        do {
            let problem = await secrets.problem()
            if !typed.isEmpty, let problem { return .init(problem: problem) }
            if typed.isEmpty, !params.isAsked, await secrets.standing(of: address) == .locked { return .init(problem: "The keyring is locked. Press Connect to unlock it.") }
            let kept = typed.isEmpty && problem == nil ? try await secrets.key(for: address) : nil
            let key = kept ?? typed
            guard !key.isEmpty || AIProvider.at(address) == .local else { return .init(problem: "There is no key for this in the keyring. Type it first.") }
            let models = try await ModelThinker.models(address: address, key: key)
            if !typed.isEmpty { try await secrets.keep(typed, for: address) }
            keys = nil
            if settings.talkThinker == .model, settings.talkModel.address == address, !typed.isEmpty || thinkerProblem != nil { await refreshThinker(asks: params.isAsked) }
            return .init(models: models)
        } catch {
            return .init(problem: Self.words(for: error))
        }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func words(for error: any Error) -> String { (error as? RPCError)?.message ?? (error as? any LocalizedError)?.errorDescription ?? "\(error)" }

    /// Changes the bar's settings, and says what went wrong when something did.
    func change(_ params: TowerTalkMethod.Params) async -> String? {
        var problem: String?
        do {
            if let address = params.forgets { try await forget(Self.trimmed(address)) }
            if let pick = params.pick { try take(pick) }
        } catch {
            problem = Self.words(for: error)
        }
        if params.pick != nil || params.forgets != nil {
            isLeftLocked = false
            await refreshThinker()
        }
        if let speaks = params.speaks { settings.talkVoice = speaks }
        if let always = params.always { settings.talkAlways = always }
        if let microphone = params.microphone { settings.talkMicrophone = microphone }
        if let step = params.speech, let why = await take(step) { problem = why }
        if let isOn = params.isOn { await turn(on: isOn, asksForKeys: params.asksForKeys ?? true) } else if params.asksForKeys == true { await askForKeys(anew: true) }
        if !settings.talkBar || !settings.talkVoice || !settings.talkAlways { stopListening() }
        if params.opens || params.asks != nil {
            do {
                try await toggle(fromPanel: true, request: params.asks)
            } catch {
                problem = Self.words(for: error)
            }
        }
        return problem
    }

    /// Forgets the key for `address`, and stops using the models there.
    private func forget(_ address: String) async throws {
        defer { keys = nil }
        try await secrets.keep("", for: address)
        if settings.talkThinker == .model, settings.talkModel.address == address { settings.talkThinker = .none }
    }

    /// Takes over what the user picked to work out other requests.
    private func take(_ pick: TowerTalkMethod.Params.Pick) throws {
        guard let kind = TalkThinkerKind(rawValue: pick.thinker) else { throw RPCError(code: RPCErrorCode.invalidParams, message: "There is no such AI to pick.") }
        let (address, model) = (Self.trimmed(pick.address), Self.trimmed(pick.model))
        switch kind {
        case .none: break
        case .claudeCode, .openCode, .codex: settings.talkToolModel = model
        case .model:
            _ = try ModelThinker(address: address, key: "", model: model)
            settings.talkModel = (address, model)
        }
        if let provider = pick.provider { settings.talkProvider = provider }
        settings.talkThinker = kind
    }

    /// Turns the bar on, which asks the user for its shortcut, or off, which lets go of it. Without the
    /// shortcut it stays on, for the panel's button and `otto ask`.
    private func turn(on isOn: Bool, asksForKeys: Bool) async {
        settings.talkBar = isOn
        update()
        guard isOn else { return await LinuxShortcuts.shared.drop(.ask) }
        if asksForKeys { await askForKeys(anew: false) }
    }

    /// Has the desktop ask the user for the shortcut, unless the bar has it. With `anew` it lets go of the
    /// keys first, since a desktop doesn't ask again for a shortcut it knows.
    private func askForKeys(anew: Bool) async {
        guard await LinuxShortcuts.canBind() else { return }
        if anew { await LinuxShortcuts.shared.drop(.ask) }
        guard await !LinuxShortcuts.shared.isBound(.ask) else { return }
        _ = try? await LinuxShortcuts.shared.bind(.ask)
        if !settings.talkBar { await LinuxShortcuts.shared.drop(.ask) }
    }

    /// The bar as the panel and the window show it, with where there are keys when `withKeys` says so.
    func state(withKeys: Bool = false) async -> TowerState.Talk {
        if unavailable.map({ Date().timeIntervalSince($0.asked) > 5 }) ?? true { unavailable = (await BarWindow.problem(), Date()) }
        if withKeys, keys.map({ Date().timeIntervalSince($0.asked) > 5 }) ?? true {
            let problem = await secrets.problem()
            keys = (problem == nil ? await secrets.addresses() : [], problem, Date())
        }
        let isInstalled = FileManager.default.isExecutableFile(atPath: executable)
        let problem = settings.talkBar ? await LinuxShortcuts.shared.askProblem(command: helper.variant.commandName) : nil
        Task { await LinuxShortcuts.shared.readOwners() }
        var speech = speechState
        if speech?.isAlways == true, await EscapeKey.waitsForLogin() { speech?.escapeWaitsForLogin = true }
        return TowerState.Talk(
            isOn: settings.talkBar, keys: await LinuxShortcuts.shared.keys(of: .ask), suggestedKeys: LinuxShortcut.ask.suggestedKeys,
            unavailable: isInstalled ? unavailable?.reason : "The panel app isn't installed.", thinker: settings.talkThinker.rawValue,
            provider: settings.talkProvider, address: settings.talkModel.address, model: settings.talkThinker == .model ? settings.talkModel.name : settings.talkToolModel,
            keptKeys: withKeys ? keys?.kept ?? [] : [], keyProblem: withKeys ? keys?.problem : nil, shortcutProblem: problem, speech: speech,
            canAskForKeys: await LinuxShortcuts.shared.canAsk()
        )
    }
}
