import Foundation

/// Waiting until something that is read over and over has stopped changing.
package enum Stillness {
    /// Reads until two reads in a row, `interval` apart, are the same and `least` has passed, for up
    /// to `limit` but twice at least; a read that gives nil counts as a
    /// change. Whether it came to that. `sleep` says false to stop the wait.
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
    /// it is `unsettled`, it looks again after every change of the window, for as long as
    /// `Unsettled.left(for:)` says for that error; or only once, when the window holds still, for
    /// what is missing after an action that had shown its effect in a window that hadn't settled.
    /// `read` gives what the window shows; the second look comes right after the first of them, for
    /// what came in between.
    package static func lookingAgain<Found, Reading: Equatable>(
        after unsettled: Unsettled?, every interval: Duration = .milliseconds(120), canStillCome: (any Error) -> Bool,
        read: () async -> Reading?, find: () async throws -> Found
    ) async throws -> Found {
        var failure: any Error
        do { return try await find() } catch { failure = error }
        guard let unsettled, canStillCome(failure) else { throw failure }
        var last = await read()
        var mayLookOnce = !unsettled.hasSettled
        if unsettled.left(for: failure) != nil {
            do { return try await find() } catch { failure = error }
        }
        while canStillCome(failure) {
            if unsettled.left(for: failure) == nil {
                guard mayLookOnce else { break }
                mayLookOnce = false
            } else {
                var hasChanged = false
                while !hasChanged, let left = unsettled.left(for: failure), left > .zero {
                    try await Task.sleep(for: min(interval, left))
                    hasChanged = await read() != last
                }
                guard hasChanged else { break }
            }
            let left = unsettled.left(for: failure) ?? unsettled.left
            _ = await reached(every: interval, limit: max(left, .milliseconds(300)), read: read)
            last = await read()
            do { return try await find() } catch { failure = error }
        }
        throw failure
    }
}
