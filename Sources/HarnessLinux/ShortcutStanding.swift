import Foundation

/// Whether the desktop holds Otto's shortcuts, as the programs that hand them out come and go, and when to
/// have them bound again.
struct ShortcutStanding: Sendable {
    enum State: Sendable {
        /// Nothing has been bound or looked up yet.
        case unknown
        /// The desktop holds what was bound.
        case kept
        /// It has let go of it.
        case lost
        /// The user was asked and said no, or didn't answer.
        case refused
    }

    /// How long to wait after each time binding failed; after the last nothing is tried until something arrives
    /// or `tryAgain`.
    static let waits: [Duration] = [.milliseconds(500), .seconds(1), .seconds(2), .seconds(4)]

    private(set) var state = State.unknown
    private var there: Set<String> = []
    private var failures = 0

    /// Whether the shortcuts have yet to be bound, or again.
    var needsBinding: Bool { (state == .unknown || state == .lost) && failures <= Self.waits.count }

    /// Whether a program is known to have the name on the bus.
    func isThere(_ name: String) -> Bool { there.contains(name) }

    /// Takes in that a name the shortcuts need has an owner on the bus, or none any more; says whether that took
    /// the shortcuts away. One that has an owner and gets another was taken over by a new program.
    mutating func heard(_ name: String, isThere: Bool) -> Bool {
        guard isThere else {
            there.remove(name)
            return lost()
        }
        failures = 0
        return !there.insert(name).inserted && lost()
    }

    /// Takes in that what was bound is gone; says whether there was anything.
    mutating func lost() -> Bool {
        guard state == .kept else { return false }
        (state, failures) = (.lost, 0)
        return true
    }

    /// Takes in that the desktop holds them.
    mutating func bound() { (state, failures) = (.kept, 0) }

    /// Takes in that the user doesn't want them.
    mutating func refused() { state = .refused }

    /// Takes in that binding failed, and says how long to wait before the next time; nil when that was the last.
    mutating func failed() -> Duration? {
        failures += 1
        return failures <= Self.waits.count ? Self.waits[failures - 1] : nil
    }

    /// Allows as many tries as after an arrival.
    mutating func tryAgain() { failures = 0 }
}
