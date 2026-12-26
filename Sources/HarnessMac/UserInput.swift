import CoreGraphics
import Foundation

/// Tells the user's own mouse and keyboard use from what Otto posts, and remembers when it last
/// was. macOS says only when the latest event of each kind came, whoever made it, so what is known
/// of the user is kept when Otto's own events follow.
struct InputLog {
    /// What an event is, as far as telling whose it is goes.
    enum Kind: CaseIterable {
        case key, modifier, click, motion

        /// Whether Otto posts it as a keyboard does.
        var isKeyboard: Bool { self == .key || self == .modifier }
    }

    /// How far from one of Otto's own events another of its kind still counts as Otto's, since they
    /// arrive late.
    static let settle: TimeInterval = 0.25
    /// How many stretches of Otto's events are remembered of each device.
    private static let limit = 200

    private var keyboard: [ClosedRange<Date>] = []
    private var mouse: [ClosedRange<Date>] = []
    private var users: [Kind: Date] = [:]

    /// Otto posted an event of the keyboard or the mouse at `date`.
    mutating func posted(keyboard isKeyboard: Bool, at date: Date) {
        var runs = isKeyboard ? keyboard : mouse
        if let last = runs.last, date.timeIntervalSince(last.upperBound) <= Self.settle, date >= last.upperBound {
            runs[runs.count - 1] = last.lowerBound...date
        } else {
            runs.append(date...date)
        }
        runs = Array(runs.suffix(Self.limit))
        if isKeyboard { keyboard = runs } else { mouse = runs }
    }

    /// Whether an event of `kind` at `date` was one of Otto's.
    func isOwn(_ kind: Kind, at date: Date) -> Bool {
        (kind.isKeyboard ? keyboard : mouse).contains { run in
            date >= run.lowerBound.addingTimeInterval(-Self.settle) && date <= run.upperBound.addingTimeInterval(Self.settle)
        }
    }

    /// The latest event of `kind` came at `date`, whoever made it.
    mutating func saw(_ kind: Kind, at date: Date) {
        guard !isOwn(kind, at: date), date > users[kind] ?? .distantPast else { return }
        users[kind] = date
    }

    /// When the user last made an event of one of `kinds`; nil when none is known.
    func last(_ kinds: [Kind] = Kind.allCases) -> Date? {
        kinds.compactMap { users[$0] }.max()
    }
}

/// The user's mouse and keyboard use as far as the helper has seen it.
enum UserInput {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var log = InputLog()

    private static let types: [(InputLog.Kind, [CGEventType])] = [
        (.key, [.keyDown]), (.modifier, [.flagsChanged]), (.click, [.leftMouseDown, .rightMouseDown, .otherMouseDown]),
        (.motion, [.mouseMoved, .leftMouseDragged, .scrollWheel]),
    ]

    /// Otto has just posted an event of the keyboard or the mouse.
    static func posted(keyboard: Bool) {
        lock.withLock { log.posted(keyboard: keyboard, at: Date()) }
    }

    /// When the user last pressed a key, clicked or did anything else among `kinds`; nil when
    /// nothing is known of it.
    static func last(_ kinds: [InputLog.Kind] = InputLog.Kind.allCases) -> Date? {
        lock.withLock {
            let now = Date()
            for (kind, events) in types {
                for event in events {
                    let seconds = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: event)
                    log.saw(kind, at: now.addingTimeInterval(-seconds))
                }
            }
            return log.last(kinds)
        }
    }

    /// Seconds since the user last did one of `kinds`; infinite when nothing is known of it.
    static func seconds(since kinds: [InputLog.Kind] = InputLog.Kind.allCases) -> TimeInterval {
        last(kinds).map { Date().timeIntervalSince($0) } ?? .infinity
    }

    /// Whether the user did one of `kinds` after `start`.
    static func happened(_ kinds: [InputLog.Kind], after start: Date) -> Bool {
        last(kinds).map { $0 > start } ?? false
    }
}
