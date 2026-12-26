import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol
import Synchronization

/// Reads what a browser's window says of its tabs, its address bar and the page showing.
struct BrowserWindow {
    let app: ATSPIApp
    /// The window's element.
    let path: String
    let engine: LinuxBrowser.Engine
    let connection: DBusConnection
    /// The app's elements when it was last read.
    private(set) var items: [ATSPIItem] = []
    /// The name the browser's source gives each element of its toolbars, which no language changes.
    private var names: [String: String] = [:]
    /// The address bar.
    private(set) var bar: ATSPIItem?
    private var reload: ATSPIItem?
    /// Firefox's button about the site's safety, in the address bar.
    private var shield: ATSPIItem?
    /// Whether the compositor says that the window isn't on the screen.
    var isOutOfSight = false

    init(_ path: String, of app: ATSPIApp, engine: LinuxBrowser.Engine, on connection: DBusConnection) {
        (self.path, self.app, self.engine, self.connection) = (path, app, engine, connection)
    }

    /// The window's own element; nil when it has closed.
    var item: ATSPIItem? { items.first { $0.path == path } }

    /// Whether the app gives a tree of the window.
    var hasTree: Bool { item.map { !HiddenTrees.isBare($0, in: items) } ?? false }

    /// The window as it is now, with the page that isn't among `known`, when one of those shows too;
    /// nil when it can't be read.
    mutating func state(besides known: Set<String> = []) async -> BrowserState? {
        guard let items = try? await ATSPI.items(of: app.bus, on: connection) else { return nil }
        self.items = items
        let own = own(items)
        let isHidden = engine == .gecko && (isOutOfSight || !own.contains { $0.states.contains(.showing) })
        await findControls(own, isHidden: isHidden)
        var state = BrowserState()
        state.isHidden = isHidden
        let pages = own.filter { ATSPIRoles.ax($0.role, states: $0.states)?.role == "AXWebArea" }
        state.pages = Set(pages.map(\.path))
        let tabs = own.filter { $0.role == ATSPIRoles.tab }
        state.tabs = tabs.count
        let tab = tabs.first { $0.states.contains(.selected) }
        state.tab = tab?.path
        state.dialogs = own.filter { isBlocking($0, in: items) }.map(\.path)
        let showing = pages.filter { $0.states.contains(.showing) || isHidden }
        for page in showing.filter({ !known.contains($0.path) }) + showing.filter({ known.contains($0.path) }) {
            let address = await address(of: page.path)
            guard !ElementSearch.isBrowsersOwn(address: address), !isHidden || Self.isPage(page.name, at: address, of: tab?.name) else { continue }
            (state.page, state.url, state.title, state.isBusy) = (page.path, address, page.name, page.states.contains(.busy))
            break
        }
        if let bar { state.bar = await text(of: bar.path) }
        state.isLoading = isLoading(state)
        return state
    }

    /// Whether a page with this title and address is that of the tab called `tab`. Firefox says of
    /// nothing in a window on another workspace that it shows.
    static func isPage(_ title: String, at address: String, of tab: String?) -> Bool {
        guard let tab else { return true }
        return title.isEmpty ? address.isEmpty || WebAddress.isShown(tab, for: address) : title == tab
    }

    /// The window's elements outside its pages that say something of its tabs, its pages themselves,
    /// and the app's dialogs that have no window.
    private func own(_ items: [ATSPIItem]) -> [ATSPIItem] {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return items.filter { item in
            guard Self.kinds.contains(item.role), item.childCount >= 0 else { return false }
            if item.parent == ATSPI.root { return Self.dialogs.contains(item.role) }
            return AppWindows.holdersOutsidePages(of: item, byPath: byPath)?.last?.path == path
        }
    }

    private static let dialogs: Set<UInt32> = [2, 16]
    private static let fields: Set<UInt32> = [11, 61, 79]
    private static let button: UInt32 = 43
    private static let kinds: Set<UInt32> = dialogs.union(fields).union([button, ATSPIRoles.tab, 95, 25])

    /// Whether `item` is a dialog that has to be answered. One of Chromium's that only stands beside
    /// what is worked in, such as the list of downloads, says how to get to it.
    private func isBlocking(_ item: ATSPIItem, in items: [ATSPIItem]) -> Bool {
        guard Self.dialogs.contains(item.role), item.states.contains(.showing) else { return false }
        return engine == .gecko || !items.contains { $0.parent == item.path && $0.role == 101 }
    }

    /// Finds the address bar and the button that loads the page again among `own`, the elements of a
    /// window that `isHidden` when none of them shows.
    private mutating func findControls(_ own: [ATSPIItem], isHidden: Bool) async {
        let controls = own.filter { ($0.states.contains(.showing) || isHidden) && ($0.role == Self.button || Self.fields.contains($0.role) && $0.states.contains(.editable)) }
        let new = controls.map(\.path).filter { names[$0] == nil }
        let key = engine == .gecko ? "id" : "class"
        await withTaskGroup(of: (String, String).self) { group in
            for path in new { group.addTask { [self] in (path, await attributes(of: path)[key] ?? "") } }
            for await (path, name) in group { names[path] = name }
        }
        let (field, buttons) = engine == .gecko ? ("urlbar-input", ["reload-button", "stop-button"]) : ("OmniboxViewViews", ["ReloadButton"])
        bar = controls.first { names[$0.path] == field }
        shield = engine == .gecko ? controls.first { names[$0.path] == "trust-icon-container" } : nil
        reload = controls.first { buttons.contains(names[$0.path] ?? "") }
    }

    /// Whether the tab is loading by the button that loads the page again: in Firefox another stands
    /// there meanwhile, and in Chromium it says something else than at rest.
    private func isLoading(_ state: BrowserState) -> Bool? {
        guard let reload else { return nil }
        if engine == .gecko { return names[reload.path] == "stop-button" }
        guard reload.states.contains(.sensitive) || reload.states.contains(.enabled) else { return false }
        let pid = app.pid ?? -1
        if state.isAtRest, Self.atRest.withLock({ $0[pid] == nil }) { learnRest(from: state) }
        return Self.atRest.withLock { $0[pid] }.map { $0 != reload.description }
    }

    /// Learns what Chromium's button says at rest, from a window that is by `state`.
    func learnRest(from state: BrowserState) {
        guard engine == .chromium, state.isAtRest, let reload, reload.states.contains(.sensitive) || reload.states.contains(.enabled) else { return }
        Self.atRest.withLock { $0[app.pid ?? -1] = reload.description }
    }

    /// What the button says when nothing loads, by process.
    private static let atRest = Mutex<[pid_t: String]>([:])

    /// The rows of the list below Firefox's address bar that are chosen, which return would take.
    func chosenRows() async -> [AddressRow] {
        guard let items = try? await ATSPI.items(of: app.bus, on: connection) else { return [] }
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let children = ATSPI.children(of: items)
        var rows: [AddressRow] = []
        for item in items where item.role == 32 && item.states.contains(.selected) && item.states.contains(.showing) {
            guard let holders = AppWindows.holdersOutsidePages(of: item, byPath: byPath), holders.last?.path == path,
                  holders.contains(where: { $0.role == AddressBar.toolbar }) else { continue }
            var row = AddressRow(path: item.path)
            for part in ATSPI.below(item.path, in: children) {
                let attributes = await attributes(of: part)
                let classes = (attributes["class"] ?? "").split(separator: " ")
                if classes.contains("urlbarView-favicon") { row.icon = attributes["src"] ?? "" }
                if classes.contains("urlbarView-title") { row.title = await wholeText(of: part) }
                if classes.contains("urlbarView-url") { row.url = await wholeText(of: part) }
                if classes.contains("urlbarView-switchToTab") { row.showsTab = true }
            }
            rows.append(row)
        }
        return rows
    }

    /// What the browser's own page about an address that didn't load says, when `state` shows one;
    /// nil for any other page.
    mutating func errorPage(_ state: BrowserState) async -> String? {
        guard let page = state.page else { return nil }
        if engine == .gecko {
            guard await isErrorOfFirefox(page, at: state.url) else { return nil }
            items = (try? await ATSPI.items(of: app.bus, on: connection)) ?? items
        } else if !ErrorPage.isAddress(state.url) {
            return nil
        }
        return await words(in: page)
    }

    /// Whether the page at `path` is Firefox's own about an address that didn't load, asked again
    /// while what it holds is being replaced, or looks like that page and the toolbar doesn't say so.
    private func isErrorOfFirefox(_ path: String, at address: String) async -> Bool {
        for attempt in 0..<15 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(20)) }
            let parts = await parts(of: path)
            let isRead = !parts.isEmpty && parts.allSatisfy { $0.attributes["tag"] != nil }
            if ErrorPage.maybeFirefoxs(parts.map(\.attributes)) {
                let card = parts.first { $0.attributes["tag"] == ErrorPage.card }
                let inside = if let card { await self.parts(of: card.path).map(\.attributes) } else { [[String: String]]() }
                let shield = if let shield { await attributes(of: shield.path)["class"] } else { String?.none }
                if ErrorPage.isFirefoxs(parts.map(\.attributes), inside: inside, at: address, shield: shield) { return true }
            } else if isRead || attempt >= 3 {
                return false
            }
        }
        return false
    }

    /// The first elements inside the one at `path`, with their attributes.
    private func parts(of path: String) async -> [(path: String, attributes: [String: String])] {
        let reply = try? await connection.call(app.bus, path, ATSPI.accessible, "GetChildren", timeout: ATSPI.timeout)
        var parts: [(path: String, attributes: [String: String])] = []
        for part in (reply?.first?.elements ?? []).compactMap({ $0.fields?.last?.string }).prefix(4) {
            parts.append((part, await attributes(of: part)))
        }
        return parts
    }

    /// Whether the page showing has nothing in it so far.
    func isEmpty(_ state: BrowserState) -> Bool {
        state.page.map { (ATSPI.children(of: items)[$0] ?? []).isEmpty } ?? true
    }

    /// The text below the element at `path`, a line for each block.
    func words(in path: String) async -> String {
        let extras = await ATSPITree.read(items, bus: app.bus, from: path, places: .asGiven, on: connection, limit: 400, outOfView: true)
        return extras.map { ReadText.text(of: $0.0) } ?? ""
    }

    func element(_ item: ATSPIItem, named name: String) -> LinuxDesktop.Element {
        LinuxDesktop.Element(bus: app.bus, item: item, connection: connection, name: name)
    }

    /// The text of an element; nil when it has none.
    func text(of path: String) async -> String? {
        try? await connection.call(app.bus, path, LinuxDesktop.Element.text, "GetText", [.int32(0), .int32(-1)], timeout: ATSPI.timeout).first?.string
    }

    /// The text of an element, with that of the elements inside it where they stand.
    private func wholeText(of path: String, depth: Int = 0) async -> String {
        guard depth < 5, let text = await text(of: path) else { return "" }
        guard text.contains("\u{FFFC}") else { return text }
        let reply = try? await connection.call(app.bus, path, ATSPI.accessible, "GetChildren", timeout: ATSPI.timeout)
        var inside = (reply?.first?.elements ?? []).compactMap { $0.fields?.last?.string }[...]
        var whole = ""
        for character in text {
            if character == "\u{FFFC}", let next = inside.popFirst() { whole += await wholeText(of: next, depth: depth + 1) } else { whole.append(character) }
        }
        return whole
    }

    private func attributes(of path: String) async -> [String: String] {
        let reply = try? await connection.call(app.bus, path, ATSPI.accessible, "GetAttributes", timeout: ATSPI.timeout)
        return (reply?.first?.dictionary ?? [:]).compactMapValues(\.string)
    }

    /// The address of the page at `path`; empty when it gives none.
    private func address(of path: String) async -> String {
        await LinuxDesktop.address(ofPageAt: path, bus: app.bus, on: connection) ?? ""
    }
}
