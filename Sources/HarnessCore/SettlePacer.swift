import Foundation
import Synchronization

/// Counts the changes an app reports about its UI, so a wait can tell when the UI went quiet.
package final class ChangeCounter: Sendable {
    private struct State {
        var count = 0
        var latest: ContinuousClock.Instant?
    }

    private let state = Mutex(State())

    package init() {}

    /// Records one change, reported at `instant`.
    package func note(at instant: ContinuousClock.Instant = .now) {
        state.withLock { state in
            state.count += 1
            state.latest = instant
        }
    }

    /// How many changes were reported so far, and when the latest one was.
    package var reading: (count: Int, latest: ContinuousClock.Instant?) {
        state.withLock { ($0.count, $0.latest) }
    }
}

/// The changes an app reports from the moment an action is about to begin.
package struct ChangeWatch: Sendable {
    package let counter: ChangeCounter
    /// How many changes the app had reported when the watch began.
    package let start: Int

    package init(_ counter: ChangeCounter) {
        self.counter = counter
        start = counter.reading.count
    }
}

/// Decides when to read the UI after an action from the changes the app reports, instead of
/// waiting a fixed time.
package struct SettlePacer: Sendable {
    /// Why a wait for the UI ended.
    package enum Pause: Sendable, Equatable {
        /// The app reported changes and then none for `quiet`.
        case quiet
        /// The app kept reporting changes for `busy`.
        case busy
        /// The app reported no change within `silent`; it may report none at all.
        case silent
    }

    /// What a settled wait read and saw.
    package struct Outcome<Reading> {
        package var reading: Reading
        /// How the wait before the first read ended.
        package var pause: Pause
        /// How many times the UI was read.
        package var reads: Int
        /// How many changes the app reported between the start of the watch and the last read.
        package var changes: Int
    }

    /// How long the app must report no change before the UI counts as settled.
    package var quiet: Duration
    /// The longest wait for a pause after the first change, for apps that never go quiet.
    package var busy: Duration
    /// How long to wait for a first change before reading anyway.
    package var silent: Duration
    /// How many more times the UI is read when changes arrive during a read.
    package var rereads: Int
    /// How often the counter is looked at.
    package var step: Duration
    package var now: @Sendable () -> ContinuousClock.Instant
    package var sleep: @Sendable (Duration) async -> Void

    package init(
        quiet: Duration = .milliseconds(80), busy: Duration = .milliseconds(300), silent: Duration, rereads: Int = 1,
        step: Duration = .milliseconds(10), now: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.quiet = quiet
        self.busy = busy
        self.silent = silent
        self.rereads = rereads
        self.step = step
        self.now = now
        self.sleep = sleep
    }

    /// Waits for the changes `watch` counts to pause, then reads the UI, and reads it again when
    /// changes arrived during the read, since such a read may hold only part of them. When the
    /// wait ended before `silent` and `changed` says the last reading shows no change, the
    /// action's effect may not show yet, so it waits until `silent` has passed since the start
    /// and reads once more.
    package func settle<Reading>(
        _ watch: ChangeWatch, read: () async -> Reading, changed: (Reading) -> Bool = { _ in true }
    ) async -> Outcome<Reading> {
        let started = now()
        let first = await pause(watch, started: started, quietFrom: started)
        var latest = first
        var counted = watch.counter.reading.count
        var readBegan = now()
        var reading = await read()
        var reads = 1
        while latest == .quiet, reads <= rereads, watch.counter.reading.count != counted {
            latest = await pause(watch, started: started, quietFrom: readBegan)
            counted = watch.counter.reading.count
            readBegan = now()
            reading = await read()
            reads += 1
        }
        let waited = now() - started
        if first != .silent, waited < silent, !changed(reading) {
            await sleep(silent - waited)
            counted = watch.counter.reading.count
            reading = await read()
            reads += 1
        }
        return Outcome(reading: reading, pause: first, reads: reads, changes: counted - watch.start)
    }

    /// Waits until the app's changes pause. Quiet is counted from the latest change and never
    /// from before `quietFrom`, so changes the action's own steps caused earlier don't end the
    /// wait before its effect shows. `busy` is counted from the first change seen, and `silent`
    /// from `started`.
    func pause(_ watch: ChangeWatch, started: ContinuousClock.Instant, quietFrom: ContinuousClock.Instant) async -> Pause {
        var began: ContinuousClock.Instant?
        while true {
            let instant = now()
            let (count, latest) = watch.counter.reading
            if count > watch.start, let latest {
                let first = began ?? max(latest, quietFrom)
                began = first
                if instant - max(latest, quietFrom) >= quiet { return .quiet }
                if instant - first >= busy { return .busy }
            } else if instant - started >= silent {
                return .silent
            }
            await sleep(step)
        }
    }
}
