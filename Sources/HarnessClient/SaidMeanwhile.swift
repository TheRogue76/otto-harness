import Foundation

/// What the user says while a request is being worked out, for the thread that works it out.
public final class SaidMeanwhile: @unchecked Sendable {
    private let changed = NSCondition()
    private var said: [String] = []
    private var isSpeaking: Bool
    private var hasEnded = false

    /// `isSpeaking` is whether the user goes on speaking, so that there may be more.
    public init(isSpeaking: Bool = false) { self.isSpeaking = isSpeaking }

    /// Takes in what they said, and whether they go on speaking after it. False once the request has ended, which it is
    /// then too late for.
    @discardableResult public func add(_ words: String, isSpeaking: Bool = false) -> Bool {
        change {
            self.isSpeaking = isSpeaking
            if !hasEnded { said.append(words) }
            return !hasEnded
        }
    }

    /// Whether they go on speaking.
    var goesOn: Bool { change { isSpeaking } }

    /// Takes in that they have paused or finished.
    public func pause() { change { isSpeaking = false } }

    /// Gives what they said since it was last taken.
    func take() -> [String] {
        change {
            defer { said = [] }
            return said
        }
    }

    /// Waits for more of what they are saying, and gives it; nothing when they have paused before there was any.
    func next() -> [String] {
        change {
            while said.isEmpty, isSpeaking, !hasEnded { changed.wait() }
            defer { said = [] }
            return said
        }
    }

    /// Ends the request, and gives what they said that it hasn't taken.
    func close() -> [String] {
        change {
            defer { (said, hasEnded) = ([], true) }
            return said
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
