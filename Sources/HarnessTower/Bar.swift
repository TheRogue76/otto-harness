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
    private var closing: Task<Void, Never>?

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
        model = TalkModel { request, app, isCancelled in
            await client.say(.working, opening: current.id)
            return await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: session.run(request, app: app, isCancelled: isCancelled)) }
            }
        }
        model.apps = { apps.all }
        view = unsafe BarView(app: app, model: model)
        view.onEscape = { [weak self] in self?.close() }
        view.onActive = { [weak self] in self?.activeChanged() }
        view.onHidden = { [weak self] in self?.hidden() }
        watch()
        client.listen({ [weak self] in self?.take($0) }, ended: { exit(0) })
    }

    /// The opening requests are run for, read off the main actor.
    private final class CurrentOpening: @unchecked Sendable {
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
        if let thinker = result.thinker { choose(thinker) }
        if result.stops { model.stop() }
        if result.closes { close() }
        if let opening = result.opening { open(opening) }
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
        model.thinking = (made.name, { task, step, isCancelled in
            await client.say(.working, opening: current.id)
            return await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: session.think(task, step: step, isCancelled: isCancelled)) }
            }
        }, { session.cancelThinking() })
    }

    /// The thinker the settings ask for; nil for none, for one that isn't there and for one the bar can't
    /// use on this system yet.
    private static func make(_ wanted: TowerBarMethod.Thinker) -> (any Thinker)? {
        switch wanted.kind {
        case "claudeCode":
            let folder = URL(fileURLWithPath: HarnessPaths.logsDirectory()).appendingPathComponent("talk", isDirectory: true)
            return CodingAgentThinker.find().map { CodingAgentThinker(program: $0, model: "haiku", directory: folder) }
        case "model": return try? ModelThinker(address: wanted.address, key: wanted.key, model: wanted.model)
        default: return nil
        }
    }

    private func open(_ opening: TowerBarMethod.Opening) {
        closing?.cancel()
        self.opening = opening.id
        current.id = opening.id
        model.open(app: opening.app, named: opening.name)
        view.render(model)
        view.takesKeys = true
        (isShown, isHiding) = (true, false)
        view.show()
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.prepare() }
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if self.isShown, self.opening == opening.id { self.view.reveal() }
        }
    }

    private func close() {
        closing?.cancel()
        model.stop()
        hide()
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
        closing?.cancel()
        model.stop()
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
            if self.opening == opening { self.view.takesKeys = isGuarded }
        }
    }

    private func watch() {
        withObservationTracking {
            _ = (model.phase, model.steps, model.appName, model.text)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.changed()
                self?.watch()
            }
        }
    }

    /// Shows what the model says, asks for the keyboard when there is something to put right, and closes
    /// the bar once a request is done.
    private func changed() {
        let isNew = view.render(model)
        guard isShown, isNew else { return }
        switch model.phase {
        case .waiting, .listening, .working, .thinking: break
        case .failed, .unknown, .choosing: say(.needsFocus)
        case .done, .answered:
            var lingers = Self.lingers
            if case .answered(let said) = model.phase { lingers += .milliseconds(60 * said.count) }
            closing?.cancel()
            closing = Task { [weak self] in
                try? await Task.sleep(for: lingers)
                if !Task.isCancelled { self?.hide() }
            }
        }
    }
}
