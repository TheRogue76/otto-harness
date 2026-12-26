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

    private var kept: [Place: Notice] = [:]
    private var given: [Place: (request: FailureSteps, notice: Notice)] = [:]
    private var saidMissing: Set<Place> = []

    /// What the session being answered is to be told of `window` before it is read or acted in: a
    /// notice an earlier request couldn't deliver, that its tree was switched on or its page is
    /// missing, or what `notice` gives. A request that asks again, as one that looks a second time
    /// does, is given the same, and it is kept for the next request when this one fails.
    func due(for window: WindowInfo, _ handle: ElementKey, of app: AppRef) async -> Notice? {
        let place = RequestCaller.owner.map { Place(owner: $0, window: window.id) }
        if let place, let request = RequestCaller.failure, let last = given[place], last.request === request { return last.notice }
        guard let notice = await next(for: window, handle, of: app) else { return nil }
        guard let place, let request = RequestCaller.failure else { return notice }
        if given.count > 200 { given = [:] }
        given[place] = (request, notice)
        request.add { await self.keep(notice, for: window, owner: place.owner) }
        return notice
    }

    private func next(for window: WindowInfo, _ handle: ElementKey, of app: AppRef) async -> Notice? {
        let place = RequestCaller.owner.map { Place(owner: $0, window: window.id) }
        if let place, let notice = kept.removeValue(forKey: place) { return notice }
        guard let tree = await HiddenTrees.shared.prepare(app, window: window, handle) else {
            if let place, await HiddenTrees.shared.isShown(window.id) { saidMissing.remove(place) }
            return await notice(for: window, handle, of: app)
        }
        guard tree.kind == "treeHidden", isBrowser(app), let place else { return tree }
        return saidMissing.insert(place).inserted ? tree : nil
    }

    /// Has the session told `notice` with its next request in `window`.
    func keep(_ notice: Notice, for window: WindowInfo, owner: String? = RequestCaller.owner) {
        guard let owner else { return }
        kept[Place(owner: owner, window: window.id)] = notice
        if kept.count > 200 { kept = [:] }
    }

    /// The notice the session being answered is due for `window`; nil outside a request, in an app
    /// that is no browser, and when there is nothing new.
    func notice(for window: WindowInfo, _ handle: ElementKey, of app: AppRef) async -> Notice? {
        guard let owner = RequestCaller.owner, isBrowser(app) else { return nil }
        let place = Place(owner: owner, window: window.id)
        if let last = tabs[place], let now = Self.showingTab(in: handle.element) {
            tabs[place] = now
            if Self.isAnother(now, than: last) { return Notice(kind: "tabChanged", message: Self.change(from: last, to: now)) }
        }
        guard Self.isCovered(window, pid: app.pid) else {
            told.remove(place)
            return nil
        }
        guard told.insert(place).inserted else { return nil }
        let canKeepDrawing = await HiddenTrees.shared.engine(for: app) == .chromium
        return Notice(
            kind: "coveredPage",
            message: "Other windows cover this one, so its page may have stopped drawing until it shows again." + (canKeepDrawing ? " In a browser that Otto started it wouldn't." : "")
        )
    }

    /// That `window` shows another tab than after the last action of the session being answered, when
    /// it hasn't been told yet; it still hasn't after this.
    func change(in window: WindowInfo, _ handle: ElementKey) -> String? {
        guard let owner = RequestCaller.owner, let last = tabs[Place(owner: owner, window: window.id)],
              let now = Self.showingTab(in: handle.element), Self.isAnother(now, than: last) else { return nil }
        return Self.change(from: last, to: now)
    }

    private static func change(from last: Tab, to now: Tab) -> String {
        "The tab showing is “\(now.title)”, not “\(last.title)” as after your last action in this window."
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
        return parts.showing.map { Tab(element: ElementKey($0), title: parts.title ?? parts.tabName ?? "") }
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

/// Whether an action has itself said which tab it left showing, as one does that goes on after its
/// reply, when the user may switch to another.
final class TabNote: @unchecked Sendable {
    @TaskLocal static var current: TabNote?
    private let lock = NSLock()
    private var made = false

    var isMade: Bool { lock.withLock { made } }

    /// Remembers the tab `window` shows now as the one the action left.
    static func make(in window: WindowInfo?) async {
        guard let note = current, !note.isMade else { return }
        note.lock.withLock { note.made = true }
        await BrowserWatch.shared.acted(in: window)
    }
}

/// What an action leaves to be done when it has ended.
public enum Aftermath {
    /// Runs `action`, gives back the keys it took from a window the user works in, and remembers
    /// the tab it left showing, unless the action has.
    public static func of(_ action: () async throws -> ActionResult) async throws -> ActionResult {
        let note = TabNote()
        let result = try await KeyLoan.during { try await TabNote.$current.withValue(note) { try await action() } }
        if !note.isMade { await BrowserWatch.shared.acted(in: result.window) }
        return result
    }
}
