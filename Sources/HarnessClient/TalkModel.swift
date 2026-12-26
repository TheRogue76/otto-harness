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
        /// Running a request, as its lines.
        case working([String])
        /// A request that was done, and how long it took, in seconds.
        case done([String], seconds: Double)
        /// A request that didn't work, and why.
        case failed(String)
        /// A request Otto doesn't know.
        case unknown(String)
    }

    /// Runs a request in an app, given by its process, until the closure says it is cancelled.
    public typealias Runner = @Sendable (SpokenRequest, String, @escaping @Sendable () -> Bool) async -> TalkSession.Outcome

    /// What the user is typing.
    public var text = ""
    public private(set) var phase = Phase.waiting
    /// The app requests are for, as the bar names it.
    public private(set) var appName: String?

    @ObservationIgnored private var app: String?
    @ObservationIgnored private let run: Runner
    @ObservationIgnored private var last: SpokenRequest?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cancellation = Cancellation()

    public init(run: @escaping Runner) {
        self.run = run
    }

    /// Whether a request is running.
    public var isWorking: Bool {
        if case .working = phase { true } else { false }
    }

    /// Gets ready for a request for the app with this process, the one in front.
    public func open(app: String?, named name: String?) {
        (self.app, appName) = (app, name)
        guard !isWorking else { return }
        text = ""
        phase = .waiting
    }

    /// Does what `text` asks.
    public func submit() {
        let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !asked.isEmpty, !isWorking else { return }
        guard let request = SpokenRequest.understood(asked, after: last) else {
            phase = .unknown(asked)
            return
        }
        guard let target = request.app ?? app else {
            phase = .failed("No app is in front to do it in.")
            return
        }
        phase = .working(request.lines)
        text = ""
        let run = run
        let cancellation = Cancellation()
        self.cancellation = cancellation
        let started = ContinuousClock.now
        task = Task { [weak self] in
            let outcome = await run(request, target) { cancellation.isCancelled }
            guard let self, !cancellation.isCancelled else { return }
            if outcome.succeeded { self.last = request }
            let took = (ContinuousClock.now - started) / .seconds(1)
            self.phase = outcome.succeeded ? .done(request.lines, seconds: took) : .failed(outcome.reply)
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
            phase = .failed("Nothing was heard.")
            return
        }
        submit()
    }

    /// Ends listening without a request, and says why when there is a reason.
    public func stopListening(because reason: String? = nil) {
        guard case .listening = phase else { return }
        phase = reason.map(Phase.failed) ?? .waiting
    }

    /// Stops the request that is running, after the line it is at.
    public func stop() {
        guard isWorking else { return }
        cancellation.cancel()
        phase = .failed("Stopped.")
    }

    /// Waits for the running request to end.
    func finish() async { await task?.value }
}
