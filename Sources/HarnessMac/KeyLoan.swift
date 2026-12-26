import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// An app's keys taken for one action from the window of it that the user works in, and given back
/// as soon as the action's own have arrived.
final class KeyLoan: @unchecked Sendable {
    /// The loan of the action being done; nil outside `during`.
    @TaskLocal static var current: KeyLoan?

    /// How recently the user must have used the mouse or keyboard to count as working in the window
    /// that has the keys of the app in front.
    static let working: TimeInterval = 60
    /// How long the user must have paused before the keys are taken.
    static let pause: TimeInterval = 1.5

    /// Keys that were taken: from the window `from`, for the window `to`.
    private struct Taken {
        var from: UInt32
        var to: UInt32
        var app: AppRef
        var at: Date
    }

    private let lock = NSLock()
    private var taken: Taken?

    /// Runs `action`, and gives the user's window its keys back when it ends, however it ends,
    /// unless they were given back before.
    static func during<Result>(_ action: () async throws -> Result) async throws -> Result {
        let loan = KeyLoan()
        defer { _ = loan.giveBack() }
        return try await $current.withValue(loan) { try await action() }
    }

    /// Whether the user works in the window `focused` of an app, which another window, `wanted`,
    /// is to take the keys from: the app is in front and they used the mouse or keyboard lately.
    static func isInUse(focused: UInt32?, wanted: UInt32, isInFront: Bool, sinceInput: TimeInterval) -> Bool {
        guard let focused, focused != wanted else { return false }
        return isInFront && sinceInput < working
    }

    /// Asks for the keys of `app` for `window`: at once when the user isn't working in another
    /// window of it, and otherwise after a pause of theirs. Throws when they don't pause, and when
    /// they stop the agent. True when the keys are borrowed, to be given back with `giveBack`.
    static func take(for window: WindowService.Window, of app: AppRef, context: ActionContext) async throws -> Bool {
        let focused = WindowService.focusedWindowID(of: app)
        let isInFront = await AppControl.frontmostPID() == app.pid
        guard isInUse(focused: focused, wanted: window.info.id, isInFront: isInFront, sinceInput: RealInput.secondsSinceUserInput()),
              let focused else { return false }
        guard try await RealInput.waitForUserIdle(quiet: pause, context: context) else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "The user is working in \(app.name)'s window \(focused), and keys for window \(window.info.id) would take it away from under them, so nothing was sent. Try again in a moment."
            )
        }
        current?.remember(Taken(from: WindowService.focusedWindowID(of: app) ?? focused, to: window.info.id, app: app, at: Date()))
        return true
    }

    /// Whether keys are out on this loan.
    var isOut: Bool { lock.withLock { taken != nil } }

    private func remember(_ taking: Taken) {
        lock.withLock {
            if taken == nil { taken = taking }
        }
    }

    /// What became of borrowed keys.
    enum Return: Equatable {
        /// The user's window has them again.
        case returned
        /// They had left the window they were borrowed for, and were left where they are.
        case left
    }

    /// Whether the keys are given back: only while the window they were taken for still has them,
    /// since the user may have clicked elsewhere, or the keys may have opened another window.
    static func outcome(takenFor window: UInt32, focused: UInt32?) -> Return {
        focused == window ? .returned : .left
    }

    /// Gives the user's window its keys back, once; the notices that say so, none when none were
    /// borrowed.
    func giveBack() -> [Notice] {
        guard let taken = lock.withLock({ () -> Taken? in
            defer { self.taken = nil }
            return self.taken
        }) else { return [] }
        let outcome = Self.outcome(takenFor: taken.to, focused: WindowService.focusedWindowID(of: taken.app))
        if outcome == .returned { FilePanels.giveKeysBack(to: taken.from, of: taken.app, raising: false) }
        return Self.notices(outcome, from: taken.from, to: taken.to, appName: taken.app.name, userTyped: RealInput.userTyped(after: taken.at))
    }

    /// What is said of borrowed keys, with a warning when the user typed while they were out.
    static func notices(_ outcome: Return, from: UInt32, to: UInt32, appName: String, userTyped: Bool) -> [Notice] {
        let since = outcome == .returned
            ? "and that window has them back." : "and they have gone to another window since, which was left as it is."
        let borrowed = Notice(
            kind: "userInWindow", message: "The user is working in \(appName)'s window \(from), so the keys for window \(to) waited for a pause, \(since)"
        )
        guard userTyped else { return [borrowed] }
        let typed = Notice(
            kind: "userTyped", message: "The user typed while window \(to) had the keys; some keystrokes may have landed in it. Check before continuing."
        )
        return [borrowed, typed]
    }
}
