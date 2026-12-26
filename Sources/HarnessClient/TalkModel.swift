import Foundation
import Observation
import Synchronization

/// Whether a request has been stopped, as the thread that runs it asks.
private final class Cancellation: Sendable {
    private let cancelled = Mutex(false)
    var isCancelled: Bool { cancelled.withLock { $0 } }
    func cancel() { cancelled.withLock { $0 = true } }
}

/// What the talk bar shows and does: it takes a request, runs it when Otto knows it, and says what
/// came of it.
@MainActor
@Observable
public final class TalkModel {
    /// What the bar is doing.
    public enum Phase: Equatable, Sendable {
        /// Waiting for a request.
        case waiting
        /// Listening, with the words heard so far.
        case listening(String)
        /// Asking which of several apps a request means.
        case choosing([KnownApp])
        /// Running a request, as its lines.
        case working([String])
        /// A request being worked out by what is named, with the lines it has written so far.
        case thinking(String, [String])
        /// A request that was worked out, and what the user is told.
        case answered(String)
        /// A request that was done, and how long it took, in seconds.
        case done([String], seconds: Double)
        /// A request that didn't work, and why.
        case failed(String)
        /// A request Otto doesn't know.
        case unknown(String)
    }

    /// Runs a request in an app, given by its process, until the closure says it is cancelled.
    public typealias Runner = @Sendable (SpokenRequest, String, @escaping @Sendable () -> Bool) async -> TalkSession.Outcome

    /// Works out a request in an app, telling each line as it starts, until the second closure says it
    /// is cancelled; the flag says to stay in the background.
    public typealias Thinking = @Sendable (String, String, Bool, @escaping @Sendable (String) -> Void, @escaping @Sendable () -> Bool) async -> TalkSession.Outcome

    /// What works out the requests Otto doesn't know, by its name; nil for nothing.
    @ObservationIgnored public var thinking: (name: String, run: Thinking, cancel: () -> Void)?

    /// The apps on this computer, for a request that names one; with none, names go on as they were said.
    @ObservationIgnored public var apps: @MainActor () async -> [KnownApp] = { [] }

    /// What the user is typing.
    public var text = ""
    public private(set) var phase = Phase.waiting
    /// The app requests are for, as the bar names it.
    public private(set) var appName: String?

    @ObservationIgnored private var app: String?
    @ObservationIgnored private let run: Runner
    @ObservationIgnored private var last: SpokenRequest?
    /// A request waiting to hear which of the apps it means.
    @ObservationIgnored private var open: (request: SpokenRequest, asked: String, apps: [KnownApp])?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cancellation = Cancellation()

    public init(run: @escaping Runner) {
        self.run = run
    }

    /// Whether a request is running.
    public var isWorking: Bool {
        switch phase {
        case .working, .thinking: true
        default: false
        }
    }

    /// Gets ready for a request for the app with this process, the one in front.
    public func open(app: String?, named name: String?) {
        (self.app, appName) = (app, name)
        guard !isWorking else { return }
        open = nil
        text = ""
        phase = .waiting
    }

    /// Does what `text` asks.
    public func submit() {
        let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !asked.isEmpty, !isWorking else { return }
        if let open {
            if let app = KnownApp.picked(by: asked, from: open.apps) { return choose(app) }
            if ["cancel", "never mind", "nevermind", "neither", "none", "none of them", "no"].contains(SpokenRequest.asTyped(asked).lowercased()) {
                self.open = nil
                text = ""
                phase = .waiting
                return
            }
            guard SpokenRequest.understood(asked) != nil else {
                text = ""
                phase = .choosing(open.apps)
                return
            }
            self.open = nil
        }
        guard let request = SpokenRequest.understood(asked, after: last) else {
            return think(asked)
        }
        guard let named = request.app, request.lines.first?.contains("~") != true, request.app != "Finder" else { return start(request, asked: asked) }
        phase = .working(request.shown(app: named))
        text = ""
        let cancellation = Cancellation()
        self.cancellation = cancellation
        let apps = apps
        task = Task { [weak self] in
            let known = await apps()
            guard let self, !cancellation.isCancelled else { return }
            self.find(named, for: request, in: known, asked: asked)
        }
    }

    /// Goes on with a request once the apps are known: with the one it names, or by asking which.
    private func find(_ named: String, for request: SpokenRequest, in known: [KnownApp], asked: String) {
        let found = KnownApp.matching(named, in: request.quitsApp ? known.filter(\.isRunning) : known)
        switch found.count {
        case 0 where known.isEmpty: start(request, asked: asked)
        case 0:
            text = asked
            phase = .failed(request.quitsApp ? "\(named) isn't running." : "There is no app called \(named) on this computer.")
        case 1: start(request, in: found[0], asked: asked)
        default:
            let closest = Array(found.prefix(5))
            open = (request, asked, closest)
            phase = .choosing(closest)
        }
    }

    /// Goes on with the request that was waiting, with the app the user picked.
    public func choose(_ app: KnownApp) {
        guard let open else { return }
        self.open = nil
        start(open.request, in: app, asked: open.asked)
    }

    /// Runs a request, in the app it is about when it names one.
    private func start(_ request: SpokenRequest, in known: KnownApp? = nil, asked: String) {
        var request = request
        if let known { request.app = known.id }
        guard let target = request.app ?? app else {
            phase = .failed("No app is in front to do it in.")
            return
        }
        let shown = request.shown(app: known?.name)
        phase = .working(shown)
        text = ""
        let run = run
        let cancellation = Cancellation()
        self.cancellation = cancellation
        let started = ContinuousClock.now
        task = Task { [weak self] in
            let outcome = await run(request, target) { cancellation.isCancelled }
            guard let self, !cancellation.isCancelled else { return }
            if outcome.foundNothing, self.thinking != nil { return self.think(asked) }
            if outcome.succeeded { self.last = request }
            let took = (ContinuousClock.now - started) / .seconds(1)
            self.phase = outcome.succeeded ? .done(shown, seconds: took) : .failed(outcome.reply)
        }
    }

    /// Has a request Otto doesn't know worked out, when something is there to do it.
    private func think(_ asked: String) {
        guard let thinking else {
            phase = .unknown(asked)
            return
        }
        guard let app else {
            phase = .failed("No app is in front to do it in.")
            return
        }
        phase = .thinking(thinking.name, [])
        let cancellation = Cancellation()
        self.cancellation = cancellation
        let (request, inBackground) = SpokenRequest.background(asked)
        let step: @Sendable (String) -> Void = { [weak self] line in
            Task { @MainActor in
                guard let self, !cancellation.isCancelled, case .thinking(let name, let lines) = self.phase else { return }
                self.phase = .thinking(name, lines + [line])
            }
        }
        task = Task { [weak self] in
            let outcome = await thinking.run(request, app, inBackground, step) { cancellation.isCancelled }
            guard let self, !cancellation.isCancelled else { return }
            self.last = nil
            if outcome.succeeded { self.text = "" }
            self.phase = outcome.succeeded ? .answered(outcome.reply) : .failed(outcome.reply)
        }
    }

    /// Shows that the user is being listened to, with the words heard so far; not while a request runs.
    public func listen(heard: String = "") {
        guard !isWorking else { return }
        phase = .listening(heard)
    }

    /// Does what was heard; says so when it was nothing.
    public func submit(heard: String) {
        guard case .listening = phase else { return }
        text = SpokenRequest.asTyped(heard)
        guard !text.isEmpty else {
            phase = open.map { .choosing($0.apps) } ?? .failed("Nothing was heard.")
            return
        }
        submit()
    }

    /// Ends listening without a request, and says why when there is a reason.
    public func stopListening(because reason: String? = nil) {
        guard case .listening = phase else { return }
        phase = reason.map(Phase.failed) ?? open.map { .choosing($0.apps) } ?? .waiting
    }

    /// Stops the request that is running, after the line it is at.
    public func stop() {
        guard isWorking else { return }
        cancellation.cancel()
        if case .thinking = phase { thinking?.cancel() }
        phase = .failed("Stopped.")
    }

    /// Waits for the running request to end, and for its working out when that follows.
    func finish() async {
        while isWorking || task != nil {
            let running = task
            await running?.value
            if running == task { task = nil }
        }
    }
}
