import CoreGraphics
import Foundation
import HarnessCore
import HarnessProtocol

/// The user's own keyboard and mouse use.
public enum UserActivity {
    /// Seconds since the user's last key press; infinite when none is known. Keys Otto posted don't
    /// count.
    public static func secondsSinceTyping() -> Double {
        UserInput.seconds(since: [.key])
    }

    /// How long a pause has to be for the user's own request, which comes right after the Return or the
    /// keys it was asked with: long enough for those to be over.
    static let ownPause = 0.2

    /// How long to wait for the user to pause: `quiet` for an agent, and no longer than `ownPause` for a
    /// request of their own.
    static func pause(_ quiet: Double, caller: String? = RequestCaller.owner) -> Double {
        caller == CallerIdentity.personKey ? min(quiet, ownPause) : quiet
    }

    /// Waits until the user has paused typing for `quiet` seconds, or less for their own request. Returns false if they
    /// were still typing when `timeout` ran out.
    public static func waitForTypingPause(quiet: Double = 1.5, timeout: Double = 8) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let quiet = pause(quiet)
        while secondsSinceTyping() < quiet {
            if Date() > deadline { return false }
            try? await Task.sleep(for: .seconds(min(0.2, quiet / 4)))
        }
        return true
    }

    /// Takes focus for `app` only once the user isn't typing; throws if they keep at it.
    static func guardFocusChange(for appName: String) async throws {
        guard await waitForTypingPause() else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "The user is typing, so \(appName) wasn't brought to the front (their keystrokes would land in it). Try again in a moment."
            )
        }
    }

    /// Waits for the user to pause typing before a menu bar extra or a pop-up named `name` opens;
    /// throws if they keep at it.
    static func guardMenuOpening(_ name: String) async throws {
        guard await waitForTypingPause() else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "The user is typing, so “\(name)” wasn't opened (its menu would take their keystrokes). Try again in a moment."
            )
        }
    }

    /// Whether the user pressed a key after `since`.
    static func typed(since: Date) -> Bool {
        UserInput.happened([.key], after: since)
    }

    /// A warning if the user typed after `since`, while an agent had moved focus.
    static func typedSince(_ since: Date, appName: String) -> Notice? {
        guard typed(since: since) else { return nil }
        return Notice(
            kind: "userTyped",
            message: "The user typed while \(appName) was in front; some keystrokes may have landed in it. Check before continuing."
        )
    }
}
