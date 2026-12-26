import Foundation
import HarnessCore
import HarnessProtocol

/// What an agent session should know of a window before it goes on in it, each told once: that its
/// app gives no tree of it, and that a browser shows another tab in it than after the session's
/// last action there.
actor BrowserWatch {
    static let shared = BrowserWatch()

    /// A session in a window.
    private struct Place: Hashable {
        var owner: String
        var window: UInt32
    }

    /// The tab a browser's window shows, by its element, and the title of its page.
    struct Tab: Equatable {
        var path: String
        var title: String
    }

    private var tabs: [Place: Tab] = [:]
    private var toldMissing: Set<Place> = []
    private var kept: [Place: Notice] = [:]
    private var given: [Place: (request: FailureSteps, notice: Notice)] = [:]

    /// What the session being answered is to be told of `window`, which was found as `finding` says
    /// and shows `tab`: one notice at most, the same when one request looks several times, and again
    /// with the next request when this one fails.
    func due(in window: UInt32, finding: HiddenTrees.Finding, tab: Tab?) -> Notice? {
        guard let owner = RequestCaller.owner, let request = RequestCaller.failure else {
            return switch finding {
            case .fine, .bare: nil
            case .missing(let notice), .switchedOn(let notice): notice
            }
        }
        let place = Place(owner: owner, window: window)
        if let last = given[place], last.request === request { return last.notice }
        guard let (notice, takeBack) = next(at: place, finding: finding, tab: tab) else { return nil }
        if given.count > 200 { given = [:] }
        given[place] = (request, notice)
        request.add { await self.undo(takeBack, at: place) }
        return notice
    }

    /// What to restore when a notice didn't reach the session.
    private enum TakeBack {
        case missing
        case switchedOn(Notice)
        case tab(before: Tab, now: Tab)
    }

    private func next(at place: Place, finding: HiddenTrees.Finding, tab: Tab?) -> (Notice, TakeBack)? {
        if finding == .fine, !toldMissing.isEmpty { toldMissing = toldMissing.filter { $0.window != place.window } }
        if case .switchedOn(let notice) = finding { return (notice, .switchedOn(notice)) }
        if let notice = kept.removeValue(forKey: place) { return (notice, .switchedOn(notice)) }
        if case .missing(let notice) = finding {
            return toldMissing.insert(place).inserted ? (notice, .missing) : nil
        }
        guard let now = tab, let last = tabs[place] else { return nil }
        tabs[place] = now
        guard Self.isAnother(now, than: last) else { return nil }
        return (Self.changed(to: now, from: last), .tab(before: last, now: now))
    }

    private func undo(_ takeBack: TakeBack, at place: Place) {
        switch takeBack {
        case .missing: toldMissing.remove(place)
        case .switchedOn(let notice): kept[place] = notice
        case .tab(let before, let now): if tabs[place] == now { tabs[place] = before }
        }
    }

    /// Has the session being answered told `notice` with its next request in `window`.
    func keep(_ notice: Notice, in window: UInt32) {
        guard let owner = RequestCaller.owner else { return }
        if kept.count > 200 { kept = [:] }
        kept[Place(owner: owner, window: window)] = notice
    }

    /// Remembers which tab `window` shows after an action of the session being answered; nil forgets
    /// it.
    func acted(in window: UInt32, showing tab: Tab?) {
        guard let owner = RequestCaller.owner else { return }
        if tabs.count > 200 { tabs = [:] }
        tabs[Place(owner: owner, window: window)] = tab
    }

    /// Whether `now` is a tab other than `last`, rather than the same one with another page in it,
    /// or one that shows the same.
    static func isAnother(_ now: Tab, than last: Tab) -> Bool {
        now.path != last.path && now.title != last.title
    }

    static func changed(to now: Tab, from last: Tab) -> Notice {
        Notice(kind: "tabChanged", message: "The tab showing is “\(now.title)”, not “\(last.title)” as after your last action in this window.")
    }

    /// The tab that shows in the browser window at `window`; nil when none is selected, or several
    /// are.
    static func showingTab(in window: String, of items: [ATSPIItem]) -> Tab? {
        let selected = items.filter { $0.role == ATSPIRoles.tab && $0.states.contains(.selected) }
        guard !selected.isEmpty else { return nil }
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        guard let holder = byPath[window] else { return nil }
        let own = selected.filter { AppWindows.holdersOutsidePages(of: $0, byPath: byPath)?.last?.path == window }
        return own.count == 1 ? Tab(path: own[0].path, title: title(ofPageIn: holder.name)) : nil
    }

    /// The title of the page a browser's window named `title` shows: without the browser's name,
    /// which comes last after a dash.
    static func title(ofPageIn title: String) -> String {
        let ends = [" — ", " - ", " – "].compactMap { title.range(of: $0, options: .backwards)?.lowerBound }
        return ends.max().map { String(title[..<$0]) } ?? title
    }
}
