import Foundation

/// Waiting until something that is read over and over has stopped changing.
package enum Stillness {
    /// Reads until two reads in a row, `interval` apart, are the same and `least` has passed, for up
    /// to `limit` but twice at least; a read that gives nil counts as a change. Whether it came to that. `sleep` says
    /// false to stop the wait.
    package static func reached<Reading: Equatable>(
        every interval: Duration, least: Duration = .zero, limit: Duration,
        sleep: (Duration) async -> Bool = { (try? await Task.sleep(for: $0)) != nil }, read: () async -> Reading?
    ) async -> Bool {
        let started = ContinuousClock.now
        var previous = await read()
        repeat {
            guard await sleep(interval) else { return false }
            let current = await read()
            if let current, current == previous, ContinuousClock.now - started >= least { return true }
            previous = current
        } while ContinuousClock.now - started < limit
        return false
    }
}
