#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Synchronization
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// Seeing Linux desktop apps through AT-SPI: what apps, windows, snapshot, find and read do for
/// targets that aren't `android:` devices. Frames are relative to the window, because Wayland
/// doesn't tell apps where their windows are.
public enum LinuxDesktop {
    /// A window of an app, with everything its app's tree holds.
    struct Place {
        var app: ATSPIApp
        var ref: AppRef
        var window: ATSPIItem
        var info: WindowInfo
        var items: [ATSPIItem]
        var connection: DBusConnection
        /// What the agent should know about the window, such as a Chromium tree switched on.
        var notices: [Notice] = []
        /// Where the compositor shows the window, when the harness can ask it.
        var placed: CompositorWindow?
        /// How the places its app gives become places in the window.
        var places = WindowPlaces.asGiven

        /// The window in its own coordinates, which elements' frames use.
        var frame: CGRect { CGRect(x: 0, y: 0, width: info.frame.width, height: info.frame.height) }

        /// The notice that positions are relative to the window, when the compositor can't say
        /// where it is.
        var positionNotices: [Notice] { placed == nil ? [LinuxDesktop.windowRelative] : [] }

        /// The notices for a reply that tells what is in the window: one that shows nothing is said to
        /// each time.
        var readNotices: [Notice] {
            let unseen = notices.contains { $0.kind == "treeHidden" } ? nil : HiddenTrees.unseen(in: self)
            return notices + [unseen].compactMap(\.self) + positionNotices
        }
    }

    /// AT-SPI roles of windows and dialogs.
    static let windowRoles: Set<UInt32> = [2, 9, 14, 16, 19, 22, 23, 36, 69]

    static let windowRelative = Notice(
        kind: "windowRelative",
        message: "Positions are relative to the window's top-left corner: Wayland doesn't tell apps where their windows are."
    )

    public static func apps(_ params: AppsMethod.Params) async throws -> AppsMethod.Result {
        let connection = try await ATSPIBus.shared.connection()
        let apps = try await ATSPI.apps(on: connection)
        let windows = await topLevels(of: apps, on: connection)
        let placed = (try? await Compositors.current()?.windows()) ?? []
        let listed = UnlistedWindows.completed(zip(apps, windows).map { ($0, $1) }, with: placed, isWhole: true).compactMap { app, windows -> AppsMethod.App? in
            guard let pid = app.pid, params.includeBackground || !windows.isEmpty else { return nil }
            return AppsMethod.App(
                name: displayName(app), bundleIdentifier: appID(app) ?? InstalledApps.shared.identities(of: pid).first?.id, pid: pid,
                active: windows.contains { $0.states.contains(.active) }, hidden: false,
                activationPolicy: windows.isEmpty ? "accessory" : "regular", windowCount: windows.count
            )
        }
        return AppsMethod.Result(apps: listed)
    }

    public static func windows(_ params: WindowsMethod.Params) async throws -> WindowsMethod.Result {
        let connection = try await ATSPIBus.shared.connection()
        var apps = try await ATSPI.apps(on: connection)
        if let query = params.app { apps = [try await pick(query, from: apps, orUnlisted: true)] }
        let windows = await topLevels(of: apps, on: connection)
        let placements = (try? await Compositors.current()?.windows()) ?? []
        var infos: [WindowInfo] = []
        for (app, items) in UnlistedWindows.completed(zip(apps, windows).map { ($0, $1) }, with: placements, isWhole: params.app == nil) {
            for item in items {
                let placed = Compositors.match(placements, pid: app.pid, title: item.name)
                let box = placed == nil ? await box(of: item.path, bus: app.bus, on: connection) : nil
                infos.append(info(item, app: app, box: box, placed: placed))
            }
        }
        return WindowsMethod.Result(windows: infos)
    }

    public static func snapshot(_ params: SnapshotMethod.Params) async throws -> SnapshotMethod.Result {
        let started = Date()
        let place = try await place(params.target)
        let start = try params.root.map { try path(for: $0, in: place) } ?? place.window.path
        guard let (raw, count) = await ATSPITree.read(
            place.items, bus: place.app.bus, from: start, places: place.places, on: place.connection, limit: max(params.maxNodes * 8, 2000)
        ) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(place.ref.name)'s window has no elements to show.")
        }
        let shaper = TreeShaper(window: place.frame, maxNodes: max(params.maxNodes, 1), maxDepth: params.maxDepth, ref: registrar(place))
        let shaped = shaper.shape(raw)
        var notices = place.readNotices
        if shaped.omitted > 0 {
            notices.append(Notice(
                kind: "truncated",
                message: "\(shaped.omitted) elements left out by the limits; look <el> lists inside one element."
            ))
        }
        if shaped.offscreen > 0 {
            notices.append(Notice(kind: "offscreen", message: "\(shaped.offscreen) elements are scrolled or clipped out of view; find still searches them."))
        }
        return SnapshotMethod.Result(
            window: place.info, root: shaped.root, notices: notices, shownCount: shaped.shown, readCount: count,
            milliseconds: Int(Date().timeIntervalSince(started) * 1000)
        )
    }

    public static func find(_ params: FindMethod.Params) async throws -> FindMethod.Result {
        let place = try await place(params.target)
        if params.ocr == true {
            let (found, hidden) = try await recognizeText(params.text, exact: params.exact, in: place)
            let matches = found.prefix(params.limit).enumerated().map { FindMethod.Match(node: $1.node(index: $0 + 1), path: []) }
            return FindMethod.Result(window: place.info, matches: Array(matches), notices: place.notices + [hidden].compactMap(\.self))
        }
        let raw = try await tree(of: place, limit: 8000, outOfView: true)
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        let selector = ElementSelector(text: params.text, role: params.role, identifier: params.identifier, exact: params.exact)
        let hits = ElementSearch.search(raw, for: selector, clip: place.frame, limit: params.limit)
        return FindMethod.Result(
            window: place.info, matches: hits.map { $0.match(shaper) },
            notices: hits.isEmpty ? place.readNotices : place.notices + place.positionNotices
        )
    }

    public static func read(_ params: ReadMethod.Params) async throws -> ReadMethod.Result {
        if params.element?.ocr == true {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Text found by OCR has no element to read; find ocr <text> gives points to click.")
        }
        let place = try await place(params.target)
        var start = place.window.path
        if let selector = params.element, !selector.isEmpty {
            if params.page == true {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "Read a page or an element, not both; an element's ref already says where to read.")
            }
            start = if let ref = selector.ref { try path(for: ref, in: place) } else { try await found(selector, in: place) }
        } else if params.page == true {
            guard let page = await page(from: start, in: place) else {
                throw RPCError(code: RPCErrorCode.notFound, message: "\(place.ref.name)'s window \(place.info.id) “\(place.info.title)” has no web page to read; read the window instead.")
            }
            start = page.path
        }
        var raw = try await tree(of: place, from: start, limit: 8000, outOfView: params.visible != true)
        if params.visible == true {
            var clip: CGRect?
            if case .pane(let pane, _) = LinuxLists.scroller(around: start, in: place.items) { clip = await extents(of: pane.path, in: place) }
            raw = LinuxLists.inView(raw, clip: clip)
        }
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        let lists = [await partialList(raw, in: place), params.visible == true ? TableText.rowsOutOfViewNotice(in: raw) : nil]
        return ReadService.result(
            raw, node: shaper.makeNode(raw, visible: raw.frame), app: place.ref, window: place.info,
            notices: place.notices + place.positionNotices + lists.compactMap(\.self)
        )
    }

    /// The web page below the element at `start`, not one the browser draws itself, such as the address
    /// bar's suggestions.
    private static func page(from start: String, in place: Place) async -> ATSPIItem? {
        for item in ATSPITree.select(place.items, from: start, limit: 8000) where ATSPIRoles.ax(item.role, states: item.states)?.role == "AXWebArea" {
            let address = await address(ofPageAt: item.path, bus: place.app.bus, on: place.connection)
            if !ElementSearch.isBrowsersOwn(address: address) { return item }
        }
        return nil
    }

    /// The path of the one element in view that `selector`, which isn't a ref, names for reading.
    private static func found(_ selector: ElementSelector, in place: Place) async throws -> String {
        let node = try await resolve(selector, in: place, purpose: .reading)
        return (node.key?.base as? ATSPIKey)?.path ?? place.window.path
    }

    /// The element a selector names in the window, searching `tree` when it's already read;
    /// `purpose` says whether it will be acted on or read: a ref to act on must stand for an
    /// element that is still in something the app shows.
    static func resolve(
        _ selector: ElementSelector, in place: Place, tree: RawNode? = nil, purpose: ElementSearch.Purpose = .acting
    ) async throws -> RawNode {
        if let ref = selector.ref {
            let path = try path(for: ref, in: place)
            if purpose == .acting, !(await isAttached(path, in: place)) {
                throw RPCError(code: RPCErrorCode.failed, message: RefAdvice.gone(ref, in: place.ref.name))
            }
            guard let (node, _) = await ATSPITree.read(
                place.items, bus: place.app.bus, from: path, places: place.places, on: place.connection, limit: 8000
            ) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(ref) is no longer in \(place.ref.name); look again.")
            }
            return node
        }
        let raw = if let tree { tree } else { try await self.tree(of: place, limit: 8000) }
        let registrar = registrar(place)
        var hits = ElementSearch.candidates(raw, for: selector, clip: place.frame)
        if !namesOneInView(selector, hits: hits) {
            hits = ElementSearch.candidates(try await self.tree(of: place, limit: 8000, outOfView: true), for: selector, clip: place.frame)
        }
        if hits.isEmpty, let unseen = HiddenTrees.unseen(in: place) { throw RPCError(code: RPCErrorCode.notFound, message: unseen.message) }
        return try ElementSearch.single(hits, selector: selector, purpose: purpose) { hit in
            let label = hit.raw.label ?? hit.raw.value ?? ""
            return "\(registrar(hit.raw)) \(hit.raw.role.dropFirst(2).lowercased()) \"\(label.prefix(40))\""
        }.raw
    }

    /// Whether what was found among the elements in view is what `selector` names, so that those
    /// scrolled out of view needn't be read: something was, and when it names a text, one element
    /// has just that for its label, or for its value when it has no label.
    static func namesOneInView(_ selector: ElementSelector, hits: [ElementSearch.Hit]) -> Bool {
        guard let text = selector.text?.lowercased() else { return !hits.isEmpty }
        return hits.contains { hit in
            let label = hit.raw.label.flatMap { $0.isEmpty ? nil : $0 }
            return (label ?? hit.raw.value)?.lowercased() == text
        }
    }

    /// The tree of the window, or of what is below the element at `start`; with `outOfView` also
    /// what is scrolled out of view.
    static func tree(of place: Place, from start: String? = nil, limit: Int, outOfView: Bool = false) async throws -> RawNode {
        guard let (raw, _) = await ATSPITree.read(
            place.items, bus: place.app.bus, from: start ?? place.window.path, places: place.places, on: place.connection,
            limit: limit, outOfView: outOfView
        ) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(place.ref.name)'s window has no elements.")
        }
        return raw
    }

    /// The names of the apps refs were handed out for, by pid, so a ref used after its app quit
    /// can name it.
    static let refApps = Mutex<[Int32: String]>([:])

    static func registrar(_ place: Place) -> (RawNode) -> String {
        let pid = place.ref.pid
        refApps.withLock { $0[pid] = place.ref.name }
        return { node in ElementRegistry.shared.ref(for: node.key ?? AnyHashable(UUID()), pid: pid) }
    }

    /// The object path a ref stands for, checking it belongs to this app and still exists.
    static func path(for ref: String, in place: Place) throws -> String {
        guard let key = ElementRegistry.shared.key(for: ref, pid: place.ref.pid)?.base as? ATSPIKey, key.bus == place.app.bus else {
            if ElementRegistry.shared.isStale(ref) {
                throw RPCError(code: RPCErrorCode.failed, message: RefAdvice.stale(ref, of: place.ref.name))
            }
            if let owner = ElementRegistry.shared.owner(of: ref), owner != place.ref.pid {
                throw RPCError(code: RPCErrorCode.failed, message: elsewhere(ref, owner: owner, app: place.ref))
            }
            throw RPCError(code: RPCErrorCode.failed, message: RefAdvice.unknown(ref, for: place.ref.name))
        }
        guard place.items.contains(where: { $0.path == key.path }) else {
            throw RPCError(code: RPCErrorCode.failed, message: RefAdvice.gone(ref, in: place.ref.name))
        }
        return key.path
    }

    /// Why a ref handed out for the process `owner` was used with `app`, as on the Mac: it's from
    /// that app's previous run, or from another app, running or not.
    static func elsewhere(_ ref: String, owner: Int32, app: AppRef) -> String {
        let command = (try? String(contentsOfFile: "/proc/\(owner)/comm", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let running = FileManager.default.fileExists(atPath: "/proc/\(owner)")
        let name = refApps.withLock { $0[owner] } ?? command ?? "pid \(owner)"
        if !running, name == app.name {
            return "\(ref) was from \(app.name)'s previous run (pid \(owner)); look again."
        }
        return running
            ? "\(ref) belongs to \(name) (pid \(owner)), not \(app.name); act on it there, or look at \(app.name)."
            : "\(ref) was from \(name) (pid \(owner)), which has quit; look again."
    }

    /// The app and window a target names, with the app's tree and the notices the session being
    /// answered is due there; without `isTelling`, for whoever can't pass them on, it has none and
    /// they stay due.
    static func place(_ target: Target, isTelling: Bool = true) async throws -> Place {
        let connection = try await ATSPIBus.shared.connection()
        var found = try await pick(target.app, from: try await ATSPI.apps(on: connection), orUnlisted: true)
        var all = try await ATSPI.items(of: found.bus, on: connection)
        if !all.contains(where: AppWindows.isWindow), let other = await UnlistedWindows.app(insteadOf: found, on: connection) {
            (found, all) = (other, try await ATSPI.items(of: other.bus, on: connection))
        }
        let (app, items) = (found, all)
        let windows = items.filter(AppWindows.isWindow)
        let ref = ref(of: app)
        let window: ATSPIItem
        if let id = target.window {
            guard let match = windows.first(where: { windowID(bus: app.bus, path: $0.path) == id }) else {
                throw RPCError(code: RPCErrorCode.notFound, message: "\(ref.name) has no window \(id); windows lists them.")
            }
            window = match
        } else {
            let showing = await withTaskGroup(of: (Int, ATSPIItem?).self) { group in
                for (index, item) in windows.enumerated() where !item.states.contains(.iconified) && item.states.contains(.showing) {
                    group.addTask { (index, await hasArea(item, bus: app.bus, on: connection) ? item : nil) }
                }
                var kept: [(Int, ATSPIItem?)] = []
                for await entry in group { kept.append(entry) }
                return kept.sorted { $0.0 < $1.0 }.compactMap(\.1)
            }
            guard let chosen = await focused(among: showing, of: app) ?? showing.first(where: { $0.states.contains(.active) }) ?? showing.first(where: { $0.states.contains(.modal) })
                ?? showing.first(where: { !$0.name.isEmpty }) ?? showing.first ?? windows.first(where: { $0.states.contains(.active) }) ?? windows.first else {
                throw RPCError(code: RPCErrorCode.notFound, message: "\(ref.name) has no windows open.")
            }
            window = chosen
        }
        let placed = await Compositors.placed(pid: app.pid, title: window.name)
        let box = await box(of: window.path, bus: app.bus, on: connection)
        let info = info(window, app: app, box: box, placed: placed)
        if let placed { WindowMarks.remember(info.id, as: placed) }
        let (built, finding) = await HiddenTrees.prepare(app, window: window, items: items, on: connection)
        let grown = await PagePlaces.settled(built ?? items, in: window.path, of: app, on: connection) ?? built
        let notice = await due(in: window, id: info.id, of: app, items: grown ?? items, finding: finding, isTelling: isTelling)
        let places = await places(in: window, box: box, placed: placed, items: grown ?? items, bus: app.bus, on: connection)
        return Place(
            app: app, ref: ref, window: window, info: info, items: grown ?? items, connection: connection,
            notices: notice.map { [$0] } ?? [], placed: placed, places: places
        )
    }

    /// The one of a Chromium app's several `windows` that the compositor gives the focus, whatever
    /// they say of themselves; nil when it tells none, and for other apps.
    private static func focused(among windows: [ATSPIItem], of app: ATSPIApp) async -> ATSPIItem? {
        guard windows.count > 1, let pid = app.pid, HiddenTrees.isChromium(pid: pid),
              let placed = try? await Compositors.current()?.windows().first(where: { $0.pid == pid && $0.focused && !$0.minimized }) else { return nil }
        let named = windows.filter { Compositors.isTitle($0.name, of: placed) }
        return named.count == 1 ? named[0] : nil
    }

    /// The notice the session being answered is due for `window`, looked at as `finding` says, before
    /// it is read or acted in; nil without `isTelling`, when it stays due.
    private static func due(
        in window: ATSPIItem, id: UInt32, of app: ATSPIApp, items: [ATSPIItem], finding: HiddenTrees.Finding, isTelling: Bool
    ) async -> Notice? {
        guard isTelling else {
            if case .switchedOn(let notice) = finding { await BrowserWatch.shared.keep(notice, in: id) }
            return nil
        }
        return await BrowserWatch.shared.due(in: id, finding: finding, tab: showingTab(in: window.path, of: app, items: items))
    }

    /// The tab a browser shows in the window at `window`; nil for an app that is no browser.
    static func showingTab(in window: String, of app: ATSPIApp, items: [ATSPIItem]) -> BrowserWatch.Tab? {
        guard let pid = app.pid, LinuxBrowser.engine(of: pid) != nil else { return nil }
        return BrowserWatch.showingTab(in: window, of: items)
    }

    /// Whether a window has a size; a GTK window that was hidden can linger in the tree at 0×0.
    static func hasArea(_ window: ATSPIItem, bus: String, on connection: DBusConnection) async -> Bool {
        guard let box = await box(of: window.path, bus: bus, on: connection) else { return true }
        return box.width > 0 && box.height > 0
    }

    /// The app a query names: a pid, or a name matched against the app's name, its last
    /// part (`Nautilus` for `org.gnome.Nautilus`), its executable, and the name and ID of its desktop
    /// entry. Of an app that is on the bus more than once, the entry that comes first in `apps`.
    static func pick(_ query: String, from apps: [ATSPIApp], installed: InstalledApps = .shared) throws -> ATSPIApp {
        let found = try match(query, in: apps, installed: installed)
        return apps.first { $0.pid != nil && $0.pid == found.pid } ?? found
    }

    /// The app a query names among `apps`, or one that isn't on the accessibility bus but has a window.
    static func pick(_ query: String, from apps: [ATSPIApp], orUnlisted: Bool) async throws -> ATSPIApp {
        do {
            return try pick(query, from: apps)
        } catch let error as RPCError where orUnlisted && error.code == RPCErrorCode.notFound {
            let others = await UnlistedWindows.apps(besides: apps)
            guard !others.isEmpty, let found = try? pick(query, from: others) else { throw error }
            return found
        }
    }

    private static func match(_ query: String, in apps: [ATSPIApp], installed: InstalledApps) throws -> ATSPIApp {
        let wanted = query.trimmingCharacters(in: .whitespaces).lowercased()
        if let pid = Int32(wanted), let app = apps.first(where: { $0.pid == pid }) { return app }
        let named = apps.map { app in (app, names(of: app).map { $0.lowercased() }) }
        if let exact = named.first(where: { $0.1.contains { LinuxApps.matches($0, wanted) } }) { return exact.0 }
        let meant = Set(installed.called(wanted).map(\.id))
        if !meant.isEmpty, let known = apps.first(where: { app in app.pid.map { installed.identities(of: $0).contains { meant.contains($0.id) } } ?? false }) {
            return known
        }
        let partial = named.filter { $0.1.contains { $0.contains(wanted) } }
        if partial.count == 1 { return partial[0].0 }
        let listing = Set(apps.filter { $0.pid != nil }.map(displayName)).sorted().joined(separator: ", ")
        if partial.isEmpty {
            throw RPCError(code: RPCErrorCode.notFound, message: "No app matching “\(query)” has an accessibility tree. Apps that do: \(listing).")
        }
        throw RPCError(
            code: RPCErrorCode.notFound,
            message: "“\(query)” could be any of \(partial.map { displayName($0.0) }.joined(separator: ", ")); use a fuller name or a pid."
        )
    }

    static func names(of app: ATSPIApp) -> [String] {
        var names = [app.name, displayName(app)]
        if let pid = app.pid, let path = LinuxProcesses().snapshot(of: pid)?.path, !path.isEmpty {
            names.append((path as NSString).lastPathComponent)
        }
        return names.filter { !$0.isEmpty }
    }

    /// `Nautilus` for `org.gnome.Nautilus`; other names as they are.
    static func displayName(_ app: ATSPIApp) -> String {
        guard let id = appID(app) else { return app.name.isEmpty ? app.bus : app.name }
        return String(id.split(separator: ".").last ?? Substring(id))
    }

    /// The app as results name it.
    static func ref(of app: ATSPIApp) -> AppRef {
        AppRef(name: displayName(app), bundleIdentifier: appID(app), pid: app.pid ?? -1)
    }

    /// A reverse-DNS app ID, when the app's name is one.
    static func appID(_ app: ATSPIApp) -> String? {
        let parts = app.name.split(separator: ".")
        return parts.count >= 3 && !app.name.contains(" ") ? app.name : nil
    }

    /// A stable number for a window, from its app and object path.
    static func windowID(bus: String, path: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in (bus + "|" + path).utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return hash
    }

    /// A window as the harness lists it, where the compositor shows it, or else as large as its
    /// app's `box` for it.
    static func info(_ window: ATSPIItem, app: ATSPIApp, box: CGRect?, placed: CompositorWindow?) -> WindowInfo {
        let role = ATSPIRoles.ax(window.role, states: window.states)
        if let placed {
            return WindowInfo(
                id: windowID(bus: app.bus, path: window.path), app: ref(of: app),
                title: window.name, frame: Rect(x: placed.frame.minX, y: placed.frame.minY, width: placed.frame.width, height: placed.frame.height),
                onScreen: placed.visible, minimized: placed.minimized || window.states.contains(.iconified),
                focused: placed.focused && !placed.minimized, main: placed.focused && !placed.minimized,
                subrole: role?.subrole, hasSheet: false
            )
        }
        return WindowInfo(
            id: windowID(bus: app.bus, path: window.path), app: ref(of: app),
            title: window.name, frame: Rect(x: 0, y: 0, width: Double(box?.width ?? 0), height: Double(box?.height ?? 0)),
            onScreen: window.states.contains(.showing), minimized: window.states.contains(.iconified),
            focused: window.states.contains(.active), main: window.states.contains(.active), subrole: role?.subrole,
            hasSheet: false
        )
    }

    /// Each app's windows, read without its whole tree; with `windowsOnly` false, all it has at the top.
    static func topLevels(of apps: [ATSPIApp], on connection: DBusConnection, windowsOnly: Bool = true) async -> [[ATSPIItem]] {
        await withTaskGroup(of: (Int, [ATSPIItem]).self) { group in
            for (index, app) in apps.enumerated() {
                group.addTask {
                    let items = (try? await ATSPI.walk(app.bus, on: connection, from: ATSPI.root, limit: 200, depth: 2)) ?? []
                    return (index, items.filter { $0.parent == ATSPI.root && (!windowsOnly || windowRoles.contains($0.role)) })
                }
            }
            var result = Array(repeating: [ATSPIItem](), count: apps.count)
            for await (index, items) in group { result[index] = items }
            return result
        }
    }
}
