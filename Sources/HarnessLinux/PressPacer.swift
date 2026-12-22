import Foundation
import Synchronization

/// Spaces out presses of one element through accessibility, so a press doesn't arrive while
/// GTK still holds the one before it and get ignored.
final class PressPacer: Sendable {
    /// How long after one press of an element returned the next press of it waits for.
    let window: Duration
    let now: @Sendable () -> ContinuousClock.Instant
    let sleep: @Sendable (Duration) async -> Void
    private let pressed = Mutex<[String: ContinuousClock.Instant]>([:])

    init(
        window: Duration = .milliseconds(270), now: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.window = window
        self.now = now
        self.sleep = sleep
    }

    /// Runs `press` on the element `key` names, first waiting out what is left of the window
    /// since its last press returned, and records when this one returned.
    func press(_ key: String, _ press: () async throws -> Void) async throws {
        if let wait = delay(for: key) { await sleep(wait) }
        try await press()
        let returned = now()
        pressed.withLock { entries in
            entries = entries.filter { returned - $0.value < window }
            entries[key] = returned
        }
    }

    /// How long a press of `key` has to wait now; nil when it needn't.
    func delay(for key: String) -> Duration? {
        let instant = now()
        let last = pressed.withLock { entries -> ContinuousClock.Instant? in
            entries = entries.filter { instant - $0.value < window }
            return entries[key]
        }
        guard let last else { return nil }
        let left = window - (instant - last)
        return left > .zero ? left : nil
    }

    /// How many elements were pressed within the window, as last pruned.
    var recorded: Int { pressed.withLock { $0.count } }
}
