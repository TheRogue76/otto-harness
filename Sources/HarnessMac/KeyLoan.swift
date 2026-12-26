import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// An app's keys taken for one action from the window of it that the user works in, and given back
/// when the action ends.
final class KeyLoan: @unchecked Sendable {
    /// The loan of the action being done; nil outside `during`.
    @TaskLocal static var current: KeyLoan?

    /// How recently the user must have used the mouse or keyboard to count as working in the window
    /// that has the keys of the app in front.
    static let working: TimeInterval = 60
    /// How long the user must have paused before the keys are taken.
    static let pause: TimeInterval = 1.5

    private let lock = NSLock()
    private var lent: (window: UInt32, app: AppRef)?

    /// Runs `action`, and gives the user's window its keys back when it ends, however it ends.
    static func during<Result>(_ action: () async throws -> Result) async throws -> Result {
        let loan = KeyLoan()
        defer { loan.giveBack() }
        return try await $current.withValue(loan) { try await action() }
    }

    /// Whether the user works in the window `focused` of an app, which another window, `wanted`,
    /// is to take the keys from: the app is in front and they used the mouse or keyboard lately.
    static func isInUse(focused: UInt32?, wanted: UInt32, isInFront: Bool, sinceInput: TimeInterval) -> Bool {
        guard let focused, focused != wanted else { return false }
        return isInFront && sinceInput < working
    }

    /// Asks for the keys of `app` for `window`: at once when the user isn't working in another
    /// window of it, and otherwise after a pause of theirs, with the notice that says so. Throws
    /// when they don't pause.
    static func take(for window: WindowService.Window, of app: AppRef) async throws -> Notice? {
        let focused = WindowService.focusedWindowID(of: app)
        let isInFront = await AppControl.frontmostPID() == app.pid
        guard isInUse(focused: focused, wanted: window.info.id, isInFront: isInFront, sinceInput: RealInput.secondsSinceUserInput()),
              let focused else { return nil }
        let title = (try? WindowService.windows(of: app))?.first { $0.info.id == focused }?.info.title ?? ""
        let place = "\(app.name)'s window \(focused) “\(title)”"
        guard await RealInput.waitForUserIdle(quiet: pause) else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "The user is working in \(place), and keys for window \(window.info.id) “\(window.info.title)” would take it away from under them, so nothing was sent. Try again in a moment."
            )
        }
        current?.remember(focused, of: app)
        return Notice(kind: "userInWindow", message: "The user is working in \(place), so the keys waited for a pause, and that window has them back now.")
    }

    private func remember(_ window: UInt32, of app: AppRef) {
        lock.withLock {
            if lent == nil { lent = (window, app) }
        }
    }

    private func giveBack() {
        guard let lent = lock.withLock({ self.lent }) else { return }
        FilePanels.giveKeysBack(to: lent.window, of: lent.app, raising: false)
    }
}
