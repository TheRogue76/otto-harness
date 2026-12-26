import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization

/// Apps on their way out, asked to quit or ended: a launch waits for one to be gone and starts it
/// afresh, instead of taking it for a running app. It also knows which app a process was that has
/// ended.
final class LinuxDepartures: Sendable {
    /// The helper's one list.
    static let shared = LinuxDepartures()

    /// How long after it was asked to quit an app still counts as closing.
    static let memory: TimeInterval = 15
    /// The longest a launch waits for a closing app to be gone; one that takes longer is probably
    /// asking to save changes, and counts as running.
    static let patience: TimeInterval = 5

    /// An app that ran as some process.
    struct Past: Equatable {
        var app: AppRef
        /// What starts it as it was, for a browser with its profile.
        var command: LinuxApps.Command?
    }

    private struct State {
        var asked: [pid_t: Date] = [:]
        var past: [pid_t: Past] = [:]
    }

    private let state = Mutex(State())

    /// Remembers that the app `pid` was asked to quit.
    func note(_ pid: pid_t, at date: Date = Date()) {
        state.withLock { state in
            state.asked = state.asked.filter { date.timeIntervalSince($0.value) < Self.memory }
            state.asked[pid] = date
        }
    }

    /// Whether the app `pid` was asked to quit lately.
    func isAsked(_ pid: pid_t, now: Date = Date()) -> Bool {
        state.withLock { $0.asked[pid].map { now.timeIntervalSince($0) < Self.memory } ?? false }
    }

    /// Remembers which app `app`'s process is, for when it has ended; not by the bus name of one that
    /// didn't give its own.
    func remember(_ app: AppRef, command: LinuxApps.Command? = nil) {
        guard !app.name.hasPrefix(":") else { return }
        state.withLock { state in
            if state.past.count > 200 { state.past = [:] }
            state.past[app.pid] = Past(app: app, command: command ?? state.past[app.pid]?.command)
        }
    }

    /// The app that ran as `pid`; nil when that isn't known.
    func past(_ pid: pid_t) -> Past? {
        state.withLock { $0.past[pid] }
            ?? LinuxDesktop.refApps.withLock { $0[pid] }.map { Past(app: AppRef(name: $0, bundleIdentifier: nil, pid: pid)) }
    }

    /// Returns true once the app `pid` has ended, waiting up to `patience` for one that was asked to
    /// quit; false when it runs on. Throws when the user stops the agent of `context` meanwhile.
    func hasLeft(_ pid: pid_t, patience: TimeInterval = LinuxDepartures.patience, context: ActionContext) async throws -> Bool {
        let deadline = Date().addingTimeInterval(patience)
        while isAsked(pid), LinuxApps.isAlive(pid), Date() < deadline {
            try await context.throwIfStopped()
            try? await Task.sleep(for: .milliseconds(50))
        }
        return !LinuxApps.isAlive(pid)
    }
}
