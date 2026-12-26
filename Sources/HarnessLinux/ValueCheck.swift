import Foundation
import HarnessCore

/// Reads an element's value after `set-value` until it's known what became of the set.
struct ValueCheck: Sendable {
    /// The value asked for, in the form the element's value is read in.
    var asked: String
    /// The value given to the element, when that isn't what was asked: a number kept within the
    /// element's limits. Holding it after holding something else ends the reads at once.
    var sent: String?
    /// What the element held before the set.
    var before: String?
    /// How often the value is read during `eager`, and after it.
    var steps = (eager: Duration.milliseconds(10), later: Duration.milliseconds(40))
    /// How long reads come at the shorter step.
    var eager = Duration.milliseconds(200)
    /// How long a value that changed to something else is given to become what was asked.
    var changing = Duration.milliseconds(100)
    /// How long a value that stays as it was is read.
    var limit = Duration.seconds(1)
    var now: @Sendable () -> ContinuousClock.Instant = { .now }
    var sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }

    /// What became of the set for an element that holds `held`.
    func outcome(held: String?) -> SetValue.Outcome {
        SetValue.outcome(asked: asked, before: before, now: held)
    }

    /// Reads with `read` until the element holds what was asked, came to hold what was sent, or
    /// its value can't be read, until `changing` has passed since it became something else, or for `limit`.
    func watch(_ read: () async -> String?) async -> SetValue.Outcome {
        let started = now()
        var changed: ContinuousClock.Instant?
        while true {
            let held = await read()
            let outcome = outcome(held: held)
            if outcome == .took || outcome == .unread { return outcome }
            if let sent, let held, held != before, SetValue.matches(held, sent) { return outcome }
            if changed == nil, held != before { changed = now() }
            if let changed, now() - changed >= changing { return outcome }
            guard now() - started < limit else { return outcome }
            await sleep(now() - started < eager ? steps.eager : steps.later)
        }
    }
}
