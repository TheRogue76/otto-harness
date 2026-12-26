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

    /// What `find` finds. When it fails with an error `canStillCome` holds for, and the action before
    /// it is `unsettled`, it looks again: once when the window holds still, if that action had shown
    /// its effect, and otherwise after every change of the window until `Unsettled.limit` after the
    /// action. `read` gives what the window shows.
    package static func lookingAgain<Found, Reading: Equatable>(
        after unsettled: Unsettled?, every interval: Duration = .milliseconds(120), canStillCome: (any Error) -> Bool,
        read: () async -> Reading?, find: () async throws -> Found
    ) async throws -> Found {
        var failure: any Error
        do { return try await find() } catch { failure = error }
        guard let unsettled, canStillCome(failure) else { throw failure }
        var last = await read()
        repeat {
            if !unsettled.hasShown {
                while unsettled.left > .zero {
                    try await Task.sleep(for: min(interval, unsettled.left))
                    let now = await read()
                    if now != last { break }
                }
            }
            _ = await reached(every: interval, limit: max(unsettled.left, .milliseconds(300)), read: read)
            do { return try await find() } catch { failure = error }
            guard canStillCome(failure) else { throw failure }
            last = await read()
        } while !unsettled.hasShown && unsettled.left > .zero
        throw failure
    }
}
