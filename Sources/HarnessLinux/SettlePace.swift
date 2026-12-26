import Foundation

/// When the reads of a window after an action are enough to call it settled.
struct SettlePace: Equatable {
    /// The pause between two reads.
    static let interval = Duration.milliseconds(120)
    /// The most the reads take, for a window that goes on changing.
    static let limit = Duration.seconds(2)
    /// How long after the first read the last one comes at least, for whoever waits for the window.
    static let least = Duration.milliseconds(200)
    /// How long after the action the last read comes at least while nobody waits, and for an action
    /// that is expected to show something and hasn't: GTK carries out a press 250 ms late, and what
    /// the press starts may take as long again.
    static let unseen = Duration.milliseconds(650)

    /// When the first read began, counted from the action.
    var firstRead: Duration
    /// Whether the action is expected to show something in the window.
    var expectsChange: Bool
    /// Whether a read showed something other than what was there before the action.
    var hasShown = false
    /// Whether the last two reads showed the same.
    var isStill = false

    /// Whether a window last read `elapsed` after the action has settled, for a request that waits
    /// for it when `isAwaited`, else for an action that may still follow.
    func hasSettled(at elapsed: Duration, isAwaited: Bool) -> Bool {
        guard isStill else { return false }
        if elapsed >= Self.unseen { return true }
        return isAwaited && (hasShown || !expectsChange) && elapsed >= firstRead + Self.least
    }
}
