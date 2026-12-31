import Foundation

/// What the user says while a request is being worked out, for the thread that works it out: it takes no step while
/// they speak, and is given their words once they have finished.
public final class SaidMeanwhile: @unchecked Sendable {
    private let changed = NSCondition()
    private var said: [String] = []
    private var isSpeaking = false
    private var hasEnded = false

    public init() {}

    /// Takes in that the user has begun to speak. False once the request has ended, which what they say is then too
    /// late for.
    @discardableResult public func begin() -> Bool {
        change {
            if !hasEnded { isSpeaking = true }
            return !hasEnded
        }
    }

    /// Whether the user speaks.
    var isHeldUp: Bool { change { isSpeaking } }

    /// Takes in what they said, or that it was nothing. False once the request has ended.
    @discardableResult public func end(with words: String) -> Bool {
        change {
            isSpeaking = false
            if !hasEnded, !words.isEmpty { said.append(words) }
            return !hasEnded
        }
    }

    /// Ends the request, and every wait for the user to finish.
    public func cancel() {
        change { (isSpeaking, hasEnded) = (false, true) }
    }

    /// Waits while the user speaks, and tells whether they have said something.
    func hold() -> Bool {
        change {
            while isSpeaking { changed.wait() }
            return !said.isEmpty
        }
    }

    /// Gives what they said since it was last taken.
    func take() -> [String] {
        change {
            defer { said = [] }
            return said
        }
    }

    /// Ends the request once the user doesn't speak; false when they have said something that belongs to it.
    func close() -> Bool {
        change {
            while isSpeaking { changed.wait() }
            guard said.isEmpty else { return false }
            hasEnded = true
            return true
        }
    }

    private func change<Result>(_ body: () -> Result) -> Result {
        changed.lock()
        defer {
            changed.broadcast()
            changed.unlock()
        }
        return body()
    }
}
