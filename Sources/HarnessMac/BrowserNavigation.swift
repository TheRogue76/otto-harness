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
    /// How long a page titled like an error page is searched for its error.
    static let errorPatience: Duration = .milliseconds(600)
    /// How long an address bar that is as it was before is given to change.
    static let startPatience: Duration = .milliseconds(400)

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
        guard LaunchWindow.isBrowser(NSRunningApplication(processIdentifier: app.pid)?.bundleURL) else { throw NavigateMethod.unsupported(app.name) }
        let target = await TargetResolver.target(params.target, holding: params.tab)
        let window = try WindowService.resolve(target, app: app)
        try check(window, app: app)
        try await context.claim(window, app: app)
        guard var controls = await BrowserControls(window.element, of: app) else { throw noBar(window.info) }
        _ = await HiddenTrees.shared.prepare(app, window: window.info, ElementKey(window.element))

        var notices: [Notice] = []
        let turn = try await context.takeTurn()
        if let notice = turn.notice { notices.append(notice) }
        let before: PageState
        do {
            try await makeWay(in: window, app: app, context: context)
            if let ref = params.tab { try await show(ref, in: window, app: app, context: context) }
            if params.newTab == true, controls.isSafari {
                try await openTab(in: window, app: app)
                if let now = await BrowserControls(window.element, of: app) { controls = now }
            }
            before = PageState(of: window.element, controls: controls)
            context.early?.wait.begin(in: app, window: window.info.id)
            try await load(address, inNewTab: params.newTab == true, controls: controls, window: window, app: app, context: context)
            notices += KeyLoan.current?.giveBack() ?? []
            await context.endTurn(turn.token)
        } catch {
            await context.endTurn(turn.token)
            throw error
        }
        return try await outcome(of: address, from: before, isNewTab: params.newTab == true, controls: controls, window: window, app: app, context: context, notices: notices)
    }

    /// Throws when an address set in the window wouldn't be loaded, or a dialog of the browser's
    /// would take the key that loads it.
    private static func check(_ window: WindowService.Window, app: AppRef) throws {
        let name = "window \(window.info.id) “\(window.info.title)”"
        if window.info.minimized {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) loads nothing in a minimized window, and \(name) is minimized. `window restore` brings it back.")
        }
        let isDialog = AppControl.dialogNotice(role: "AXWindow", subrole: window.info.subrole, title: nil, appName: app.name) != nil
        if isDialog, AX.element(window.element, "AXMinimizeButton") == nil {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) shows a dialog\(Notices.systemDialog(pid: app.pid).map { ": \($0)" } ?? ""). Answer it first.")
        }
        if window.info.hasSheet || AppControl.dialogInFront(of: window, app: app) != nil {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) shows a dialog in front of \(name)\(dialog(of: app, besides: window).map { ": \($0)" } ?? ""). Answer it first.")
        }
    }

    private static func noBar(_ window: WindowInfo) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(window.app.name)'s window \(window.id) “\(window.title)” shows no address bar to accessibility, so nothing was opened. An open find bar hides it: press the button that closes that. `launch <url>` opens an address with it."
        )
    }

    /// Waits for a pause of the user's when they are working in the browser, in another window or in
    /// this one. The keys of another are then borrowed, and `giveKeysBack` gives them back.
    private static func makeWay(in window: WindowService.Window, app: AppRef, context: ActionContext) async throws {
        try await context.throwIfStopped()
        if try await KeyLoan.take(for: window, of: app, context: context) { return }
        guard await AppControl.frontmostPID() == app.pid, WindowService.focusedWindowID(of: app) == window.info.id else { return }
        guard try await RealInput.waitForUserIdle(quiet: KeyLoan.pause, context: context) else {
            throw RPCError(code: RPCErrorCode.failed, message: "The user is working in window \(window.info.id) “\(window.info.title)”, so nothing was loaded in it. Try again in a moment.")
        }
    }

    /// Shows the tab `ref`, unless it shows already.
    private static func show(_ ref: String, in window: WindowService.Window, app: AppRef, context: ActionContext) async throws {
        let tab = try Snapshotter.element(for: ref, app: app)
        func isShowing() -> Bool { AX.value(tab) == "1" || (AX.attribute(tab, "AXSelected") as? Bool) == true }
        guard !isShowing() else { return }
        AX.perform(tab, "AXPress")
        let deadline = ContinuousClock.now + .seconds(1)
        while !isShowing() {
            try await context.throwIfStopped()
            guard ContinuousClock.now < deadline else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) didn't show the tab \(ref), so nothing was loaded.")
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        try? await Task.sleep(for: .milliseconds(60))
    }

    /// Opens a tab in a window of Safari's with its menu item for it, and returns once it shows.
    private static func openTab(in window: WindowService.Window, app: AppRef) async throws {
        func isNew() async -> Bool {
            guard let bar = await BrowserControls(window.element, of: app)?.bar, (AX.value(bar) ?? "").isEmpty else { return false }
            return BrowserWindow(window.element).showing.map { ElementKey($0) } != before
        }
        let before = BrowserWindow(window.element).showing.map { ElementKey($0) }
        guard let item = BrowserControls.newTabItem(of: app) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) has no menu item for a new tab, so nothing was opened. `launch <url>` opens an address with it.")
        }
        let had = WindowService.focusedWindowID(of: app)
        takeKeys(for: window, of: app)
        AX.perform(item, "AXPress")
        let deadline = ContinuousClock.now + .seconds(2)
        var isOpen = await isNew()
        while !isOpen, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            isOpen = await isNew()
        }
        giveKeysBack(to: had, from: window, of: app)
        guard isOpen else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) didn't open a tab in window \(window.info.id) “\(window.info.title)”, so nothing was loaded.")
        }
    }

    /// Makes the window the one its app sends keys to, without bringing the app to the front; when it
    /// is that window already, only `anyway`.
    private static func takeKeys(for window: WindowService.Window, of app: AppRef, anyway: Bool = false) {
        guard anyway || WindowService.focusedWindowID(of: app) != window.info.id else { return }
        AX.set(window.element, "AXMain", kCFBooleanTrue)
        AX.set(window.element, "AXFocused", kCFBooleanTrue)
    }

    /// Gives the app's keys back to the window `had` that had them, unless `window` no longer has
    /// them, or they are borrowed from the user and `KeyLoan` gives them back.
    private static func giveKeysBack(to had: UInt32?, from window: WindowService.Window, of app: AppRef) {
        guard let had, had != window.info.id, KeyLoan.current?.isOut != true, WindowService.focusedWindowID(of: app) == window.info.id else { return }
        FilePanels.giveKeysBack(to: had, of: app, raising: false)
    }

    /// Sets the address in the address bar and has the browser load it: in Safari by confirming the
    /// field, and in a Chromium browser with return, or option and return for a new tab, for which
    /// the window has the app's keys for a moment. They go back to the window that had them once the
    /// key has arrived. The space after the address keeps the browser from completing it to a longer
    /// one it knows, and one more is added when it completes that; the bar no longer holds them when
    /// the browser has taken the address, and until then it is tried again.
    private static func load(
        _ address: WebAddress, inNewTab: Bool, controls: BrowserControls, window: WindowService.Window, app: AppRef, context: ActionContext
    ) async throws {
        let bar = controls.bar
        let stood = AX.value(bar)
        let key = try KeyCombo.parse(inNewTab ? "opt+return" : "return", layout: .us)
        let had = WindowService.focusedWindowID(of: app)
        defer { giveKeysBack(to: had, from: window, of: app) }
        for attempt in 0..<3 {
            try await context.throwIfStopped()
            let text = address.text + String(repeating: " ", count: attempt + 1)
            if !controls.isSafari {
                takeKeys(for: window, of: app, anyway: attempt > 0)
                guard await waitUntil(within: .milliseconds(600), { WindowService.focusedWindowID(of: app) == window.info.id }) else { continue }
            }
            AX.set(bar, "AXFocused", kCFBooleanTrue)
            AX.set(bar, "AXValue", text as CFString)
            _ = await waitUntil(within: .milliseconds(400)) { AX.value(bar)?.hasPrefix(text) == true }
            guard AX.value(bar) == text else { continue }
            if controls.isSafari {
                AX.perform(bar, "AXConfirm")
            } else {
                guard await waitUntil(within: .milliseconds(400), { isFocused(bar) }), WindowService.focusedWindowID(of: app) == window.info.id else { continue }
                try await context.throwIfStopped()
                ActionService.post(key, to: app.pid)
            }
            if await waitUntil(within: .milliseconds(800), { AX.value(bar) != text }) { return }
        }
        AX.set(bar, "AXValue", (stood ?? "") as CFString)
        throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s address bar didn't load the address, which was tried three times. `launch <url>` opens it in a tab.")
    }

    private static func isFocused(_ element: AXUIElement) -> Bool {
        (AX.attribute(element, "AXFocused") as? Bool) == true
    }

    private static func waitUntil(within patience: Duration, _ isSo: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + patience
        while !isSo() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    /// What came of an address that was sent: replies once the page has loaded, or is loading and
    /// `titlePatience` is over, and then goes on until it has loaded and the window is still, which
    /// requests that read the window wait for.
    private static func outcome(
        of address: WebAddress, from before: PageState, isNewTab: Bool, controls: BrowserControls, window: WindowService.Window, app: AppRef,
        context: ActionContext, notices: [Notice]
    ) async throws -> ActionResult {
        let started = ContinuousClock.now
        let wait = context.early?.wait
        var isLoading = false
        while true {
            let state = PageState(of: window.element, controls: controls)
            let elapsed = ContinuousClock.now - started
            let verdict = judge(state, before: before, elapsed: elapsed)
            if verdict == nil, elapsed >= startPatience, let dialog = dialog(of: app, besides: window) {
                throw RPCError(
                    code: RPCErrorCode.failed,
                    message: "\(app.name) shows a dialog before \(address.shown) has loaded: \(dialog). Answer it with one of its buttons, then look."
                )
            }
            if verdict != nil || elapsed >= (isLoading ? loadPatience : titlePatience) || wait?.isCut == true {
                let page = LoadedPage(
                    state: verdict ?? .loading, asked: address.shown, url: WebAddress.withoutCredentials(state.url),
                    title: verdict == .loaded && !state.title.isEmpty ? state.title : nil, isNewTab: isNewTab
                )
                if page.state == .loaded { try await checkForError(on: state, asked: address, window: window, app: app) }
                let result = result(page, window: window, app: app, notices: notices + [isLoading ? later(page) : nil].compactMap(\.self))
                context.early?.reply(result)
                guard page.state == .loading, !isLoading, wait?.isCut != true, wait != nil else {
                    _ = await Settle.untilStill(Target(app: String(app.pid), window: window.info.id), limit: .seconds(2), wait: wait)
                    wait?.markSettled()
                    return result
                }
                isLoading = true
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// What to say of a page after a reply that it was still loading; nil while it is.
    static func later(_ page: LoadedPage) -> Notice? {
        switch page.state {
        case .loaded: Notice(kind: "pageLoaded", message: "The page has loaded: \(page.title.map { "“\($0)”" } ?? page.url).")
        case .stayed: Notice(kind: "pageLoaded", message: "The tab is still at \(page.url).")
        case .loading: nil
        }
    }

    /// Whether a tab that held `before` has loaded what it was sent, `elapsed` after that, or stayed
    /// where it was, its address bar as it was too; nil while that isn't known. A page that isn't
    /// given to accessibility counts as loaded once the button that loads it again is as it was.
    static func judge(_ state: PageState, before: PageState, elapsed: Duration) -> LoadedPage.State? {
        guard !state.isLoading else { return nil }
        let hasMoved = state.url != before.url || state.page != before.page
        if state.page != nil, hasMoved { return state.url.isEmpty ? nil : .loaded }
        guard elapsed >= startPatience, state.reload == before.reload else { return nil }
        if hasMoved { return state.url.isEmpty ? nil : .loaded }
        return state.bar == before.bar ? .stayed : nil
    }

    /// Whether an address is that of the page a browser shows of its own when one doesn't load.
    static func isErrorPage(_ url: String) -> Bool {
        ["chrome-error:", "safari-resource:/ErrorPage"].contains { url.hasPrefix($0) }
    }

    /// Whether the browser took the address for words to search for: it went to another site, which
    /// was given the whole address.
    static func isSearch(_ url: String, for address: WebAddress) -> Bool {
        guard let query = url.firstIndex(of: "?"), !address.isSame(as: url) else { return false }
        let given = url[query...].replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
        return !url.hasPrefix(address.text) && given.contains("=" + address.text)
    }

    /// Throws when the page that has loaded is the browser's own about an address that didn't, with
    /// what it says, or a search for the address.
    private static func checkForError(on state: PageState, asked address: WebAddress, window: WindowService.Window, app: AppRef) async throws {
        if isSearch(state.url, for: address) {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) took \(address.shown) for words to search for, and the tab shows what it found.")
        }
        guard isErrorPage(state.url) else { return }
        let deadline = ContinuousClock.now + errorPatience
        var said: String?
        while ContinuousClock.now < deadline {
            if let shown = ElementSearch.page(in: AXReader(maxNodes: 4000, maxDepth: 60, timeBudget: 1).read(window.content)) {
                said = errorCode(in: shown) ?? texts(in: shown)
                if let said, !said.hasSuffix("_STARTED") { break }
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(address.shown) didn't load\(said.map { ": \($0)" } ?? ""). The tab shows \(app.name)'s own page about it.")
    }

    /// The first texts of a page, up to 160 characters, without the full stop at their end; nil when
    /// it has none.
    static func texts(in page: RawNode) -> String? {
        var found: [String] = []
        func visit(_ node: RawNode) {
            if node.role == "AXStaticText", let text = node.value, !text.trimmingCharacters(in: .whitespaces).isEmpty { found.append(text) }
            node.children.forEach(visit)
        }
        visit(page)
        let text = String(found.joined(separator: " ").prefix(160)).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.hasSuffix(".") ? String(text.dropLast()) : text
    }

    /// The error a browser's own page names, which is the same in every language: a code such as
    /// `ERR_CONNECTION_REFUSED`, or `HTTP ERROR 500` for an answer with no page in it.
    static func errorCode(in page: RawNode) -> String? {
        for text in [page.value, page.label].compactMap(\.self) {
            if text.range(of: "^((ERR|DNS)_[A-Z0-9_]+|HTTP ERROR [0-9]{3})$", options: .regularExpression) != nil { return text }
        }
        return page.children.lazy.compactMap(errorCode).first
    }

    /// What a dialog of the browser's that has the focus instead of `window` says, with its buttons;
    /// nil when there is none.
    private static func dialog(of app: AppRef, besides window: WindowService.Window) -> String? {
        AppControl.dialogInFront(of: window, app: app).map { Notices.systemDialog(pid: app.pid) ?? $0.message }
    }

    /// The result for a page.
    static func result(_ page: LoadedPage, window: WindowService.Window, app: AppRef, notices: [Notice]) -> ActionResult {
        let title = page.title.map { "“\($0)” at " } ?? ""
        let performed = switch page.state {
        case .loaded: "loaded \(title)\(page.url)"
        case .loading: "is loading \(page.asked)"
        case .stayed: "sent \(page.asked), and the tab is still at \(page.url)"
        }
        var info = window.info
        info.title = AX.string(window.element, "AXTitle") ?? info.title
        var result = ActionResult(
            app: app, window: info, element: nil, performed: (page.isNewTab ? "opened a tab: " : "") + performed, via: "AX",
            notices: notices, effect: page.state == .stayed ? "noChange" : "confirmed"
        )
        result.page = page
        return result
    }
}
