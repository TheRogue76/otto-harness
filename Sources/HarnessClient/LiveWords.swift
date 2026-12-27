import Foundation

/// The words of a request while they are still being said, for the thread that works it out.
public final class LiveWords: @unchecked Sendable {
    /// The words at one moment.
    public struct Heard: Equatable, Sendable {
        public var words: String
        /// Whether the user has finished.
        public var isFinished: Bool
        /// Counts the changes.
        var version = 0
    }

    private let changed = NSCondition()
    private var heard: Heard
    private var isCancelled = false

    public init(_ words: String, isFinished: Bool) { heard = Heard(words: words, isFinished: isFinished) }

    /// The words now.
    public var now: Heard {
        changed.lock()
        defer { changed.unlock() }
        return heard
    }

    /// Takes all the words said so far.
    public func update(_ words: String, isFinished: Bool) {
        changed.lock()
        defer { changed.unlock() }
        guard words != heard.words || isFinished != heard.isFinished else { return }
        heard = Heard(words: words, isFinished: isFinished, version: heard.version + 1)
        changed.broadcast()
    }

    /// Ends every wait for more.
    public func cancel() {
        changed.lock()
        isCancelled = true
        changed.broadcast()
        changed.unlock()
    }

    /// Waits for the words to be others than `last`, or for the user to have finished.
    func next(after last: Heard) -> Heard {
        changed.lock()
        defer { changed.unlock() }
        while !isCancelled, heard.version == last.version, !heard.isFinished { changed.wait() }
        return heard
    }
}
