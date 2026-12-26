import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// What an agent session should know of a browser's window before it goes on in it, each told once:
/// that another tab shows than after its last action there, and that the window is covered, so that
/// its page may have stopped drawing.
actor BrowserWatch {
    static let shared = BrowserWatch()

    /// A session in a window.
    private struct Place: Hashable {
        var owner: String
        var window: UInt32
    }

    /// A tab, and its title when it was seen.
    struct Tab {
        var element: ElementKey
        var title: String
    }

    private var tabs: [Place: Tab] = [:]
    private var told: Set<Place> = []
    private var browsers: [pid_t: Bool] = [:]

    /// The notice the session being answered is due for `window`; nil outside a request, in an app
    /// that is no browser, and when there is nothing new.
    func notice(for window: WindowInfo, _ handle: ElementKey, of app: AppRef) async -> Notice? {
        guard let owner = RequestCaller.owner, isBrowser(app) else { return nil }
        let place = Place(owner: owner, window: window.id)
        if let last = tabs[place], let now = Self.showingTab(in: handle.element) {
            tabs[place] = now
            if Self.isAnother(now, than: last) {
                return Notice(kind: "tabChanged", message: "The tab showing is “\(now.title)”, not “\(last.title)” as after your last action in this window.")
            }
        }
        guard Self.isCovered(window, pid: app.pid) else {
            told.remove(place)
            return nil
        }
        guard told.insert(place).inserted else { return nil }
        let canKeepDrawing = await HiddenTrees.shared.engine(for: app) == .chromium
        return Notice(
            kind: "coveredPage",
            message: "Other windows cover this one, so its page may have stopped drawing until it shows again." + (canKeepDrawing ? " In a browser that `launch` started it wouldn't." : "")
        )
    }

    /// Remembers which tab `window` shows after an action of the session being answered.
    func acted(in window: WindowInfo?) {
        guard let owner = RequestCaller.owner, let window, isBrowser(window.app) else { return }
        let found = (try? WindowService.windows(of: window.app))?.first { $0.info.id == window.id }
        let place = Place(owner: owner, window: window.id)
        tabs[place] = found.flatMap { Self.showingTab(in: $0.element) }
        if tabs.count > 200 { tabs = tabs.filter { $0.key == place } }
    }

    /// Whether `now` is a tab other than `last`, rather than the same one with a page of another
    /// title in it.
    static func isAnother(_ now: Tab, than last: Tab) -> Bool {
        now.element != last.element && now.title != last.title
    }

    private static func showingTab(in window: AXUIElement) -> Tab? {
        let parts = BrowserWindow(window)
        let title = parts.page.flatMap { AX.label($0) }
        return parts.showing.map { Tab(element: ElementKey($0), title: title ?? AX.label($0) ?? "") }
    }

    private func isBrowser(_ app: AppRef) -> Bool {
        if let known = browsers[app.pid] { return known }
        let found = LaunchWindow.isBrowser(NSRunningApplication(processIdentifier: app.pid)?.bundleURL)
        browsers[app.pid] = found
        return found
    }

    /// Whether other windows hide all of `window`, in a browser that slows a page nobody sees.
    private static func isCovered(_ window: WindowInfo, pid: pid_t) -> Bool {
        guard window.onScreen, !LaunchArguments.wasStarted(pid, with: LaunchArguments.keepAwake),
              let placed = OnScreenWindow.current(of: window.id, ignoring: getpid()) else { return false }
        return WindowCover.hides(placed.frame, under: placed.occluders)
    }
}

/// What an action leaves to be done when it has ended.
public enum Aftermath {
    /// Runs `action`, gives back the keys it took from a window the user works in, and remembers
    /// the tab it left showing.
    public static func of(_ action: () async throws -> ActionResult) async throws -> ActionResult {
        let result = try await KeyLoan.during(action)
        await BrowserWatch.shared.acted(in: result.window)
        return result
    }
}
