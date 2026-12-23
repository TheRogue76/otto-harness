import Foundation
import HarnessProtocol
import Synchronization

/// What a `live` action's settle code talks to: it hands over the early reply, sends what the
/// rest of the wait sees as `changes` notifications, and learns when the next request cuts the
/// wait short (a request that acts) or hurries it (a request that only reads, which lets the wait
/// read the window as usual but skips what comes after).
public final class LiveReply: Sendable {
    private struct State {
        var answer: CheckedContinuation<ActionResult, any Error>?
        var early: ActionResult?
        var cut = false
        var cutForRealInput = false
        var hurried = false
        var finished = false
        var focus: FocusMove?
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    /// Most changes one line carries; the rest are counted in `moreChanges`.
    public static let changeLimit = 40

    /// The id of the request the action answers.
    public let request: Int
    private let started: ContinuousClock.Instant
    private let connection: ConnectionState
    private let state = Mutex(State())

    init(request: Int, connection: ConnectionState, started: ContinuousClock.Instant = .now) {
        self.request = request
        self.connection = connection
        self.started = started
    }

    /// Answers the request with `early`, marked `following`; only the first call does anything.
    public func reply(_ early: ActionResult) {
        var marked = early
        marked.following = true
        let answer = state.withLock { state -> CheckedContinuation<ActionResult, any Error>? in
            guard state.early == nil, !state.finished, let answer = state.answer else { return nil }
            state.early = marked
            state.focus = marked.focus
            state.answer = nil
            return answer
        }
        answer?.resume(returning: marked)
    }

    /// Whether the action has answered early.
    public var hasReplied: Bool { state.withLock { $0.early != nil } }

    /// Whether the next request ended the wait.
    public var isCut: Bool { state.withLock { $0.cut } }

    /// Whether the wait was ended by a request that itself asks for the real mouse or keyboard,
    /// so whoever holds the front for this action may leave it where it is for that request.
    public var isCutForRealInput: Bool { state.withLock { $0.cut && $0.cutForRealInput } }

    /// Whether the next request only reads and waits for the action to finish reading the window,
    /// so whatever follows the usual wait's reads is to be skipped.
    public var isHurried: Bool { state.withLock { $0.hurried } }

    /// Sends changes seen since the last reply or line, and `focus` when it differs from the
    /// focus last sent; nothing when there's neither or there was no early reply.
    public func send(_ changes: [UIChange], focus: FocusMove? = nil) {
        let moved = state.withLock { state -> FocusMove? in
            guard state.early != nil, !state.finished, let focus, Self.differs(focus, from: state.focus) else { return nil }
            state.focus = focus
            return focus
        }
        guard !changes.isEmpty || moved != nil, hasReplied, !state.withLock({ $0.finished }) else { return }
        notify(LaterChanges(
            request: request, changes: Array(changes.prefix(Self.changeLimit)), moreChanges: max(0, changes.count - Self.changeLimit),
            milliseconds: elapsed, focus: moved
        ))
    }

    /// Whether `focus` is news after `sent`: another element, or other text selected in it.
    static func differs(_ focus: FocusMove, from sent: FocusMove?) -> Bool {
        focus.element.ref != sent?.element.ref || focus.selectedText != sent?.selectedText
    }

    /// Waits for `duration`, returning as soon as the wait is cut, or hurried too when
    /// `wakingWhenHurried`.
    public func sleep(for duration: Duration, wakingWhenHurried: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await Task.sleep(for: duration) }
            group.addTask {
                while !self.wakes(hurried: wakingWhenHurried), !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(2))
                }
            }
            await group.next()
            group.cancelAll()
        }
    }

    private func wakes(hurried: Bool) -> Bool {
        state.withLock { $0.cut || (hurried && $0.hurried) }
    }

    private var elapsed: Int { Int((ContinuousClock.now - started) / .milliseconds(1)) }

    private func notify(_ line: LaterChanges) {
        guard let params = try? JSONValue(encoding: line),
              let data = try? HarnessJSON.encoder.encode(RPCNotification(method: LaterChanges.method, params: params)) else { return }
        connection.notify(data)
    }

    /// Where the request's answer goes.
    func expect(_ answer: CheckedContinuation<ActionResult, any Error>) {
        state.withLock { $0.answer = answer }
    }

    /// Ends the wait: the action reads once more and finishes. `forRealInput` says the request
    /// that ended it asks for the real mouse or keyboard (see `isCutForRealInput`).
    func cut(forRealInput: Bool = false) {
        state.withLock { state in
            if !state.cut { state.cutForRealInput = forRealInput }
            state.cut = true
        }
    }

    /// Asks the action to finish its usual reads of the window and skip what comes after them.
    func hurry() {
        state.withLock { $0.hurried = true }
    }

    /// Returns once the action has finished and sent its last line.
    func ended() async {
        await withCheckedContinuation { continuation in
            let now = state.withLock { state -> Bool in
                if state.finished { return true }
                state.waiters.append(continuation)
                return false
            }
            if now { continuation.resume() }
        }
    }

    /// Takes the action's outcome: the answer when it never replied early, else the last line.
    func finish(_ outcome: Result<ActionResult, any Error>) {
        let (answer, early, cut, focus) = state.withLock { state in
            let answer = state.answer
            state.answer = nil
            return (answer, state.early, state.cut, state.focus)
        }
        if let answer {
            connection.clear(self)
            answer.resume(with: outcome)
        } else if let early {
            notify(Self.lastLine(request: request, early: early, outcome: outcome, cut: cut, milliseconds: elapsed, focusSent: focus))
            connection.clear(self)
        }
        let waiters = state.withLock { state in
            state.finished = true
            let waiters = state.waiters
            state.waiters = []
            return waiters
        }
        waiters.forEach { $0.resume() }
    }

    /// The `done` line after an early reply: the final result's new notices, verdict and focus
    /// when it differs from `focusSent` (the early reply's when nil), or the error the action
    /// ended with.
    static func lastLine(
        request: Int, early: ActionResult, outcome: Result<ActionResult, any Error>, cut: Bool, milliseconds: Int,
        focusSent: FocusMove? = nil
    ) -> LaterChanges {
        var line = LaterChanges(request: request, milliseconds: milliseconds, done: true, cut: cut ? true : nil)
        switch outcome {
        case .success(let final):
            line.notices = final.notices.filter { notice in
                !early.notices.contains { $0.kind == notice.kind && $0.message == notice.message }
            }
            line.effect = final.effect
            line.suggestion = final.suggestion
            if let focus = final.focus, differs(focus, from: focusSent ?? early.focus) { line.focus = focus }
        case .failure(let error):
            let message = (error as? RPCError)?.message ?? String(describing: error)
            line.notices = [Notice(kind: "failed", message: message)]
        }
        return line
    }
}

/// Runs an action that may answer before its wait ends.
public enum LiveAction {
    /// Runs `action`. Unless `live` is true and the connection takes notifications, that's all.
    /// Otherwise the action gets a `LiveReply`, and this returns whichever comes first: the early
    /// reply, or the action's own result or error when it ends without one. After an early reply
    /// the action carries on, and its last line goes out when it ends.
    public static func run(
        live: Bool?, context: RequestContext, _ action: @escaping @Sendable (LiveReply?) async throws -> ActionResult
    ) async throws -> ActionResult {
        guard live == true, let request = context.request, context.connection.takesNotifications else { return try await action(nil) }
        let reply = LiveReply(request: request, connection: context.connection)
        context.connection.adopt(reply)
        return try await withCheckedThrowingContinuation { continuation in
            reply.expect(continuation)
            Task {
                do {
                    reply.finish(.success(try await action(reply)))
                } catch {
                    reply.finish(.failure(error))
                }
            }
        }
    }
}
