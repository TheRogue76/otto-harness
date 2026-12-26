import Foundation

/// Tells a browser's page that accessibility isn't given from one that is only blank, loading or
/// behind a dialog, by how long it has been without elements.
struct PageWatch {
    /// What to do about a page.
    enum Step: Equatable {
        /// Nothing: it is there, or it hasn't been gone for long.
        case fine
        /// Ask the browser for it, and wait up to this many seconds for it.
        case wake(within: TimeInterval)
        /// Say that it isn't given.
        case say
    }

    /// How long a page must have been without elements before that is said.
    static let lasting: TimeInterval = 2
    /// How long to wait for the page of a browser that has given its pages before.
    static let brief: TimeInterval = 0.5

    private var given: Set<pid_t> = []
    private var emptySince: [UInt32: Date] = [:]

    /// Whether the browser `pid` has given a page's elements.
    func hasGiven(_ pid: pid_t) -> Bool { given.contains(pid) }

    /// What to do about the page of window `window` of the browser `pid`, seen as `state`;
    /// `buildsFromStart` when the browser was started so that it gives every page. A window that is
    /// bare is asked for its page like any other, but nothing is said when it has none.
    mutating func next(
        _ state: BrowserWindow.PageState, window: UInt32, of pid: pid_t, buildsFromStart: Bool, now: Date = Date()
    ) -> Step {
        guard state == .empty || state == .bare else {
            emptySince[window] = nil
            if state == .shown { given.insert(pid) }
            return .fine
        }
        guard !buildsFromStart else { return .fine }
        guard let since = emptySince[window] else {
            emptySince[window] = now
            return .wake(within: given.contains(pid) ? Self.brief : Self.lasting)
        }
        return state == .empty && now.timeIntervalSince(since) >= Self.lasting ? .say : .fine
    }
}
