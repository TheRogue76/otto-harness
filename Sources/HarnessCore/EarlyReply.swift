import Foundation
import HarnessProtocol
import Synchronization

/// How an action answers before its window has settled: it hands over the early reply, sends what
/// the rest of the wait sees as `changes` notifications, and learns from `wait` when the next
/// request ends or hurries it.
public final class EarlyReply: Sendable {
    private struct State {
        var answer: CheckedContinuation<ActionResult, any Error>?
        var early: ActionResult?
        var finished = false
        var lastSent = false
        var focus: FocusMove?
    }

    /// Most changes one line carries; the rest are counted in `moreChanges`.
    public static let changeLimit = 40

    /// The id of the request the action answers.
    public let request: Int
    /// The wait for the action's window to settle.
    public let wait: SettlingWait
    private let started: ContinuousClock.Instant
    private let connection: ConnectionState
    private let state = Mutex(State())
    /// Given the last line, also when the connection has closed.
    private let concluded: (@Sendable (LaterChanges) -> Void)?

    init(
        request: Int, connection: ConnectionState, wait: SettlingWait, started: ContinuousClock.Instant = .now,
        concluded: (@Sendable (LaterChanges) -> Void)? = nil
    ) {
        self.request = request
        self.connection = connection
        self.wait = wait
        self.started = started
        self.concluded = concluded
    }

    /// Runs `action`, giving it an `EarlyReply`, and returns whichever comes first: the early
    /// reply, or the action's own result or error when it ends without one. After an early reply
    /// the action carries on, also when the connection closes, and its last line goes out when it
    /// ends. A request that isn't on a connection runs the action without one and waits it out.
    /// Requests on other connections find the wait in `windows`.
    public static func run(
        context: RequestContext, in windows: SettlingWindows = .shared, _ action: @escaping @Sendable (EarlyReply?) async throws -> ActionResult
    ) async throws -> ActionResult {
        guard let request = context.request, context.connection.takesNotifications else { return try await action(nil) }
        let wait = SettlingWait(owner: context.caller.instanceKey, query: context.query, in: windows)
        let reply = EarlyReply(request: request, connection: context.connection, wait: wait, concluded: context.concluded)
        context.connection.adopt(reply.wait)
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

    private var elapsed: Int { Int((ContinuousClock.now - started) / .milliseconds(1)) }

    private func notify(_ line: LaterChanges) {
        connection.notify(line)
    }

    /// Where the request's answer goes.
    func expect(_ answer: CheckedContinuation<ActionResult, any Error>) {
        state.withLock { $0.answer = answer }
    }

    /// Sends the last line, for an action that has replied early and knows its result, before it
    /// gives back what it holds: from then on the window may be read. Nothing for one that hasn't.
    public func conclude(_ result: ActionResult) {
        guard hasReplied else { return }
        sendLast(.success(result))
        wait.conclude()
    }

    private func sendLast(_ outcome: Result<ActionResult, any Error>) {
        let (early, focus) = state.withLock { state -> (ActionResult?, FocusMove?) in
            guard !state.lastSent else { return (nil, nil) }
            state.lastSent = state.early != nil
            return (state.early, state.focus)
        }
        guard let early else { return }
        let line = Self.lastLine(request: request, early: early, outcome: outcome, cut: wait.isCut, milliseconds: elapsed, focusSent: focus)
        notify(line)
        concluded?(line)
    }

    /// Takes the action's outcome: the answer when it never replied early, else the last line,
    /// unless `conclude` has sent it.
    func finish(_ outcome: Result<ActionResult, any Error>) {
        sendLast(outcome)
        let answer = state.withLock { state in
            defer {
                state.answer = nil
                state.finished = true
            }
            return state.answer
        }
        wait.finish()
        connection.clear(wait)
        answer?.resume(with: outcome)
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
