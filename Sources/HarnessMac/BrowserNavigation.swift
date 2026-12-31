import AppKit
import ApplicationServices
import HarnessCore
import HarnessProtocol

/// Loads addresses in a browser's tabs and opens tabs, through the window's address bar.
public enum BrowserNavigation {
    /// How long a reply waits for the page to have loaded, to give its title.
    static let titlePatience: Duration = .milliseconds(1500)
    /// How long a page is waited for after an early reply, for the requests that read it.
    static let loadPatience: Duration = .seconds(10)
    /// How long the browser's own page about an address that didn't load is searched for its error.
    static let errorPatience: Duration = .milliseconds(600)
    /// How long a page is given to load before a dialog in its way is looked for.
    static let dialogPatience: Duration = .milliseconds(250)
    /// How long an address that was sent is given to be taken before it may be sent again.
    static let takenPatience: Duration = .milliseconds(800)
    /// How long a browser that doesn't answer is asked whether it took one.
    static let silencePatience: Duration = .seconds(3)

    /// Loads `params.url` in the tab they name, the one showing or a new one: sets it in the address
    /// bar and has the browser load it, which leaves the user's app in front.
    public static func navigate(_ params: NavigateMethod.Params, context: ActionContext = .unattended) async throws -> ActionResult {
        guard params.target.simulatorDevice == nil, params.target.androidDevice == nil else {
            throw NavigateMethod.unsupported("A phone")
        }
        let address: WebAddress
        do {
            address = try WebAddress(params.url)
        } catch let refusal as WebAddress.Refusal {
            throw RPCError(code: RPCErrorCode.invalidParams, message: refusal.message)
        }
        let app = try await TargetResolver.app(params.target)
        try OwnUI.refuse(app)
        guard let kind = await BrowserKind.of(app) else { throw NavigateMethod.unsupported(app.name) }
        let target = await TargetResolver.target(params.target, holding: params.tab)
        var window = try WindowService.resolve(target, app: app)
        let begun = ShownTab(in: window.element)
        try check(window, app: app)
        try await context.claim(window, app: app)
        var notices: [Notice] = []
        if isUnnamed(params), let changed = await BrowserWatch.shared.change(in: window.info, ElementKey(window.element)) { throw insist(changed) }
        if let notice = try await Snapshotter.prepare(window, app: app), notice.kind != "tabChanged" { notices.append(notice) }

        let turn = try await context.takeTurn()
        if let notice = turn.notice { notices.append(notice) }
        do {
            try await makeWay(in: window, app: app, borrowing: kind == .chromium || params.newTab == true, context: context)
            window = try WindowService.resolve(Target(app: String(app.pid), window: window.info.id), app: app)
            try check(window, app: app)
            if isUnnamed(params), let changed = begun.change(to: await ShownTab.read(in: window.element)) { throw insist(changed) }
            var line = Line(
                address: address, isNewTab: params.newTab == true, tab: params.tab, kind: kind, app: app, window: window, context: context,
                had: WindowService.focusedWindowID(of: app), dialogs: BrowserDialogs(over: window, of: app)
            )
            let front = await FrontKeeper()
            do {
                try await line.send()
            } catch {
                _ = line.returnKeys()
                throw error
            }
            notices += line.returnKeys()
            await context.endTurn(turn.token)
            let watching = front.watch(app.pid)
            defer { watching.cancel() }
            return try await line.outcome(notices)
        } catch {
            await context.endTurn(turn.token)
            throw error
        }
    }

    /// Whether the line names no tab, so that whichever shows would be replaced.
    private static func isUnnamed(_ params: NavigateMethod.Params) -> Bool {
        params.tab == nil && params.newTab != true
    }

    /// The refusal to load an address in a tab other than the caller last saw showing.
    static func insist(_ why: String) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(why) Nothing was loaded, so that it isn't replaced unasked. To load the address there all the same, name the tab, go <url> in \"<its title>\", or look first."
        )
    }

    /// Throws when an address set in the window wouldn't be loaded, or a dialog of the browser's
    /// would take the key that loads it.
    private static func check(_ window: WindowService.Window, app: AppRef) throws {
        let name = "window \(window.info.id) “\(window.info.title)”"
        if window.info.minimized {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) loads nothing in a minimized window, and \(name) is minimized. window restore brings it back.")
        }
        if BrowserDialogs.isDialog(window) {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) shows a dialog: \(Notices.words(of: window.element) ?? "it says nothing"). Answer it first.")
        }
        if let dialog = BrowserDialogs(over: window, of: app).first(onlyNew: false) {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) shows a dialog in front of \(name): \(dialog.words). Answer it first.")
        }
    }

    /// Waits for a pause of the user's when they are working in the browser: in this window, or in
    /// another whose keys the line needs, which are then borrowed.
    private static func makeWay(in window: WindowService.Window, app: AppRef, borrowing: Bool, context: ActionContext) async throws {
        try await context.throwIfStopped()
        if borrowing, try await KeyLoan.take(for: window, of: app, context: context) { return }
        guard await AppControl.frontmostPID() == app.pid, WindowService.focusedWindowID(of: app) == window.info.id else { return }
        guard try await RealInput.waitForUserIdle(quiet: KeyLoan.pause, context: context) else {
            throw RPCError(code: RPCErrorCode.failed, message: "The user is working in window \(window.info.id) “\(window.info.title)”, so nothing was loaded in it. Try again in a moment.")
        }
    }

    /// The error for a tab that shows the browser's own page about an address that didn't load, with
    /// what that page says; nil for any other page.
    static func failure(on state: PageState, asked address: WebAddress, window: WindowService.Window, app: AppRef) async -> RPCError? {
        guard PageVerdict.isErrorPage(state.url) else { return nil }
        let deadline = ContinuousClock.now + errorPatience
        var said: String?
        while ContinuousClock.now < deadline {
            if let shown = ElementSearch.page(in: AXReader(maxNodes: 4000, maxDepth: 60, timeBudget: 1).read(window.content)) {
                said = PageVerdict.errorCode(in: shown) ?? PageVerdict.texts(in: shown)
                if let said, !said.hasSuffix("_STARTED") { break }
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
        return RPCError(
            code: RPCErrorCode.failed,
            message: "\(WebAddress.recorded(address.text)) didn't load\(said.map { ": \($0)" } ?? ""). The tab shows \(app.name)'s own page about it."
        )
    }

    /// What to say of a page after a reply that it was still loading; nil while it is.
    static func later(_ page: LoadedPage) -> Notice? {
        switch page.state {
        case .loaded: Notice(kind: "pageLoaded", message: "The page has loaded: \(page.title.map { "“\($0)”" } ?? page.url).")
        case .stayed: Notice(kind: "pageLoaded", message: "The tab is still \(page.url.isEmpty ? "empty" : "at \(page.url)").")
        case .closed: Notice(kind: "pageLoaded", message: "The tab that was opened closed again.")
        case .loading: nil
        }
    }

    /// The result for a page, loaded in the tab `tab` when one was named.
    static func result(_ page: LoadedPage, tab: UINode?, window: WindowService.Window, app: AppRef, notices: [Notice]) -> ActionResult {
        let (asked, url) = (WebAddress.recorded(page.asked), WebAddress.recorded(page.url))
        let title = page.title.map { "“\($0)” at " } ?? ""
        let performed = switch page.state {
        case .loaded: "loaded \(title)\(url)"
        case .loading: "is loading \(asked)"
        case .stayed: "sent \(asked), and the tab is still \(url.isEmpty ? "empty" : "at \(url)")"
        case .closed: "sent \(asked), and the tab opened for it closed again"
        }
        var info = window.info
        info.title = AX.string(window.element, "AXTitle") ?? info.title
        var result = ActionResult(
            app: app, window: info, element: tab, performed: (page.isNewTab ? "opened a tab: " : "") + performed, via: "AX",
            notices: notices, effect: [.stayed, .closed].contains(page.state) ? "noChange" : "confirmed"
        )
        result.page = page
        return result
    }

    static func waitUntil(within patience: Duration, _ isSo: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + patience
        while !isSo() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }
}

/// The tab a browser's window shows, by what tells it from another: its own element, or the page's
/// where no tab is given.
struct ShownTab: Equatable {
    var tab: ElementKey?
    var page: ElementKey?
    var title: String

    init(tab: ElementKey?, page: ElementKey?, title: String) {
        (self.tab, self.page, self.title) = (tab, page, title)
    }

    init(in window: AXUIElement) {
        let parts = BrowserWindow(window)
        self.init(tab: parts.showing.map { ElementKey($0) }, page: parts.page.map { ElementKey($0) }, title: parts.title ?? parts.tabName ?? "")
    }

    /// Whether the window told nothing, as Safari's does for a moment while its page is busy.
    var isUnread: Bool { tab == nil && page == nil && title.isEmpty }

    /// The tab `window` shows, asked again for a moment while it tells nothing.
    static func read(in window: AXUIElement) async -> ShownTab {
        var shown = ShownTab(in: window)
        _ = await BrowserNavigation.waitUntil(within: .milliseconds(400)) {
            if shown.isUnread { shown = ShownTab(in: window) }
            return !shown.isUnread
        }
        return shown
    }

    /// What changed when `now` is another tab than this one; nil for the same, and when nothing could be read of it.
    func change(to now: ShownTab) -> String? {
        guard !now.isUnread else { return nil }
        let isAnother = tab == nil && now.tab == nil ? page != now.page : tab != now.tab
        return isAnother ? "The tab showing is “\(now.title)” now, and was “\(title)” when the line began." : nil
    }
}

extension BrowserNavigation {
    /// One line being carried out, from the address bar to the page.
    struct Line {
        var address: WebAddress
        var isNewTab: Bool
        /// The ref of the tab named, when one was.
        var tab: String?
        var kind: BrowserKind
        var app: AppRef
        var window: WindowService.Window
        var context: ActionContext
        /// The window that had the app's keys before.
        var had: UInt32?
        var dialogs: BrowserDialogs
        private var before = PageState(page: nil, url: "")
        private var controls: BrowserControls?
        private var named: UINode?

        init(
            address: WebAddress, isNewTab: Bool, tab: String?, kind: BrowserKind, app: AppRef, window: WindowService.Window, context: ActionContext,
            had: UInt32?, dialogs: BrowserDialogs
        ) {
            (self.address, self.isNewTab, self.tab, self.kind) = (address, isNewTab, tab, kind)
            (self.app, self.window, self.context, self.had, self.dialogs) = (app, window, context, had, dialogs)
        }

        /// Shows the tab named or opens Safari's, puts the address in the bar and has it loaded.
        mutating func send() async throws {
            if let tab { try await show(tab) }
            if isNewTab, kind == .safari { try await openTab() }
            let controls = try await findControls()
            self.controls = controls
            before = state(controls)
            if let tab { named = UINode(ref: tab, role: "AXRadioButton", subrole: "AXTabButton", label: before.title) }
            context.early?.wait.begin(in: app, window: window.info.id)
            try await load(controls)
        }

        private func findControls() async throws -> BrowserControls {
            if let controls = await BrowserControls(window.element, of: app) { return controls }
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(app.name)'s window \(window.info.id) “\(window.info.title)” shows no address bar to accessibility, so nothing was opened. An open find bar hides it: press the button that closes that. launch <url> opens an address with it."
            )
        }

        private func state(_ controls: BrowserControls) -> PageState { PageState(of: window.element, controls: controls, kind: kind) }

        private var hasKeys: Bool { WindowService.focusedWindowID(of: app) == window.info.id }

        /// Shows the tab `ref`, unless it shows already.
        private func show(_ ref: String) async throws {
            let tab = try Snapshotter.element(for: ref, app: app)
            func isShowing() -> Bool { AX.role(tab) == "AXWindow" || AX.value(tab) == "1" || (AX.attribute(tab, "AXSelected") as? Bool) == true }
            guard !isShowing() else { return }
            AX.perform(tab, "AXPress")
            let isShown = await waitUntil(within: .seconds(1), isShowing)
            try await context.throwIfStopped()
            guard isShown else { throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) didn't show the tab \(ref), so nothing was loaded.") }
            try? await Task.sleep(for: .milliseconds(60))
        }

        /// Opens a tab in a window of Safari's with its menu item for it, which works in the window
        /// that has the app's keys, and returns once another tab shows and its bar holds still.
        private func openTab() async throws {
            guard let item = BrowserControls.newTabItem(of: app) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) has no menu item for a new tab, so nothing was opened. launch <url> opens an address with it.")
            }
            let (shown, count) = (ShownTab(in: window.element), tabs())
            takeKeys(anyway: false)
            guard await waitUntil(within: .milliseconds(600), { hasKeys }) else { throw noKeys }
            try await context.throwIfStopped()
            guard hasKeys else { throw noKeys }
            AX.perform(item, "AXPress")
            guard await waitUntil(within: .seconds(2), { isOpened(since: shown, count: count) }) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) didn't open a tab in window \(window.info.id) “\(window.info.title)”, so nothing was loaded.")
            }
            var held: String?
            for _ in 0..<8 {
                let now = (await BrowserControls(window.element, of: app)).map { AX.value($0.bar) ?? "" }
                if now != nil, now == held { return }
                held = now
                try? await Task.sleep(for: .milliseconds(60))
            }
        }

        private func tabs() -> Int? { PageState.tabs(beside: BrowserWindow(window.element).showing) }

        /// Whether the window has a tab more than `count`, or shows another than `shown`.
        private func isOpened(since shown: ShownTab, count: Int?) -> Bool {
            let now = ShownTab(in: window.element)
            guard now.tab != nil || shown.tab == nil else { return false }
            if let count, let more = tabs() { return more > count && now.tab != shown.tab }
            return now.change(to: shown) != nil
        }

        private var noKeys: RPCError {
            RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s window \(window.info.id) “\(window.info.title)” didn't take the app's keys, so nothing was opened.")
        }

        /// Makes the window the one its app sends keys to, without bringing the app to the front; when
        /// it is that window already, only `anyway`.
        private func takeKeys(anyway: Bool) {
            guard anyway || !hasKeys else { return }
            AX.set(window.element, "AXMain", kCFBooleanTrue)
            AX.set(window.element, "AXFocused", kCFBooleanTrue)
        }

        /// Gives the app's keys back to the window that had them, also from a dialog that the address
        /// brought up, and says so when that is the user's; leaves them when they have gone elsewhere
        /// by themselves.
        func returnKeys() -> [Notice] {
            let isOnDialog = !hasKeys && had != WindowService.focusedWindowID(of: app) && dialogs.first(onlyNew: true) != nil
            let loan = KeyLoan.current.flatMap { $0.isOut ? $0 : nil }
            if let loan, !isOnDialog { return loan.giveBack() }
            if let had, had != window.info.id, hasKeys || isOnDialog { FilePanels.giveKeysBack(to: had, of: app, raising: false) }
            guard let loan, let had else { return [] }
            _ = loan.giveBack()
            return KeyLoan.notices(.returned, from: had, to: window.info.id, appName: app.name, userTyped: false)
        }

        /// Sets the address in the address bar and has the browser load it: in Safari by confirming
        /// the field, and in a Chromium browser with return, or option and return for a new tab, for
        /// which the window has the app's keys for a moment. The space after the address keeps the
        /// browser from completing it to a longer one it knows, and one more is added when it completes
        /// that. It is sent again only when the browser is sure not to have taken it, and the bar holds
        /// what it held when it wasn't sent.
        private func load(_ controls: BrowserControls) async throws {
            let bar = controls.bar
            let stood = AX.value(bar) ?? ""
            let key = try KeyCombo.parse(isNewTab ? "opt+return" : "return", layout: .us)
            try await leavingAsItWas({ if AX.value(bar) != stood { AX.set(bar, "AXValue", stood as CFString) } }) { isSent in
                for attempt in 0..<3 {
                    try await context.throwIfStopped()
                    let text = address.text + String(repeating: " ", count: attempt + 1)
                    if kind == .chromium {
                        takeKeys(anyway: attempt > 0)
                        guard await waitUntil(within: .milliseconds(600), { hasKeys }) else { continue }
                    }
                    AX.set(bar, "AXFocused", kCFBooleanTrue)
                    AX.set(bar, "AXValue", text as CFString)
                    _ = await waitUntil(within: .milliseconds(400)) { AX.value(bar)?.hasPrefix(text) == true }
                    guard AX.value(bar) == text else { continue }
                    if kind == .safari {
                        try await context.throwIfStopped()
                        AX.perform(bar, "AXConfirm")
                    } else {
                        guard await waitUntil(within: .milliseconds(400), { (AX.attribute(bar, "AXFocused") as? Bool) == true }) else { continue }
                        try await context.throwIfStopped()
                        guard hasKeys, AX.value(bar) == text else { continue }
                        ActionService.post(key, to: app.pid)
                    }
                    let taken = await taken(text, controls)
                    guard taken.allowsAnother(inNewTab: isNewTab && kind == .chromium, tabs: before.tabs) else {
                        isSent = true
                        return
                    }
                }
                throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s address bar didn't load the address, which was tried three times. launch <url> opens it in a tab.")
            }
        }

        /// The notice for a dialog that a page shows once it has loaded.
        private func shown(_ dialog: BrowserDialogs.Dialog) -> Notice {
            Notice(kind: "dialogInFront", message: "The page shows a dialog: \(dialog.words).")
        }

        /// Whether the browser has taken the address sent as `text`. A browser that is busy answers
        /// late or not at all, so the last look is made after it has answered in good time.
        private func taken(_ text: String, _ controls: BrowserControls) async -> AddressTaken {
            let started = ContinuousClock.now
            while true {
                let asked = ContinuousClock.now
                let isLate = asked - started >= takenPatience
                let now = isLate ? state(controls) : PageState(page: nil, url: "", reload: PageState.saying(controls.reload))
                let answer = AddressTaken.by(AX.value(controls.bar), now, before: before, sent: text)
                if answer == .yes { return .yes }
                let wasSlow = ContinuousClock.now - asked > .milliseconds(250)
                if isLate, answer == .no, !wasSlow { return .no }
                if asked - started >= silencePatience { return .unknown }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }

        /// What came of the address: replies once the page has loaded, or is loading and
        /// `titlePatience` is over, and then goes on until it has loaded and the window is still, which
        /// requests that read the window wait for. What it ends with has nothing to add about the
        /// effect, which the reply gave.
        func outcome(_ notices: [Notice]) async throws -> ActionResult {
            guard let controls else { throw noKeys }
            let started = ContinuousClock.now
            let wait = context.early?.wait
            let idle = kind == .chromium ? IdleReload.shared.content(for: app.pid, seen: before) : nil
            var isLoading = false
            while true {
                let state = state(controls)
                let elapsed = ContinuousClock.now - started
                let verdict = PageVerdict.of(state, before: before, asked: address, isNewTab: isNewTab && kind == .chromium, idle: idle, elapsed: elapsed)
                let dialog = verdict != nil || elapsed >= dialogPatience ? dialogs.first(onlyNew: true) : nil
                if let dialog {
                    _ = returnKeys()
                    guard verdict == .loaded else {
                        let isHolding = had != window.info.id && WindowService.focusedWindowID(of: app) == WindowService.windowID(of: dialog.element.element)
                        let hold = isHolding ? "holds all of \(app.name)'s windows until it is answered" : "is left open"
                        throw RPCError(
                            code: RPCErrorCode.failed,
                            message: "\(app.name) shows a dialog before \(WebAddress.recorded(address.text)) has loaded: \(dialog.words). It \(hold); press one of its buttons, then look."
                        )
                    }
                }
                if verdict != nil || elapsed >= (isLoading ? loadPatience : titlePatience) || wait?.isCut == true {
                    let isThere = state.tabs.flatMap { now in before.tabs.map { now > $0 } } ?? (verdict != .closed)
                    let page = LoadedPage(
                        state: verdict ?? .loading, asked: address.text, url: state.url,
                        title: verdict == .loaded && !state.title.isEmpty ? state.title : nil, isNewTab: isNewTab && (kind == .safari || isThere)
                    )
                    if page.state == .loaded, let failure = await failure(on: state, asked: address, window: window, app: app) { throw failure }
                    let said = [isLoading ? later(page) : nil, dialog.map(shown)]
                    let result = result(page, tab: named, window: window, app: app, notices: notices + said.compactMap(\.self))
                    await TabNote.make(in: result.window)
                    context.early?.reply(result)
                    guard page.state == .loading, !isLoading, let wait, !wait.isCut else {
                        _ = await Settle.untilStill(Target(app: String(app.pid), window: window.info.id), limit: .seconds(2), wait: wait)
                        if page.state == .loaded, kind == .chromium { IdleReload.shared.learn(self.state(controls), of: app.pid) }
                        wait?.markSettled()
                        var settled = result
                        if context.early != nil { settled.effect = "confirmed" }
                        if dialog == nil, let dialog = dialogs.first(onlyNew: true) {
                            _ = returnKeys()
                            settled.notices.append(shown(dialog))
                        }
                        return settled
                    }
                    isLoading = true
                }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    /// Runs `body`, and `restore` when it ends, however it ends, without having set its flag.
    static func leavingAsItWas(_ restore: () -> Void, _ body: (inout Bool) async throws -> Void) async throws {
        var isDone = false
        defer { if !isDone { restore() } }
        try await body(&isDone)
    }
}
