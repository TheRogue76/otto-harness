import AppKit
import Foundation
import HarnessCore
import HarnessProtocol

/// Apps on their way out: asked to quit, or gone though macOS still lists them. A launch waits for
/// one to be gone and starts it afresh, instead of taking it for a running app.
final class Departures: @unchecked Sendable {
    /// The helper's one list.
    static let shared = Departures()

    /// How long after it was asked to quit an app still counts as closing.
    static let memory: TimeInterval = 15
    /// The longest a launch waits for a closing app to be gone; one that takes longer is probably
    /// asking to save changes, and counts as running.
    static let patience: TimeInterval = 5

    private let lock = NSLock()
    private var asked: [pid_t: Date] = [:]

    /// Remembers that the app `pid` was asked to quit.
    func note(_ pid: pid_t, at date: Date = Date()) {
        lock.withLock {
            asked = asked.filter { date.timeIntervalSince($0.value) < Self.memory }
            asked[pid] = date
        }
    }

    /// Whether the app `pid` was asked to quit lately.
    func isAsked(_ pid: pid_t, now: Date = Date()) -> Bool {
        lock.withLock { asked[pid].map { now.timeIntervalSince($0) < Self.memory } ?? false }
    }

    /// Whether the app `pid` has ended, though macOS may still list it.
    static func isGone(_ pid: pid_t) -> Bool {
        pid > 0 && !ProcessInspector.exists(pid)
    }

    /// Returns true once macOS no longer lists the app `pid`, waiting up to `patience` for one that
    /// has ended or was asked to quit; false when it runs on. Throws when the user stops the agent
    /// of `context` meanwhile.
    @MainActor
    func hasLeft(_ pid: pid_t, patience: TimeInterval = Departures.patience, context: ActionContext) async throws -> Bool {
        guard Self.isGone(pid) || isAsked(pid) else { return false }
        let deadline = Date().addingTimeInterval(patience)
        while Date() < deadline {
            try await context.throwIfStopped()
            if Self.isGone(pid), !Self.isListed(pid) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return Self.isGone(pid)
    }

    /// Whether macOS lists `pid` among the running apps.
    @MainActor
    private static func isListed(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.processIdentifier == pid && !$0.isTerminated }
    }
}
