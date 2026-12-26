import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Gives the front back when an app started or opened in the background comes forward by itself, as
/// Chromium browsers do, to the app that had it last. It is over after about a second, or as soon as
/// the user does anything, since they may have brought the app forward themselves.
struct FrontKeeper: Sendable {
    /// How long after the app first came forward it is still given back, since some do so twice.
    static let patience: TimeInterval = 1

    /// What to do about the front, look by look.
    struct Watch: Equatable {
        enum Step: Equatable {
            case wait
            case giveBack(pid_t)
            case stop
        }

        /// The app the front goes back to: the last one that had it and wasn't the launched one.
        private(set) var last: pid_t?
        private let launched: pid_t
        private var cameForward: Date?

        init(last: pid_t?, launched: pid_t) {
            self.last = last == launched ? nil : last
            self.launched = launched
        }

        /// What to do with `front` in front at `now`; `userActed` when the user has pressed a key or
        /// clicked since the launch began, and `isTaken` while a session has the real mouse and
        /// keyboard, which bring apps forward on purpose.
        mutating func look(front: pid_t?, at now: Date, userActed: Bool, isTaken: Bool) -> Step {
            if userActed { return .stop }
            if let cameForward, now.timeIntervalSince(cameForward) > FrontKeeper.patience { return .stop }
            guard front == launched else {
                if let front { last = front }
                return .wait
            }
            guard let last else { return .stop }
            if isTaken { return .wait }
            if cameForward == nil { cameForward = now }
            return .giveBack(last)
        }
    }

    private let previous: pid_t?
    private let started = Date()

    /// Remembers which app is in front now.
    init() async {
        previous = await AppControl.frontmostPID()
    }

    /// Watches the front for the app `launched` until there is nothing more to give back or the task
    /// is cancelled.
    func watch(_ launched: pid_t) -> Task<Void, Never> {
        Task {
            var watch = Watch(last: previous, launched: launched)
            while !Task.isCancelled {
                let front = await AppControl.frontmostPID()
                let isTaken = await RealInput.Lease.shared.status().holder != nil
                let userActed = UserInput.happened([.key, .click], after: started)
                switch watch.look(front: front, at: Date(), userActed: userActed, isTaken: isTaken) {
                case .stop: return
                case .giveBack(let last) where ProcessInspector.exists(last): _ = AX.set(AX.application(last), "AXFrontmost", kCFBooleanTrue)
                case .giveBack, .wait: break
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }
}
