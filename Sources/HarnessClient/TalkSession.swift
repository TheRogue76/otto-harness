import Foundation
import HarnessProtocol

/// Runs the requests a person makes, one after another, on one connection to the helper that is
/// kept between them. Its calls block, so they are made off the main thread.
public final class TalkSession: @unchecked Sendable {
    /// What came of a request.
    public struct Outcome: Sendable, Equatable {
        public var succeeded: Bool
        /// What the last line that ran answered, or why the one that failed did, without its mark.
        public var reply: String

        public init(succeeded: Bool, reply: String) {
            self.succeeded = succeeded
            self.reply = reply
        }
    }

    private let lock = NSLock()
    private let tools: MCPTools
    private let thinking = NSLock()
    private var thinker: (any Thinker)?

    /// A session with the helper that listens at `socketPath`.
    public init(socketPath: String, variant: HarnessVariant) {
        tools = MCPTools(
            pictures: false, kind: "talk", open: { try HarnessConnection.connect(socketPath: socketPath, variant: variant) }, note: { _ in }
        )
    }

    /// What works out the requests Otto doesn't know from now on; nil for nothing.
    public func use(_ thinker: (any Thinker)?) {
        let last = thinking.withLock {
            defer { self.thinker = thinker }
            return self.thinker
        }
        last?.cancel()
    }

    /// Has the thinker started before the next request.
    public func prepare() { thinking.withLock { thinker }?.prepare() }

    /// Ends the answer the thinker is giving.
    public func cancelThinking() { thinking.withLock { thinker }?.cancel() }

    /// Has the thinker work out `request` in `app`, telling `step` each line as it starts; what came
    /// of it says what the user is told.
    public func think(
        _ request: String, app: String, step: @escaping @Sendable (String) -> Void, isCancelled: @escaping @Sendable () -> Bool
    ) -> Outcome {
        lock.lock()
        defer { lock.unlock() }
        guard let thinker = thinking.withLock({ self.thinker }) else { return Outcome(succeeded: false, reply: "Nothing is set up to work that out.") }
        let loop = ThinkingLoop(
            run: { [tools] lines, app in
                tools.answered("do", MCPArguments(.object(["app": .string(app), "lines": .array(lines.map(JSONValue.string))])), isCancelled: isCancelled).pieces
            }, isCancelled: isCancelled, step: step
        )
        do {
            return try loop.work(request, app: app, with: thinker)
        } catch {
            return Outcome(succeeded: false, reply: isCancelled() ? "Stopped." : error.localizedDescription)
        }
    }

    /// Runs a request's lines in `app`, no more of them once `isCancelled` says so.
    public func run(_ request: SpokenRequest, app: String, isCancelled: @escaping @Sendable () -> Bool) -> Outcome {
        lock.lock()
        defer { lock.unlock() }
        let given: [String: JSONValue] = ["app": .string(request.app ?? app), "lines": .array(request.lines.map(JSONValue.string))]
        let pieces = tools.answered("do", MCPArguments(.object(given)), isCancelled: isCancelled).pieces
        let told = pieces.first { $0.status == .failed } ?? pieces.last { $0.status == .ran }
        return Outcome(succeeded: told.map { $0.status == .ran } ?? false, reply: told.map { String($0.text.dropFirst(2)) } ?? "")
    }
}
