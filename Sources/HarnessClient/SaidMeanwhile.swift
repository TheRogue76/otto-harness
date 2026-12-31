import Synchronization

/// What the user says while a request is being worked out, for the thread that works it out.
public final class SaidMeanwhile: Sendable {
    private struct State {
        var said: [String] = []
        var hasEnded = false
    }

    private let state = Mutex(State())

    public init() {}

    /// Takes in what they said. False once the request has ended, which it is then too late for.
    @discardableResult public func add(_ words: String) -> Bool {
        state.withLock { state in
            if !state.hasEnded { state.said.append(words) }
            return !state.hasEnded
        }
    }

    /// Gives what they said since it was last taken.
    func take() -> [String] {
        state.withLock { state in
            defer { state.said = [] }
            return state.said
        }
    }

    /// Ends the request, and gives what they said that it hasn't taken.
    func close() -> [String] {
        state.withLock { state in
            defer { state = State(said: [], hasEnded: true) }
            return state.said
        }
    }
}
