import AppKit
import ApplicationServices
import HarnessCore
import HarnessProtocol

/// Closes a tab by the action it offers accessibility for that, which closes that one whichever shows,
/// and needs neither the front nor the app's keys.
public enum TabClosing {
    /// How long a tab is given to close.
    static let patience: Duration = .seconds(2)
    /// How long it is before a dialog is looked for that asks first.
    static let dialogPatience: Duration = .milliseconds(150)

    /// The action among `actions` that closes a tab, by what it calls, since its name is in the
    /// user's language.
    static func action(among actions: [String]) -> String? {
        actions.first { $0.contains("Selector:_closeButtonClicked:") }
    }

    /// What became of a window's tabs after one was to be closed.
    enum Outcome: Equatable {
        case stillOpen
        /// It is gone, and so are this many others.
        case closed(others: Int)
    }

    /// The outcome for the tab `closing` of `before`, with the tabs there are `now`. A window that is
    /// left with one tab shows none.
    static func outcome<Tab: Hashable>(of closing: Tab, before: [Tab], now: [Tab]) -> Outcome {
        if now.isEmpty { return before.count == 2 ? .closed(others: 0) : .stillOpen }
        guard !now.contains(closing) else { return .stillOpen }
        return .closed(others: Set(before).subtracting(now).count - 1)
    }

    public static func close(_ params: CloseTabMethod.Params, context: ActionContext = .unattended) async throws -> ActionResult {
        guard params.target.simulatorDevice == nil, params.target.androidDevice == nil else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Tabs are closed on the Mac only; press the button for it here.")
        }
        let app = try await TargetResolver.app(params.target)
        try OwnUI.refuse(app)
        let window = try WindowService.resolve(await TargetResolver.target(params.target, holding: params.tab), app: app)
        try await context.claim(window, app: app)
        var notices = [try await Snapshotter.prepare(window, app: app)].compactMap(\.self)
        let tab = try Snapshotter.element(for: params.tab, app: app)
        guard let action = action(among: AX.actions(tab)), let bar = AX.element(tab, "AXParent") else {
            throw CloseTabMethod.unsupported(params.tab, key: "cmd")
        }
        let dialogs = BrowserDialogs(over: window, of: app)
        if let dialog = dialogs.first(onlyNew: false) {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) shows a dialog: \(dialog.words). Answer it first.")
        }
        AX.setTimeout(bar, seconds: 0.5)
        AX.setTimeout(tab, seconds: 0.5)
        let before = tabs(in: bar)
        let title = AX.label(tab) ?? ""
        guard before.count > 1 else {
            throw RPCError(code: RPCErrorCode.failed, message: "“\(title)” is this window's only tab, so closing it closes the window: window close does that.")
        }
        let wasShowing = isShowing(tab)
        try await context.throwIfStopped()
        context.early?.wait.begin(in: app, window: window.info.id)
        let keeping = await FrontKeeper().watch(app.pid)
        defer { keeping.cancel() }
        let error = AX.perform(tab, action)
        guard [.success, .cannotComplete].contains(error) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Couldn't close the tab “\(title)” (AX error \(error.rawValue)).")
        }

        let started = ContinuousClock.now
        while true {
            if case .closed(let others) = outcome(of: ElementKey(tab), before: before, now: tabs(in: bar)) {
                if others > 0 { notices.append(Notice(kind: "tabsClosed", message: "\(others) more of its tabs closed meanwhile.")) }
                break
            }
            let elapsed = ContinuousClock.now - started
            if elapsed >= dialogPatience, let dialog = dialogs.first(onlyNew: true) {
                let shows = !wasShowing && isShowing(tab) ? ", and shows now" : ""
                throw RPCError(
                    code: RPCErrorCode.failed,
                    message: "\(app.name) asks before it closes the tab “\(title)”: \(dialog.words). The tab is still open\(shows); press one of these buttons."
                )
            }
            guard elapsed < patience else { throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) didn't close the tab “\(title)”.") }
            try? await Task.sleep(for: .milliseconds(20))
        }

        var info = window.info
        info.title = AX.string(window.element, "AXTitle") ?? info.title
        if wasShowing { notices.append(Notice(kind: "tabShows", message: "“\(ShownTab(in: window.element).title)” shows now.")) }
        let result = ActionResult(
            app: app, window: info, element: UINode(ref: params.tab, role: "AXRadioButton", subrole: "AXTabButton", label: title),
            performed: "closed the tab “\(title)”", via: "AX", notices: notices, effect: "confirmed"
        )
        await TabNote.make(in: info)
        context.early?.reply(result)
        _ = await Settle.untilStill(Target(app: String(app.pid), window: info.id), limit: .seconds(2), wait: context.early?.wait)
        context.early?.wait.markSettled()
        return result
    }

    private static func isShowing(_ tab: AXUIElement) -> Bool {
        AX.value(tab) == "1" || (AX.attribute(tab, "AXSelected") as? Bool) == true
    }

    private static func tabs(in bar: AXUIElement) -> [ElementKey] {
        AX.children(bar).filter { AX.string($0, "AXSubrole") == "AXTabButton" || AX.role($0) == "AXTab" }.map { ElementKey($0) }
    }
}
