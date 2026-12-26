import Foundation

/// When the reads of a window after an action are enough to call it settled.
struct SettlePace: Equatable {
    /// The pause between two reads.
    static let interval = Duration.milliseconds(120)
    /// The most the reads take, for a window that goes on changing.
    static let limit = Duration.seconds(2)
    /// How long after the first read the last one comes at least. The first is counted from,
    /// not the action, since GTK carries out a press 250 ms after it was asked.
    static let least = Duration.milliseconds(200)
    /// How long after an action that has shown no effect the window is still read for one, as on
    /// the Mac.
    static let late = Duration.milliseconds(900)

    /// When the first read began, counted from the action.
    var firstRead: Duration
    /// Whether the action's own result says that it worked.
    var isKnown: Bool
    /// Whether a read showed an effect.
    var hasShown = false
    /// Whether the last two reads showed the same.
    var isStill = false

    /// Whether a window last read `elapsed` after the action has settled.
    func hasSettled(at elapsed: Duration) -> Bool {
        isStill && elapsed >= (hasShown || isKnown ? firstRead + Self.least : Self.late)
    }
}

/// What a keyboard focus that moved says of an action.
enum FocusMeaning {
    /// It is what the action was for.
    case effect
    /// It is worth telling, but what the action was for may still come.
    case mention
    /// It says nothing: the text sent is what counts.
    case nothing
}
