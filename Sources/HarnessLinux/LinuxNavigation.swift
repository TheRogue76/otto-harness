import Foundation
import HarnessCore
import HarnessProtocol
import HarnessWayland

/// Loads addresses in a browser's tabs and opens tabs: a tab by the browser's own command, and an
/// address in one through the address bar, in Firefox by accessibility and in Chromium with the real
/// keyboard.
extension LinuxDesktop {
    /// Loads `params.url` in the tab they name, the one showing or a new one.
    public static func navigate(_ params: NavigateMethod.Params, context: ActionContext) async throws -> ActionResult {
        guard params.target.simulatorDevice == nil, params.target.androidDevice == nil else { throw NavigateMethod.unsupported("A phone") }
        let address: WebAddress
        do {
            address = try WebAddress(params.url)
        } catch let refusal as WebAddress.Refusal {
            throw RPCError(code: RPCErrorCode.invalidParams, message: refusal.message)
        }
        let app = try pick(params.target.app, from: try await ATSPI.apps(on: ATSPIBus.shared.connection()))
        try OwnUI.refuse(ref(of: app))
        guard let engine = app.pid.flatMap({ LinuxBrowser.engine(of: $0) }) else { throw NavigateMethod.unsupported(displayName(app)) }
        if context.isDryRun { try await context.ask(before: goingTo(params.url, in: ref(of: app))) }
        if params.newTab == true { return try await open(address, in: app, engine: engine, params, context: context) }
        return try await go(to: address, in: app, engine: engine, params, context: context)
    }

    /// The step that loading `address` in a tab is, for asking the user before it.
    private static func goingTo(_ address: String, in app: AppRef) -> AskedStep {
        AskedStep(.other("Go to \(address)?"), in: app)
    }

    /// Opens a tab at `address` with the browser's own command, in the window it used last.
    private static func open(
        _ address: WebAddress, in app: ATSPIApp, engine: LinuxBrowser.Engine, _ params: NavigateMethod.Params, context: ActionContext
    ) async throws -> ActionResult {
        let ref = ref(of: app)
        let connection = try await ATSPIBus.shared.connection()
        let opening = LinuxOpening(app: app, query: params.target.app, context: context)
        guard let browser = try await opening.browser() else { throw NavigateMethod.unsupported(ref.name) }
        let aim = try await opening.aim(at: params.target.window, in: browser)
        var seen: [UInt32: (window: BrowserWindow, state: BrowserState)] = [:]
        for item in await topLevels(of: [app], on: connection)[0] where !item.name.isEmpty {
            let id = windowID(bus: app.bus, path: item.path)
            guard aim.place == nil || aim.place?.id == id else { continue }
            var window = BrowserWindow(item.path, of: app, engine: engine, on: connection)
            guard var state = await window.state() else { continue }
            if engine == .chromium, !window.hasTree, await HiddenTrees.wake(item, of: app, on: connection) != nil { state = await window.state() ?? state }
            seen[id] = (window, state)
        }
        try await context.ask(before: goingTo(params.url, in: ref))
        context.early?.wait.begin(in: ref, window: aim.place?.id)
        guard try await opening.handOver([address.text], to: browser) == nil else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(ref.name) (pid \(ref.pid)) quit meanwhile, and another copy of it started with the address. look shows it.")
        }
        let sent = ContinuousClock.now
        let landing = try await opening.landing(of: aim, every: .milliseconds(20)) {
            guard let id = aim.place?.id, var window = seen[id]?.window, let before = seen[id]?.state, let now = await window.state() else { return false }
            return now.tabs > before.tabs || now.tab != before.tab
        }
        var notices = [landing.others].compactMap(\.self)
        guard let landed = landing.window else {
            notices.append(Notice(kind: "opened", message: "\(ref.name) took it, but none of its windows shows which one it opened in; windows lists them."))
            return ActionResult(app: ref, window: nil, element: nil, performed: "opened a tab at \(WebAddress.recorded(address.text))", via: "command", notices: notices, effect: "confirmed")
        }
        if landing.others == nil, let aimed = aim.place, aimed.id != landed.id {
            notices.append(Notice(kind: "openedElsewhere", message: "\(ref.name) opened it in window \(landed.id) “\(landed.title)”, not in \(aimed.id) “\(aimed.title)”."))
        }
        let place = try await place(Target(app: String(ref.pid), window: landed.id), isTelling: false)
        context.early?.wait.begin(in: ref, window: landed.id)
        let known = seen[landed.id]
        var window = known?.window ?? BrowserWindow(place.window.path, of: app, engine: engine, on: connection)
        window.isOutOfSight = place.placed?.visible == false
        guard await window.state() != nil, window.hasTree else {
            await landing.front?.takeBackWhenTaken()
            return await openedUnseen(address, before: aim.before.first { $0.id == landed.id }?.title, window: window, place: place, notices: notices)
        }
        var line = AddressLine(verdict: TabVerdict(asked: address, isNewTab: true, before: known?.state ?? BrowserState()), window: window, place: place, context: context, via: "command")
        line.sent = sent
        line.front = landing.front
        return try await line.outcome(notices)
    }

    /// The result for a tab opened in a window that gives accessibility nothing, whose title says all
    /// there is once it has changed from `before`.
    private static func openedUnseen(
        _ address: WebAddress, before: String?, window: BrowserWindow, place: Place, notices: [Notice]
    ) async -> ActionResult {
        var (window, title) = (window, place.info.title)
        let deadline = ContinuousClock.now + AddressLine.titlePatience
        while title == before || BrowserWatch.title(ofPageIn: title) == "Untitled", ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            _ = await window.state()
            title = window.item?.name ?? title
        }
        var info = place.info
        info.title = title
        let unseen = Notice(
            kind: "treeHidden",
            message: "opened a tab, and what became of its page can't be read, because \(place.ref.name) gives accessibility nothing of its window; the title is “\(title)” now, and see shows the page."
        )
        return ActionResult(
            app: place.ref, window: info, element: nil, performed: "opened a tab at \(WebAddress.recorded(address.text))", via: "command",
            notices: notices + [unseen], effect: "confirmed"
        )
    }

    /// Loads `address` in the tab `params` name, or else the one showing, through the address bar.
    private static func go(
        to address: WebAddress, in app: ATSPIApp, engine: LinuxBrowser.Engine, _ params: NavigateMethod.Params, context: ActionContext
    ) async throws -> ActionResult {
        if engine == .chromium { try await AddressLine.checkKeyboard(of: ref(of: app), context: context) }
        var place = try await place(Target(app: String(app.pid ?? -1), window: params.target.window))
        var window = BrowserWindow(place.window.path, of: app, engine: engine, on: place.connection)
        window.isOutOfSight = place.placed?.visible == false
        guard let begun = await window.state() else { throw AddressLine.unreadable(place) }
        if engine == .chromium, !window.hasTree { throw AddressLine.hidden(place) }
        try await claim(place, context: context)
        if params.tab == nil, let changed = place.notices.first(where: { $0.kind == "tabChanged" }) { throw AddressLine.insist(changed.message) }
        place.notices.removeAll { $0.kind == "tabChanged" }
        var line = AddressLine(verdict: TabVerdict(asked: address, isNewTab: false, before: begun), window: window, place: place, context: context, via: "at-spi")
        try await line.check(begun)
        try await context.ask(before: goingTo(params.url, in: place.ref))
        beginWait(context.early?.wait, in: place)
        if engine == .gecko, let pid = app.pid { line.front = await FrontWindow(besides: pid) }
        if let tab = params.tab { try await line.show(tab) }
        try await line.send()
        return try await line.outcome(place.notices)
    }
}

/// One address on its way to a tab, from the address bar to the page.
struct AddressLine {
    /// How long a reply waits for the page to have loaded, to give its title.
    static let titlePatience: Duration = .milliseconds(1500)
    /// How long a page is waited for after an early reply, for the requests that read it.
    static let loadPatience: Duration = .seconds(10)
    /// How long a page is given to load before a dialog in its way is looked for.
    static let dialogPatience: Duration = .milliseconds(250)
    /// How long an address that was sent is given to be taken.
    static let takenPatience: Duration = .milliseconds(1000)
    /// The key that puts the keyboard in Chromium's address bar with Control, by the keysym name every
    /// desktop's input takes for a character.
    static let barKey = XKBKeymap.keysym(for: "l")
    /// How long Firefox is given to list the address below its bar.
    static let listPatience: Duration = .milliseconds(1500)

    var verdict: TabVerdict
    var window: BrowserWindow
    var place: LinuxDesktop.Place
    var context: ActionContext
    var via: String
    /// When the address was sent.
    var sent = ContinuousClock.now
    /// The window that had the front, when the browser may take it by itself.
    var front: FrontWindow?
    /// The tab named, when one was.
    private var named: UINode?
    /// The tab the address went to, once a reply has told of it.
    private var tab: String?

    init(verdict: TabVerdict, window: BrowserWindow, place: LinuxDesktop.Place, context: ActionContext, via: String) {
        (self.verdict, self.window, self.place, self.context, self.via) = (verdict, window, place, context, via)
    }

    private var asked: WebAddress { verdict.asked }
    private var name: String { place.ref.name }
    private var windowName: String { "window \(place.info.id) “\(place.info.title)”" }

    private static func failed(_ message: String) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: message)
    }

    /// The refusal to load an address in a tab other than the caller last saw showing.
    static func insist(_ why: String) -> RPCError {
        failed("\(why) Nothing was loaded, so that it isn't replaced unasked. To load the address there all the same, name the tab, go <url> in \"<its title>\", or look first.")
    }

    static func unreadable(_ place: LinuxDesktop.Place) -> RPCError {
        failed("\(place.ref.name) doesn't answer accessibility, so nothing was loaded. Try again in a moment.")
    }

    /// The refusal for a window of a browser that gives accessibility nothing.
    static func hidden(_ place: LinuxDesktop.Place) -> RPCError {
        failed("\(place.ref.name) gives accessibility nothing of its window, so what its address bar holds can't be checked and nothing was loaded. open <url> opens the address in a new tab.")
    }

    /// Throws when this caller can't have the real keyboard now, which `go` needs in the browser `app`.
    static func checkKeyboard(of app: AppRef, context: ActionContext) async throws {
        let instead = "open <url> opens a tab in the background instead."
        if context.backgroundOnly {
            throw PolicyEnforcer.backgroundOnly("line can't have the real keyboard, which \(app.name)'s address bar needs. open <url> opens a tab in the background instead")
        }
        guard let compositor = await Compositors.current() else {
            throw failed("go needs the real keyboard for \(app.name)'s address bar, and there is none here that can be asked for. \(instead)")
        }
        guard !(compositor is SwayCompositor), let session = try? await SessionBus.shared.connection() else { return }
        let desktop = LinuxPermissions.Desktop.current()
        guard await LinuxPermissions.inputItem(session, desktop).state != .granted else { return }
        throw await LinuxPermissions.missing(
            "input", "go needs the real keyboard for \(app.name)'s address bar, which \(desktop.label) hasn't been told to allow, so nothing was loaded. \(instead) Or run `\(HarnessProduct.commandName) permissions grant input` and allow it."
        )
    }

    /// Throws when `state`, the window's, takes no address.
    func check(_ state: BrowserState) async throws {
        if place.info.minimized {
            throw Self.failed("\(name)'s \(windowName) is minimized, so nothing was loaded in it. window restore brings it back, and open <url> opens a tab.")
        }
        if state.isHidden {
            throw Self.failed("\(name)'s \(windowName) isn't on the screen, where it lists no addresses below its address bar, so nothing was loaded. open <url> opens a tab in it, and window activate brings it forward.")
        }
        if let dialog = state.dialogs.first, window.engine == .gecko || window.bar == nil {
            throw Self.failed("\(name) shows a dialog in front of \(windowName): \(await words(of: dialog)). Answer it first.")
        }
        guard window.bar != nil else {
            throw Self.failed("\(name)'s \(windowName) shows no address bar to accessibility, so nothing was loaded. open <url> opens a tab.")
        }
    }

    /// Shows the tab `ref`, unless it shows already, and looks at the window again.
    mutating func show(_ ref: String) async throws {
        let path = try LinuxDesktop.path(for: ref, in: place)
        guard let item = window.items.first(where: { $0.path == path && $0.role == ATSPIRoles.tab }) else {
            throw Self.failed("\(ref) is no tab of \(name)'s \(windowName); tabs lists them.")
        }
        var state = verdict.before
        if state.tab != path {
            let node = RawNode(key: AnyHashable(ATSPIKey(bus: place.app.bus, path: path)), role: "AXRadioButton", title: item.name, actions: ["AXPress"])
            _ = try await LinuxDesktop.select(window.element(item, named: "the tab \(ref)"), node: node, in: place) { _ in "the tab \(ref)" }
            let deadline = ContinuousClock.now + .seconds(1)
            repeat {
                try await context.throwIfStopped()
                try? await Task.sleep(for: .milliseconds(30))
                state = await window.state(besides: [state.page].reduce(into: []) { if let page = $1 { $0.insert(page) } }) ?? state
            } while (state.tab != path || state.page == verdict.before.page) && ContinuousClock.now < deadline
            guard state.tab == path else { throw Self.failed("\(name) didn't show the tab \(ref), so nothing was loaded.") }
        }
        verdict.before = state
        named = UINode(ref: ref, role: "AXRadioButton", subrole: "AXTabButton", label: state.title.isEmpty ? item.name : state.title)
        try await check(state)
    }

    /// Puts the address in the bar and has the browser load it; the bar gets back what it held when
    /// the browser didn't take it.
    mutating func send() async throws {
        let text = asked.text + " "
        if window.engine == .gecko {
            try await sendThroughList(text)
        } else {
            via = "virtual-keyboard"
            let (token, _) = try await context.takeTurn()
            do {
                try await type(text)
            } catch {
                await context.endTurn(token, holdingMenuWhile: nil)
                throw error
            }
            await context.endTurn(token, holdingMenuWhile: nil)
        }
    }

    /// Throws when the tab showing isn't the one that did when the line began.
    private mutating func checkTab() async throws {
        guard let state = await window.state(besides: verdict.before.pages) else { throw Self.unreadable(place) }
        guard state.tab == verdict.before.tab else {
            let now = BrowserWatch.title(ofPageIn: window.item?.name ?? "")
            throw Self.insist("The tab showing is “\(now)” now, and was “\(verdict.before.title)” when the line began.")
        }
        verdict.before = state
    }

    /// Firefox: sets the bar, waits until the row that return would take loads just this address, and
    /// presses it.
    private mutating func sendThroughList(_ text: String) async throws {
        if place.placed?.focused == true, await !LinuxSession.shared.waitForPause() {
            throw Self.failed("The user is working in \(windowName), so nothing was loaded in it. Try again in a moment.")
        }
        try await context.throwIfStopped()
        try await checkTab()
        guard let bar = window.bar else { throw Self.unreadable(place) }
        let field = window.element(bar, named: "the address bar")
        let stood = await window.text(of: bar.path) ?? ""
        do {
            try await field.setText(text)
            let row = try await listed(in: bar)
            try await context.throwIfStopped()
            let before = verdict.before
            try await checkTab()
            verdict.before = before
            guard await window.text(of: bar.path) == text, let item = window.items.first(where: { $0.path == row.path }) else { throw notListed }
            sent = .now
            try await window.element(item, named: "the row with the address").doAction("AXPress")
            guard await isTaken(text) else { throw notListed }
        } catch {
            await putBack(stood, in: field)
            throw error
        }
    }

    private var notListed: RPCError {
        Self.failed("\(name) didn't offer to load just this address below its address bar, so nothing was loaded: it may take it for something to search for. open <url> opens it in a tab.")
    }

    /// The row below Firefox's bar that loads just the address, once it is there.
    private func listed(in bar: ATSPIItem) async throws -> AddressRow {
        let deadline = ContinuousClock.now + Self.listPatience
        repeat {
            try await context.throwIfStopped()
            let rows = await window.chosenRows()
            if rows.count == 1, rows[0].loads(asked) { return rows[0] }
            try? await Task.sleep(for: .milliseconds(20))
        } while ContinuousClock.now < deadline
        throw notListed
    }

    /// Gives Firefox's bar back the text that stood in it and closes the list below it, by moving the
    /// focus to the page.
    private func putBack(_ stood: String, in field: LinuxDesktop.Element) async {
        try? await field.setText(stood)
        guard let page = verdict.before.page, let item = window.items.first(where: { $0.path == page }) else { return }
        try? await window.element(item, named: "the page").focus()
    }

    /// Chromium: brings the window forward, types the address in the bar and sends return once the bar
    /// holds it.
    private mutating func type(_ text: String) async throws {
        guard let placed = place.placed, let compositor = await Compositors.current(), let bar = window.bar else {
            throw Self.failed("\(name)'s \(windowName) can't be brought forward, so nothing was loaded. open <url> opens a tab.")
        }
        try await context.throwIfStopped()
        try await checkTab()
        try await LinuxDesktop.bringForward(placed, of: name, with: compositor)
        let input = try await compositor.input()
        defer { Task { await input.release() } }
        try await context.throwIfStopped()
        try await checkFront(placed, with: compositor)
        try await input.tap(Self.barKey, modifiers: XKBKeymap.control)
        await LinuxSession.shared.noteOwnInput()
        let field = window.element(bar, named: "the address bar")
        guard await field.isFocused(within: .milliseconds(600)) else {
            guard let dialog = verdict.before.dialogs.first else {
                throw Self.failed("\(name)'s address bar didn't take the keyboard, so nothing was typed. open <url> opens a tab.")
            }
            throw Self.failed("\(name) shows a dialog in front of \(windowName), so its address bar didn't take the keyboard and nothing was typed: \(await words(of: dialog)). Answer it first.")
        }
        do {
            try await context.throwIfStopped()
            try await checkFront(placed, with: compositor)
            try await input.type(text)
            await LinuxSession.shared.noteOwnInput()
            guard await holds(text, bar) else {
                throw Self.failed("\(name)'s address bar didn't hold just the address once it was typed, so it wasn't loaded. open <url> opens a tab.")
            }
            let before = verdict.before
            try await checkTab()
            verdict.before = before
            try await context.throwIfStopped()
            try await checkFront(placed, with: compositor)
            sent = .now
            try await input.tap("Return", modifiers: 0)
            await LinuxSession.shared.noteOwnInput()
            guard await isTaken(text) else {
                throw Self.failed("\(name) didn't take the address from its address bar, so nothing was loaded. open <url> opens a tab.")
            }
        } catch {
            if await !context.shouldAbort(), (try? await checkFront(placed, with: compositor)) != nil {
                for _ in 0..<2 { try? await input.tap("Escape", modifiers: 0) }
                await LinuxSession.shared.noteOwnInput()
            }
            throw error
        }
    }

    /// Throws when the keys would go to another window than the browser's.
    private func checkFront(_ placed: CompositorWindow, with compositor: any Compositor) async throws {
        guard let now = try? await compositor.windows(), let front = now.first(where: \.focused) else { return }
        guard front.pid == placed.pid, front.id == placed.id, front.key == placed.key else {
            throw Self.failed("Another window took the keyboard, so nothing was loaded. Try again, or open a tab with open <url>.")
        }
    }

    /// Whether the bar comes to hold `text`.
    private func holds(_ text: String, _ bar: ATSPIItem) async -> Bool {
        await until(.milliseconds(800)) { await window.text(of: bar.path) == text }
    }

    /// Whether the browser takes the address sent as `text`.
    private mutating func isTaken(_ text: String) async -> Bool {
        let deadline = ContinuousClock.now + Self.takenPatience
        repeat {
            if let state = await window.state(besides: verdict.before.pages), verdict.isTaken(state, sent: text) || !state.dialogs.isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(20))
        } while ContinuousClock.now < deadline
        return false
    }

    private func until(_ patience: Duration, _ isSo: () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + patience
        while !(await isSo()) {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    /// What came of the address: replies once the page has loaded, or is loading and `titlePatience`
    /// is over, and then goes on until it has loaded and the window is still, which requests that read
    /// the window wait for.
    mutating func outcome(_ notices: [Notice]) async throws -> ActionResult {
        let wait = context.early?.wait
        let known = Set(verdict.before.dialogs)
        var early: (result: ActionResult, page: LoadedPage)?
        var isLoading: Bool { early != nil }
        var state = verdict.before
        while true {
            let read = await window.state(besides: verdict.before.pages)
            state = read ?? state
            let elapsed = ContinuousClock.now - sent
            if let early, state.tab != tab, !state.isHidden { return await settled(early.result, besides: known, saw: nil, early.page) }
            if read != nil, window.item == nil { throw Self.failed("\(name)'s \(windowName) closed before \(WebAddress.recorded(asked.text)) had loaded.") }
            var come = read == nil ? nil : verdict.of(state, elapsed: elapsed)
            if come == .loaded, window.engine == .gecko, asked.text != "about:blank", window.isEmpty(state), elapsed < .milliseconds(600) { come = nil }
            let dialog = come != nil || elapsed >= Self.dialogPatience ? state.dialogs.first { !known.contains($0) } : nil
            if let dialog, come != .loaded {
                await remember(state)
                throw Self.failed("\(name) shows a dialog before \(WebAddress.recorded(asked.text)) has loaded: \(await words(of: dialog)). It is left open; press one of its buttons, then look.")
            }
            if come != nil || elapsed >= (isLoading ? Self.loadPatience : Self.titlePatience) || wait?.isCut == true {
                let page = verdict.page(state, come)
                if page.state == .loaded, let said = await window.errorPage(state) {
                    await remember(state)
                    throw Self.failed("\(WebAddress.recorded(asked.text)) didn't load\(ErrorPage.words(of: said).map { ": \($0)" } ?? ""). The tab shows \(name)'s own page about it.")
                }
                var said = isLoading ? [Self.later(page)].compactMap(\.self) : []
                if let dialog { said.append(await shown(dialog)) }
                let result = result(page, notices: notices + said)
                await remember(state)
                await front?.takeBackWhenTaken()
                front = nil
                context.early?.reply(result)
                guard page.state == .loading, !isLoading, let wait, !wait.isCut else {
                    return await settled(result, besides: known, saw: dialog, page)
                }
                early = (result, page)
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// The result once the window is still, with a dialog that came meanwhile.
    private mutating func settled(_ result: ActionResult, besides known: Set<String>, saw dialog: String?, _ page: LoadedPage) async -> ActionResult {
        guard let early = context.early else { return result }
        _ = await LinuxDesktop.untilStill(Target(app: String(place.ref.pid), window: place.info.id), limit: .seconds(2), wait: early.wait)
        var settled = result
        settled.effect = "confirmed"
        if let state = await window.state(besides: verdict.before.pages) {
            if page.state == .loaded { window.learnRest(from: state) }
            if dialog == nil, let late = state.dialogs.first(where: { !known.contains($0) }) { settled.notices.append(await shown(late)) }
            await remember(state)
        }
        early.wait.markSettled()
        return settled
    }

    /// Remembers the tab `state` shows as the one this session left there, unless it is another than
    /// the one that a reply told of: someone else has opened or chosen that.
    private mutating func remember(_ state: BrowserState) async {
        guard tab == nil || tab == state.tab || state.isHidden else { return }
        tab = state.tab
        await BrowserWatch.shared.acted(in: place.info.id, showing: LinuxDesktop.showingTab(in: window.path, of: place.app, items: window.items))
    }

    private func shown(_ dialog: String) async -> Notice {
        Notice(kind: "dialogInFront", message: "The page shows a dialog: \(await words(of: dialog)).")
    }

    /// What a dialog says, with its buttons.
    private func words(of dialog: String) async -> String {
        let read = await ATSPITree.read(window.items, bus: place.app.bus, from: dialog, places: .asGiven, on: place.connection, limit: 400, outOfView: true)
        guard let tree = read?.0 else { return "it says nothing" }
        return Self.words(of: tree)
    }

    /// The texts of a dialog, each once, and its buttons.
    static func words(of dialog: RawNode) -> String {
        var (texts, buttons): ([String], [String]) = ([dialog.label ?? ""], [])
        func visit(_ node: RawNode) {
            if node.role == "AXButton" {
                if let label = node.label, !label.isEmpty { buttons.append("“\(label)”") }
                return
            }
            let isText = ["AXStaticText", "AXHeading"].contains(node.role)
            if isText, let text = node.value ?? node.label, !texts.contains(where: { $0.contains(text) }) { texts.append(text) }
            node.children.forEach(visit)
        }
        dialog.children.forEach(visit)
        let said = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ").prefix(300)
        return (said.isEmpty ? "it says nothing" : "“\(said)”") + (buttons.isEmpty ? "" : ", with \(buttons.joined(separator: " and "))")
    }

    /// What to say of a page after a reply that it was still loading; nil while it is.
    static func later(_ page: LoadedPage) -> Notice? {
        let said: String? = switch page.state {
        case .loaded: "The page has loaded: \(page.title.map { "“\($0)”" } ?? page.url)."
        case .stayed: "The tab is still \(page.url.isEmpty ? "empty" : "at \(page.url)")."
        case .closed: "The tab that was opened closed again."
        case .loading: nil
        }
        return said.map { Notice(kind: "pageLoaded", message: $0) }
    }

    private func result(_ page: LoadedPage, notices: [Notice]) -> ActionResult {
        let (asked, url) = (WebAddress.recorded(page.asked), WebAddress.recorded(page.url))
        let performed = switch page.state {
        case .loaded: "loaded \(page.title.map { "“\($0)” at " } ?? "")\(url)"
        case .loading: "is loading \(asked)"
        case .stayed: "sent \(asked), and the tab is still \(url.isEmpty ? "empty" : "at \(url)")"
        case .closed: "sent \(asked), and the tab opened for it closed again"
        }
        var info = place.info
        info.title = window.item?.name ?? info.title
        var result = ActionResult(
            app: place.ref, window: info, element: named, performed: (page.isNewTab ? "opened a tab: " : "") + performed, via: via,
            notices: notices, effect: [.stayed, .closed].contains(page.state) ? "noChange" : "confirmed"
        )
        result.page = page
        return result
    }
}
