import CGtk
import Foundation
import HarnessClient
import HarnessProtocol
import Observation

/// The apps on this computer as the helper last told them, for the main actor and the session's thread.
final class BarApps: @unchecked Sendable {
    private let lock = NSLock()
    private var known: [KnownApp] = []

    var all: [KnownApp] {
        get { lock.withLock { known } }
        set { lock.withLock { known = newValue } }
    }
}

/// What was picked to work out requests and can't now, which says why when it is asked.
final class UnreadyThinker: Thinker {
    private struct Problem: LocalizedError {
        let text: String
        var errorDescription: String? { text }
    }

    let name: String
    let takesPictures = false
    private let problem: Problem

    init(name: String, problem: String) {
        (self.name, self.problem) = (name, Problem(text: problem))
    }

    func prepare() {}
    func ask(_ message: String, picture: String?, startsAnew: Bool, hear: (String) throws -> Void) throws { throw problem }
    func cancel() {}
}

/// The bar the user asks Otto things in, as on the Mac: an app of its own that the helper starts and
/// tells when to open, and where. It types nothing into other apps itself; what is asked goes to the
/// helper as the person's.
@MainActor
final class Bar {
    private let client: BarClient
    private let model: TalkModel
    private let session: TalkSession
    private let apps = BarApps()
    private let view: BarView
    private let queue = DispatchQueue(label: "otto.talk", qos: .userInitiated)
    private var thinker: TowerBarMethod.Thinker?
    private var opening = 0
    private var isShown = false
    private var isHiding = false
    private let keeper = SpeechKeeper()
    private let hold: HoldToSpeak
    /// The press of the shortcut that is or was listened to.
    private var press: TowerBarMethod.Press?
    private var closing: Task<Void, Never>?
    private weak var speech: SpeechListener?
    /// What the window in front shows to be pressed, as far as the helper has told.
    private var labels: [String] = []

    /// What always listens, while it does.
    private var listener: AlwaysListener?
    private let front: FrontApp
    /// The shortcut's keys, as people write them.
    private var keys: String?
    /// Whether only the longer answer is left to be seen.
    private var isAlone = false
    /// The phase as last taken in.
    private var seen: TalkModel.Phase?
    /// Whether something was being done then.
    private var wasWorking = false

    /// The names that may come up in what is said now.
    private var names: [String] { ExpectedNames.picked(apps: apps.all, front: front.now.name, labels: labels) }

    /// How long the bar stays once a request is done.
    private static let lingers: Duration = .seconds(1.6)

    /// The app's one bar.
    private static var shown: Bar?

    /// Runs the bar's app until the helper that started it is gone.
    nonisolated static func main() {
        guard let client = BarClient() else {
            FileHandle.standardError.write(Data("The bar is started by \(HarnessProduct.displayName)'s helper.\n".utf8))
            exit(2)
        }
        let app = unsafe gtk_application_new("\(client.variant.linuxAppID).Bar", GApplicationFlags(rawValue: 1 << 5))!
        let place = Int(bitPattern: UnsafeMutableRawPointer(app))
        unsafe Gtk.connect(UnsafeMutableRawPointer(app), "activate") {
            MainActor.assumeIsolated {
                guard shown == nil, let raw = unsafe UnsafeMutableRawPointer(bitPattern: place) else { return }
                let app = unsafe raw.assumingMemoryBound(to: GtkApplication.self)
                MainLoop.adoptMainActor()
                unsafe g_application_hold(Gtk.cast(app))
                shown = unsafe Bar(app: app, client: client)
            }
        }
        _ = unsafe g_application_run(Gtk.cast(app), 0, nil)
    }

    private init(app: UnsafeMutablePointer<GtkApplication>, client: BarClient) {
        self.client = client
        let (apps, queue) = (apps, queue)
        let session = TalkSession(connect: { try client.person() }, apps: { apps.all })
        self.session = session
        let current = CurrentOpening()
        self.current = current
        let front = FrontApp(client, current)
        self.front = front
        model = TalkModel { request, app, isCancelled in
            await client.say(.working, opening: current.id)
            let outcome = await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: session.run(request, app: app, isCancelled: isCancelled)) }
            }
            await front.lookAgain()
            return outcome
        }
        model.apps = { apps.all }
        model.hasCards = true
        model.front = { front.now }
        hold = HoldToSpeak(model)
        var closeCard: () -> Void = {}
        view = unsafe BarView(app: app, model: model) { closeCard() }
        closeCard = { [weak self] in self?.closeCard() }
        view.onEscape = { [weak self] in self?.escape() }
        view.onClick = { [weak self] in self?.handBack() }
        view.pill.onClose = { [weak self] in self?.close() }
        view.pill.onPress = { [weak self] in self?.handBack() }
        view.card.onPress = { [weak self] in self?.handBack() }
        view.pill.onStop = { [weak self] in self?.say(.stopped) }
        view.onActive = { [weak self] in self?.activeChanged() }
        hold.isModifierHeld = { [weak view] in view?.isModifierHeld }
        view.onHidden = { [weak self] in self?.hidden() }
        watch()
        client.listen({ [weak self] in self?.take($0) }, ended: { exit(0) })
    }

    /// The opening requests are run for, read off the main actor.
    fileprivate final class CurrentOpening: @unchecked Sendable {
        private let lock = NSLock()
        private var number = 0
        var id: Int {
            get { lock.withLock { number } }
            set { lock.withLock { number = newValue } }
        }
    }
    private let current: CurrentOpening

    /// Does what the helper wants.
    private func take(_ result: TowerBarMethod.Result) {
        if let known = result.apps { apps.all = known.map { KnownApp(name: $0.name, id: $0.id, isRunning: $0.isRunning) } }
        if result.opening != nil { labels = [] }
        if let labels = result.labels {
            self.labels = labels
            front.hasLabels = true
            speech?.expect(names)
        }
        if let thinker = result.thinker { choose(thinker) }
        if result.released != nil, result.released == press?.number { letGo() }
        if let awaits = result.awaitsKeys {
            view.pill.awaitsKeys = awaits
            draw()
        }
        if result.stops { model.stop() }
        if result.closes { close() }
        if result.stopsListening { stopListening() }
        if result.escapes == true, listener != nil { escape() }
        if let opening = result.opening { open(opening, isPressed: result.press != nil, isAside: result.listens != nil) }
        if let listens = result.listens { listen(always: listens) }
        if let press = result.press { listen(press) }
        if result.press != nil, result.released == press?.number { letGo() }
        if result.placed == opening, isShown { view.reveal() }
    }

    /// Sets up what works out the requests Otto doesn't know.
    private func choose(_ wanted: TowerBarMethod.Thinker) {
        guard wanted != thinker else { return }
        thinker = wanted
        guard let made = Self.make(wanted) else {
            session.use(nil)
            model.thinking = nil
            return
        }
        session.use(made)
        let (client, session, queue, current) = (client, session, queue, current)
        let front = front
        model.thinking = (made.name, { task, step, isCancelled in
            await client.say(.working, opening: current.id)
            let outcome = await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: session.think(task, step: step, isCancelled: isCancelled)) }
            }
            await front.lookAgain()
            return outcome
        }, { session.cancelThinking() })
    }

    /// The thinker the settings ask for; nil for none and for a tool that isn't there.
    static func make(_ wanted: TowerBarMethod.Thinker) -> (any Thinker)? {
        if let problem = wanted.problem { return UnreadyThinker(name: wanted.model, problem: problem) }
        let folder = URL(fileURLWithPath: HarnessPaths.logsDirectory()).appendingPathComponent("talk", isDirectory: true)
        switch wanted.kind {
        case "claudeCode": return CodingAgentThinker.find().map { CodingAgentThinker(program: $0, model: "haiku", directory: folder) }
        case "openCode": return OpenCodeThinker.find().map { OpenCodeThinker(program: $0, model: wanted.model, directory: folder) }
        case "codex": return CodexThinker.find().map { CodexThinker(program: $0, model: wanted.model, directory: folder) }
        case "model": return try? ModelThinker(address: wanted.address, key: wanted.key, model: wanted.model)
        default: return nil
        }
    }

    /// Listens while the keys are down, also while a request is being done.
    private func listen(_ press: TowerBarMethod.Press) {
        guard isShown, !isHiding else { return }
        self.press = press
        closing?.cancel()
        view.pill.canListen = true
        let speech = SpeechListener(keeper, folder: press.folder)
        self.speech = speech
        hold.press(speech, from: press.microphone, already: .milliseconds(press.ago))
        speech.expect(names)
        guard press.isAside else { return }
        labels = []
        Task { [front] in await front.look(.speaks) }
    }

    /// The keys came up. A short press leaves the bar for typing, closes it when it was open, or gives it the keyboard
    /// when it was only beside the app. After speaking, the app has the keyboard for what is still being done.
    private func letGo() {
        defer { press = nil }
        guard hold.letGo() else { return model.isWorking ? say(.working) : () }
        if press?.wasOpen == true { close() } else if press?.isAside == true { say(.needsFocus) }
    }

    /// Listens to one request after another until `stopListening`.
    private func listen(always wanted: TowerBarMethod.Listening) {
        guard isShown, !isHiding, listener == nil else { return }
        hold.cancel()
        model.listenAlways()
        guard model.isAlwaysListening else { return say(.stoppedListening) }
        view.pill.stopHint = SpeechTexts.stops(wanted.keys)
        view.pill.canListen = true
        let listener = AlwaysListener(keeper, folder: wanted.folder, outlets: .init(
            names: { [weak self] in await self?.namesNow() ?? [] },
            heard: { [weak self] in self?.model.hear($0) },
            paused: { [weak self] in self?.model.submit(heard: $0) },
            stands: { [weak self] in self?.take($0) },
            ended: { [weak self] in self?.stopListening(because: $0.localizedDescription) }
        ))
        self.listener = listener
        listener.start(from: wanted.microphone)
        draw()
    }

    /// Takes in how the microphone that always listens stands.
    private func take(_ sound: TalkSound) {
        if case .awaited(let source) = sound { model.awaitSound(from: source) } else { model.soundCame() }
    }

    /// The names that may come up in what the user begins to say, in the app that is in front now.
    private func namesNow() async -> [String] {
        labels = []
        await front.look(.speaks, waits: .milliseconds(200))
        return names
    }

    /// Ends the listening to one request after another, with a reason when it wasn't the user who did. Only a
    /// longer answer stays then, or the reason, neither with the keyboard.
    private func stopListening(because reason: String? = nil) {
        guard let listener else { return }
        self.listener = nil
        listener.stop()
        view.pill.isAside = reason != nil
        isAlone = reason == nil
        model.stopAlwaysListening(because: reason)
        say(.stoppedListening)
        if reason == nil, model.card == nil { hide() }
    }

    /// What Escape does: while the bar always listens it stops what is being done first.
    private func escape() { listener == nil ? close() : model.isWorking ? model.stop() : stopListening() }

    private func closeCard() {
        model.closeCard()
        if !isPillShown { hide() }
    }

    /// Whether the card says all that the bar would.
    private var isPillShown: Bool {
        guard listener == nil else { return true }
        if case .answered(let said) = model.phase, said == model.card?.headline { return false }
        return !isAlone
    }

    /// Gives the user's app the keyboard back after a click in a bar that is only beside it. What was copied has
    /// to be on its way before, which only the window with the keyboard may do.
    private func handBack() {
        guard listener != nil || !isPillShown || view.pill.isAside else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            if self.isShown, !self.isHiding { self.say(.handsBack) }
        }
    }

    /// Shows what the model says.
    private func draw() {
        view.pill.render(model)
        view.show(model.card, isAlone: !isPillShown, hint: SpeechTexts.asksMore(isAlways: listener != nil, keys: keys))
    }

    /// Comes up for the window the helper found, without the keyboard when it `isAside`. A question that is still
    /// open stays when the user is about to answer it by speaking.
    private func open(_ opening: TowerBarMethod.Opening, isPressed: Bool, isAside: Bool) {
        closing?.cancel()
        (keys, isAlone, seen) = (opening.keys, false, nil)
        front.now = (opening.app, opening.name)
        view.pill.isAside = false
        self.opening = opening.id
        current.id = opening.id
        var isAnswering = false
        if isPressed, isShown, case .choosing = model.phase { isAnswering = true }
        if !isAnswering { model.open(app: opening.app, named: opening.name) }
        view.pill.canListen = isPressed
        view.pill.awaitsKeys = false
        view.pill.isDryRun = opening.isDryRun == true
        draw()
        view.pill.takesKeys = true
        (isShown, isHiding) = (true, false)
        view.show(isAside: isAside)
        if model.isWorking { say(.working) }
        if let request = opening.request {
            model.text = request
            model.submit()
        } else if let lacks = opening.lacks {
            model.listen()
            model.stopListening(because: SpeechTexts.lacks(lacks))
        }
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.prepare() }
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if self.isShown, self.opening == opening.id { self.view.reveal() }
        }
    }

    private func close() {
        letGoOfAll()
        hide()
    }

    /// Ends all that is said and done, and takes the longer answer away.
    private func letGoOfAll() {
        closing?.cancel()
        stopListening()
        hold.cancel()
        model.stop()
        model.closeCard()
    }

    /// Takes the window away. That it loses the focus as it goes isn't told apart from its closing.
    private func hide() {
        isHiding = true
        view.hide()
    }

    /// The window is gone, by the bar itself or by the compositor.
    private func hidden() {
        guard isShown else { return }
        isShown = false
        letGoOfAll()
        say(.closed)
    }

    private func activeChanged() {
        guard isShown, !isHiding else { return }
        say(view.isActive ? .gotFocus : .lostFocus)
    }

    private func say(_ event: TowerBarSayMethod.Event) {
        let (client, opening) = (client, opening)
        Task {
            let isGuarded = await client.say(event, opening: opening)
            if self.opening == opening { self.view.pill.takesKeys = isGuarded }
        }
    }

    private func watch() {
        withObservationTracking {
            _ = (model.phase, model.sound, model.tooEarly, model.steps, model.appName, model.text, model.card, model.told, model.isAlwaysListening)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.changed()
                self?.watch()
            }
        }
    }

    /// Shows what the model says, asks for the keyboard when there is something to put right, and closes
    /// the bar once a request is done, but neither while the user speaks.
    private func changed() {
        draw()
        if wasWorking, !model.isWorking, isShown { say(.rests) }
        wasWorking = model.isWorking
        guard isShown, model.phase != seen else { return }
        seen = model.phase
        closing?.cancel()
        if listener != nil { return goOnListening() }
        switch model.phase {
        case .waiting, .listening, .working, .thinking: break
        case .failed, .unknown, .choosing: if !view.pill.isAside { afterSpeaking { $0.say(.needsFocus) } }
        case .done: linger("") { $0.leave() }
        case .answered(let said): linger(said) { $0.leave() }
        }
    }

    /// Shows that it listens again, a while after a request.
    private func goOnListening() {
        switch model.phase {
        case .waiting, .listening, .working, .thinking, .choosing: break
        case .done: linger("") { $0.model.rest() }
        case .answered(let said), .failed(let said), .unknown(let said): linger(said) { $0.model.rest() }
        }
    }

    /// Does what follows once what was `said` has been there for long enough to be read.
    private func linger(_ said: String, _ then: @escaping @MainActor (Bar) -> Void) {
        afterSpeaking(at: .now + Self.lingers + .milliseconds(60 * said.count), then)
    }

    /// Does what follows at `time`, or once the user has finished speaking when that is later, unless something else
    /// happens first.
    private func afterSpeaking(at time: ContinuousClock.Instant = .now, _ then: @escaping @MainActor (Bar) -> Void) {
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(until: time, clock: .continuous)
            while !Task.isCancelled, self?.hold.isBusy == true { try? await Task.sleep(for: .milliseconds(50)) }
            if !Task.isCancelled, let self { then(self) }
        }
    }

    /// Goes, now that a request is done, but for a longer answer.
    private func leave() {
        guard model.card != nil else { return hide() }
        isAlone = true
        draw()
    }
}

/// The app the user is in, as the helper last told.
@MainActor
private final class FrontApp {
    var now: (app: String?, name: String?) = (nil, nil)
    /// Whether the helper has told what the window shows since it was last asked.
    var hasLabels = false
    private let client: BarClient
    private let opening: Bar.CurrentOpening

    init(_ client: BarClient, _ opening: Bar.CurrentOpening) { (self.client, self.opening) = (client, opening) }

    /// Asks the helper, and with `waits` for what the window shows too, but not for longer.
    func look(_ event: TowerBarSayMethod.Event, waits: Duration = .zero) async {
        hasLabels = false
        let deadline = ContinuousClock.now + waits
        guard let told = await client.ask(event, opening: opening.id) else { return }
        now = (told.app, told.name)
        while !hasLabels, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// Asks once something has been done, which may have brought another app to the front.
    func lookAgain() async { await look(.looks) }
}
