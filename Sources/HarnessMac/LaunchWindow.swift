import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Which window of a running browser a launch opens its files and addresses in. A browser puts
/// them in the window that was used last, whoever is working there, so Otto makes the right one
/// that window first.
enum LaunchWindow {
    /// A window a new tab could go in, and who works there.
    struct Candidate: Equatable {
        var id: UInt32
        /// Whether the browser would put a new tab there by itself.
        var isNext: Bool
        /// Whether the launching session works there.
        var isOwn: Bool
        /// Whether another session works there.
        var isTaken: Bool
    }

    /// The window of `candidates` a tab should go in: one the session works in, the one the browser
    /// would take unless another session works there, or else another that is free. When every one
    /// is taken it is the one the browser would take, for its claim to refuse.
    static func choose(among candidates: [Candidate]) -> UInt32? {
        let own = candidates.filter(\.isOwn)
        let free = candidates.filter { !$0.isTaken }
        for group in [own, free, candidates] where !group.isEmpty {
            return (group.first(where: \.isNext) ?? group[0]).id
        }
        return nil
    }

    /// Makes the window that files and addresses should open in the one `app` uses next, and claims
    /// it: the window `named`, or for a browser the one `choose` picks. Throws when another session
    /// works there. Returns that window and the one that was used last before, when that is another;
    /// nil when there is no window to choose.
    static func prepare(_ app: AppRef, named: UInt32?, isBrowser: Bool, context: ActionContext) async throws -> (window: WindowService.Window, before: UInt32?)? {
        let windows = (try? WindowService.windows(of: app)) ?? []
        let next = windows.first(where: \.info.main) ?? windows.first(where: \.info.focused) ?? windows.first
        var chosen = named
        if named == nil, isBrowser {
            var candidates: [Candidate] = []
            for window in windows where !window.info.minimized && window.info.subrole != "AXDialog" {
                let key = WindowClaims.key(window: window.info.id)
                let isOwn = await WindowClaims.shared.isHeld(key, by: context.owner)
                let isTaken = await WindowClaims.shared.holder(of: key, besides: context.owner) != nil
                candidates.append(Candidate(id: window.info.id, isNext: window.info.id == next?.info.id, isOwn: isOwn, isTaken: isTaken))
            }
            chosen = choose(among: candidates)
        }
        guard let chosen else { return nil }
        let window = try WindowService.resolve(Target(app: "\(app.pid)", window: chosen), app: app)
        try await context.claim(window, app: app)
        guard chosen != next?.info.id else { return (window, nil) }
        if await AppControl.frontmostPID() == app.pid { try await UserActivity.guardFocusChange(for: "“\(window.info.title)”") }
        makeMain(window.element)
        return (window, next?.info.id)
    }

    /// Makes the window `before` the one `app` uses next again.
    static func giveBack(_ before: UInt32, of app: AppRef) {
        guard let window = (try? WindowService.windows(of: app))?.first(where: { $0.info.id == before }) else { return }
        makeMain(window.element)
    }

    private static func makeMain(_ window: AXUIElement) {
        _ = AX.set(window, "AXMain", kCFBooleanTrue)
        _ = AX.set(window, "AXFocused", kCFBooleanTrue)
    }

    /// Whether the app at `url` opens web addresses.
    static func isBrowser(_ url: URL?) -> Bool {
        guard let url, let types = Bundle(url: url)?.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]] else { return false }
        return types.contains { ($0["CFBundleURLSchemes"] as? [String] ?? []).contains { $0.lowercased() == "https" } }
    }
}

/// Gives the front back to the app that had it when an app started or opened in the background
/// comes forward by itself, as Chromium browsers do.
struct FrontKeeper: Sendable {
    /// The app that had the front before.
    let previous: pid_t?
    private let started = Date()

    /// Remembers which app is in front now.
    init() async {
        previous = await AppControl.frontmostPID()
    }

    /// Whether to take the front from `launched`: it has it, another app had it before, and the user
    /// hasn't clicked since, which may have been what brought it forward.
    static func takesBack(previous: pid_t?, frontmost: pid_t?, launched: pid_t, clicked: Bool) -> Bool {
        guard let previous, previous != launched else { return false }
        return frontmost == launched && !clicked
    }

    /// Gives the front back whenever `launched` comes forward, until the task is cancelled.
    func watch(_ launched: pid_t) -> Task<Void, Never> {
        Task {
            while !Task.isCancelled {
                await giveBack(from: launched)
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }

    /// Gives the front back if `launched` has come forward; true when it did.
    @discardableResult
    func giveBack(from launched: pid_t) async -> Bool {
        let sinceClick = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown)
        let clicked = sinceClick < Date().timeIntervalSince(started)
        let frontmost = await AppControl.frontmostPID()
        guard Self.takesBack(previous: previous, frontmost: frontmost, launched: launched, clicked: clicked), let previous,
              ProcessInspector.exists(previous) else { return false }
        _ = AX.set(AX.application(previous), "AXFrontmost", kCFBooleanTrue)
        return true
    }
}
