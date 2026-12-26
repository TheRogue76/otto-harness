import Foundation
import HarnessProtocol

extension LineSession {
    /// Finds `text` in the window's pixels and gives where it is, as pixels of the window's last
    /// picture, or of a picture as large as the window when there is none of the whole of it.
    func findDrawn(_ text: String) {
        guard let result = send(FindMethod.self, .init(target: target, text: text, limit: Lines.findLimit, ocr: true)) else { return }
        succeed(Lines.drawn(result, text: text, measure: measure(of: result.window)))
    }

    /// Waits until `text` shows in the window's pixels and gives where it is, as `findDrawn` does;
    /// fails with what was last read there.
    func waitForDrawn(_ text: String, timeout: Double) {
        guard let result = send(WaitMethod.self, .init(
            target: target, element: ElementSelector(text: text, ocr: true), gone: false, timeout: timeout
        ), timeout: timeout + Self.margin) else { return }
        guard result.satisfied, let node = result.node else { return fail(Lines.failure(message: Lines.undrawn(text, result))) }
        guard let window = result.window, let place = Lines.drawn(node, text: text, measure: measure(of: window)) else { return succeed("found") }
        succeed(place)
    }

    /// The picture that points of text found in the pixels of `window` are pixels of: its last
    /// one, when that shows the whole window, else one as large as the window, which is kept as its
    /// last.
    private func measure(of window: WindowInfo) -> Lines.PictureMeasure {
        var measure = Lines.PictureMeasure.window
        if let taken = record.last(of: Target(app: target.app, window: window.id)), taken.isWhole, taken.fits(window) { measure = taken.measure }
        record.keep(measure, of: window, asked: target.app, isWhole: true)
        return measure
    }

    /// The window or app a drag ends in: a window of the session's app by its ID or title, a
    /// window of any app by its ID, or an app by its name; nil after refusing the line.
    func place(named name: String) -> Target? {
        if let app = options.namedApp(name) { return Target(app: app) }
        let found = attempt { () throws -> Target in
            if let id = UInt32(name) {
                guard let window = try connection.call(WindowsMethod.self, .init()).windows.first(where: { $0.id == id }) else {
                    throw LineProblem("there is no window \(name); windows lists this app's")
                }
                return Target(app: String(window.app.pid), window: id)
            }
            let own = try connection.call(WindowsMethod.self, .init(app: target.app)).windows
            do {
                return Target(app: target.app, window: try WindowTitles.id(of: name, in: own, app: target.app))
            } catch let error as RPCError where error.code == RPCErrorCode.notFound {
                let windows = try? connection.call(WindowsMethod.self, .init(app: name)).windows
                guard windows?.isEmpty == false else { throw LineProblem("no window here and no running app with a window is called \"\(name)\"") }
                return Target(app: name)
            }
        }
        switch found {
        case .success(let target)?: return target
        case .failure(let error)?:
            refuse(error)
            return nil
        case nil: return nil
        }
    }

    /// Lists the elements `wanted` names. An identifier with no role is first looked for as text,
    /// since a label such as a channel's name can start with a `#` too.
    func find(_ wanted: Lines.Target) {
        if case .identifier(let identifier, nil) = wanted {
            guard let labelled = send(FindMethod.self, .init(target: target, text: "#" + identifier, limit: Lines.findLimit)) else { return }
            if !labelled.matches.isEmpty {
                remember(labelled.matches.first?.node.ref)
                return succeed(Lines.found(labelled, wanted))
            }
        }
        let selector = wanted.selector
        guard let result = send(FindMethod.self, .init(
            target: target, text: selector.text, role: selector.role, identifier: selector.identifier, exact: selector.exact, limit: Lines.findLimit
        )) else { return }
        remember(result.matches.first?.node.ref)
        succeed(Lines.found(result, wanted))
    }

    /// Reads what `params` name, `name` in a refusal. A list or table some of whose items a plain
    /// read leaves out is read again by scrolling it to its end, or given as far as it was read
    /// when it can't be scrolled; with `until` or `max` any list or table is scrolled, and what
    /// holds none is refused.
    func read(_ params: ReadMethod.Params, until: String?, max: Int?, named name: String) {
        let limited = until != nil || max != nil
        var params = params
        if limited { params.visible = true }
        guard let result = send(ReadMethod.self, params) else { return }
        remember(result.element.ref)
        readSoFar[result.element.ref] = nil
        lastItems = result.table.map { $0.rows.map { $0.joined(separator: " | ") } }
        lastRead = (result, params.page == true)
        let plain = Lines.read(result)
        guard limited || Lines.showsPartOfList(result) else { return succeed(plain) }
        guard let found = attempt({ try items(of: result, isPage: params.page == true, until: until, max: max) }) else { return }
        switch found {
        case .success(let read?): give(read, of: result.element.ref, until: until)
        case .success(nil) where limited:
            fail("until and max go with a list or a table, and \(name == "page" ? "the page" : name) holds none; read it without them")
        case .success(nil): succeed(plain)
        case .failure(let error) where limited: refuse(error)
        case .failure(let error):
            succeed(plain + " (note: this is only part of the list, which couldn't be scrolled: \(Lines.reason(error)))")
        }
    }

    /// Reads on in the list of what `params` name, `name` in a refusal, from where the last read of
    /// it stopped: first the items that read had no room for, then the next ones by scrolling.
    func readOn(_ params: ReadMethod.Params, until: String?, max: Int?, named name: String) {
        var visible = params
        visible.visible = true
        guard let element = params.element?.ref ?? send(ReadMethod.self, visible)?.element.ref else { return }
        guard let last = readSoFar[element] else {
            return fail("there is no read of \(name) to go on from: write read \(name) first, with until or max for a part of it")
        }
        var read = CollectedList(items: last.left, stopped: "end", columns: last.columns, role: last.role, list: last.list, started: "continued")
        let end = until.flatMap { text in read.items.firstIndex { $0.text.localizedCaseInsensitiveContains(text) } }.map { $0 + 1 } ?? .max
        let wanted = Swift.min(end, max ?? .max)
        if read.items.count >= wanted {
            readSoFar[element]?.left = Array(read.items.dropFirst(wanted))
            read.items = Array(read.items.prefix(wanted))
            read.stopped = wanted == end ? "until" : "max"
            return give(read, of: element, until: until, keeping: readSoFar[element]?.left ?? [])
        }
        let list = last.list
        guard let found = attempt({ try collect(list, until: until, max: max.map { $0 - read.items.count }, goingOn: true) }) else { return }
        switch found {
        case .success(let more):
            read.items += more.items
            (read.stopped, read.interrupted) = (more.stopped, more.interrupted)
        case .failure(let error as RPCError) where error.code == RPCErrorCode.notFound: break
        case .failure(let error): return refuse(error)
        }
        guard !read.items.isEmpty else { return succeed("nothing more: the list was read to its end") }
        give(read, of: element, until: until)
    }

    /// Reads every element `element` names, scrolling the window for more, or, when `goingOn`, from
    /// where the last read of them stopped.
    func readEvery(_ element: Lines.Target, until: String?, max: Int?, goingOn: Bool) {
        if goingOn { return readOn(.init(target: target, element: ElementSelector(ref: Self.key(of: element))), until: until, max: max, named: "every " + element.written) }
        guard let found = attempt({ try collect(.init(every: element), until: until, max: max) }) else { return }
        switch found {
        case .success(let read): give(read, of: Self.key(of: element), until: until)
        case .failure(let error): refuse(error)
        }
    }

    /// What a read of every element that matches is kept by, in place of a list's ref.
    private static func key(of element: Lines.Target) -> String { "every " + element.written }

    /// Checks the items of the last list read.
    func expectItems(_ expected: ItemsExpectation) {
        if lastItems == nil, let (read, isPage) = lastRead {
            guard let found = attempt({ try items(of: read, isPage: isPage, until: nil, max: nil) }) else { return }
            switch found {
            case .success(let list): lastItems = list?.items.map(\.text)
            case .failure(let error): return refuse(error)
            }
        }
        guard let lastItems else { return fail("no list has been read to check: read one first, like read \"Orders\" or read every row") }
        if let problem = expected.problem(with: lastItems) { return fail(Lines.failure(message: problem)) }
        succeed(lastItems.count == 1 ? "1 item" : "\(lastItems.count) items")
    }

    /// Writes the reply for a list read by scrolling, and keeps where the read of the element `ref`
    /// stopped, with the items the reply had no room for and those `left` that come after them.
    private func give(_ read: CollectedList, of ref: String, until: String?, keeping left: [CollectMethod.Item] = []) {
        let fits = Lines.fitting(read.items, fromEnd: read.stopped == "until", limit: options.listLimit)
        let cut = read.stopped == "until" ? [] : Array(read.items.dropFirst(fits))
        readSoFar[ref] = ReadSoFar(list: read.list, role: read.role, columns: read.columns, left: cut + left)
        lastItems = read.items.map(\.text)
        succeed(Lines.items(
            read.items, stopped: read.stopped, columns: read.columns, started: read.started, role: read.role, until: until,
            interrupted: read.interrupted, limit: options.listLimit
        ), made: read)
    }

    /// The items of the list `result` is or holds, or of the longest on the page, scrolling it,
    /// and scrolling to it first when none of it shows; nil when it holds none.
    private func items(of result: ReadMethod.Result, isPage: Bool, until: String?, max: Int?) throws -> CollectedList? {
        let ref = result.element.ref
        if result.table != nil { return try collect(.init(within: ref, roles: ["row"]), until: until, max: max) }
        let listing = SnapshotMethod.Params(target: target, root: ref, maxNodes: 1_000, maxDepth: 40)
        var tree = try connection.call(SnapshotMethod.self, listing).root
        if tree.children.isEmpty, !isPage {
            _ = try connection.call(ActMethod.self, .init(target: target, element: ElementSelector(ref: ref), action: .scrollTo))
            tree = try connection.call(SnapshotMethod.self, listing).root
        }
        var lists = isPage ? try rolesInPage(tree) : []
        if let list = Lines.list(in: tree), !lists.contains(where: { $0.roles == list.roles }) { lists.append(list) }
        for (index, list) in lists.enumerated() {
            do {
                return try collect(list, until: until, max: max)
            } catch let error as RPCError where error.code == RPCErrorCode.notFound && index < lists.count - 1 {
                continue
            }
        }
        return nil
    }

    /// The articles and the rows of the web page `page`, those it has more of first. They are
    /// counted in view or not where the search says that they are inside a page, and else in the
    /// listing of the page, which holds only what is in view.
    private func rolesInPage(_ page: UINode) throws -> [Lines.ItemList] {
        let counted = try ["article", "row"].map { role in
            let found = try connection.call(FindMethod.self, .init(target: target, role: role, limit: Self.presenceLimit)).matches
            let inside = found.filter { match in match.path.contains { $0.hasPrefix("webarea ") } }.count
            return (role: role, count: inside > 0 ? inside : Lines.count(role, in: page))
        }
        return counted.filter { $0.count > 0 }.sorted { $0.count > $1.count }.map { .init(within: page.ref, roles: [$0.role]) }
    }

    /// The items of `list`, scrolling it: through the first that holds `until`, `max` at most, or
    /// all there are in the time the options give. The helper gives a limited number at a time, so
    /// it is asked again for the next ones; when it refuses those, the items so far are given with
    /// why. The items are those of the first role of the list's that any element has. `goingOn`
    /// leaves out the items it gave before.
    private func collect(_ list: Lines.ItemList, until: String?, max: Int?, goingOn: Bool = false) throws -> CollectedList {
        let deadline = Date().addingTimeInterval(options.listPatience)
        var roles = list.roles[...]
        var read = CollectedList(items: [], stopped: "end", columns: nil, role: roles.first ?? "row", list: list)
        while let role = roles.first {
            read.role = role
            read.list.roles = [role]
            let wanted = max.map { $0 - read.items.count } ?? Int(Int32.max)
            let result: CollectMethod.Result
            do {
                result = try connection.call(CollectMethod.self, .init(
                    target: target, item: list.item(role), within: list.within, max: wanted, until: until,
                    maxSeconds: Swift.max(deadline.timeIntervalSinceNow, 1), continue: goingOn || !read.items.isEmpty ? true : nil
                ))
            } catch let error as RPCError where read.items.isEmpty && error.code == RPCErrorCode.notFound && roles.count > 1 {
                roles = roles.dropFirst()
                continue
            } catch let error as RPCError where !read.items.isEmpty {
                read.interrupted = Lines.reason(error)
                return read
            }
            read.items += result.items
            read.columns = read.columns ?? result.columns
            read.started = read.started ?? result.started
            read.stopped = result.stopped
            guard result.stopped == "max", result.items.count < wanted, !result.items.isEmpty else { return read }
            guard deadline.timeIntervalSinceNow > 0 else {
                read.stopped = "time"
                return read
            }
        }
        return read
    }

    /// What reading a list by scrolling it gave: its items, why it stopped, a table's columns, and
    /// the items' role.
    private struct CollectedList: Encodable {
        var items: [CollectMethod.Item]
        var stopped: String
        var columns: [String]?
        var role: String
        /// What was read.
        var list: Lines.ItemList
        /// Where the helper says reading started, when it does.
        var started: String?
        /// Why the helper refused to read on, when it did.
        var interrupted: String?
    }

    /// Checks an element until it is as expected, failing after `timeout` seconds.
    func expect(_ element: Lines.Target, _ expectation: Expectation, timeout: Double) {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            guard let checked = attempt({ try matches(element, limit: expectation.searchLimit) }) else { return }
            switch checked {
            case .failure(let error): return refuse(error)
            case .success(let nodes):
                guard let problem = expectation.problem(with: nodes) else {
                    remember(nodes.first?.ref)
                    return succeed(expectation.gone ? "gone" : nodes.first.map(Lines.element) ?? "ok", made: ["matches": nodes])
                }
                guard deadline.timeIntervalSinceNow > 0 else {
                    let said = nodes.isEmpty ? "nothing matches \(element.written)" : problem
                    return fail(Lines.failure(message: "\(said) (waited \(timeout.short) s)"))
                }
            }
            Thread.sleep(forTimeInterval: min(0.25, Swift.max(deadline.timeIntervalSinceNow, 0.01)))
        }
    }

    /// The elements in the window that `element` names; none when its ref is of an element that
    /// is gone.
    private func matches(_ element: Lines.Target, limit: Int) throws -> [UINode] {
        guard case .ref(let ref) = element else {
            let selector = element.selector
            return try connection.call(FindMethod.self, .init(
                target: target, text: selector.text, role: selector.role, identifier: selector.identifier, exact: selector.exact, limit: limit, ocr: selector.ocr
            )).matches.map(\.node)
        }
        let result: ReadMethod.Result
        do {
            result = try connection.call(ReadMethod.self, .init(target: target, element: ElementSelector(ref: ref), visible: true))
        } catch let error as RPCError where RefAdvice.saysGone(error.message) {
            return []
        }
        return try isInWindow(result) ? [result.element] : []
    }

    /// Most elements searched for one that a ref still reaches.
    private static let presenceLimit = 500

    /// Whether the element a ref still reaches is in its window, which need not be the focused
    /// one: a search there for its role and the start of its text finds the same ref. True for a
    /// window, and when too many elements match to tell.
    private func isInWindow(_ result: ReadMethod.Result) throws -> Bool {
        let node = result.element
        guard node.role != "AXWindow" else { return true }
        let isDevice = target.simulatorDevice != nil || target.androidDevice != nil
        let place = isDevice ? target : Target(app: target.app, window: result.window.id)
        let texts = [node.label, node.value, node.identifier].compactMap { $0?.split(separator: "\n").first.map { String($0.prefix(80)) } }
        let found = try connection.call(FindMethod.self, .init(
            target: place, text: texts.first { !$0.isEmpty }, role: node.role, limit: Self.presenceLimit
        )).matches
        return found.count >= Self.presenceLimit || found.contains { $0.node.ref == node.ref }
    }

    /// Lists the menu bar, or the app's menu bar extras, or the menu at `path`.
    func menus(_ path: [String], extras: Bool) {
        guard let result = send(MenuMethod.self, .init(app: target.app, path: path, extras: extras ? true : nil)) else { return }
        succeed(Lines.menus(result))
    }

    /// Lists the app's windows.
    func windows() {
        guard let result = send(WindowsMethod.self, .init(app: target.app)) else { return }
        succeed(Lines.windows(result.windows))
    }

    /// Lists the window's tabs.
    func tabs() {
        guard let result = send(TabsMethod.self, .init(target: target)) else { return }
        remember(result.tabs.first?.ref)
        succeed(Lines.tabs(result))
    }

    /// The ref of a tab, looked up among the window's tabs by its title, or checked to be one of
    /// them; nil when that failed, after writing why.
    func tabRef(_ tab: Lines.Target) -> String? { foundTab(tab)?.tab.ref }

    /// The tab that `tab` names among the window's, and whether it is the only one; nil when that
    /// failed, after writing why.
    private func foundTab(_ tab: Lines.Target) -> (tab: UINode, isOnly: Bool)? {
        var ref: String?
        switch tab {
        case .ref, .identifier:
            guard let given = self.ref(of: tab) else { return nil }
            ref = given
        case .label, .named, .exactly, .kind, .drawn: break
        }
        guard let found = send(TabsMethod.self, .init(target: target)) else { return nil }
        do {
            let chosen = if let ref { try Lines.tab(ref, in: found.tabs) } else { try Lines.tab(titled: tab.selector.text ?? "", exactly: tab.selector.exact, in: found.tabs) }
            remember(chosen.ref)
            return (chosen, found.tabs.count == 1)
        } catch {
            refuse(error)
            return nil
        }
    }

    /// Shows a tab; the only one of its window shows already.
    func showTab(_ tab: Lines.Target) {
        guard let (tab, isOnly) = foundTab(tab) else { return }
        guard !isOnly else { return succeed("\(Lines.tab(tab)); it is the window's only tab") }
        press(tab.ref)
    }

    /// Shows the tab after the one that shows, or before it.
    func showTab(after: Bool) {
        guard let found = send(TabsMethod.self, .init(target: target)) else { return }
        do {
            let beside = try Lines.tab(after: after, in: found.tabs)
            remember(beside.ref)
            guard found.tabs.count > 1 else { return succeed("\(Lines.tab(beside)); it is the window's only tab") }
            press(beside.ref)
        } catch {
            fail(Lines.reason(error))
        }
    }

    /// Presses the element `ref` names.
    private func press(_ ref: String) {
        act(ActMethod.self, .init(target: target, element: ElementSelector(ref: ref), action: .press))
    }

    /// Closes a tab: by the Close button inside it, or by the action a tab without one may offer. The
    /// last one of a window is left, since the window would close with it.
    func closeTab(_ tab: Lines.Target) {
        guard let (tab, isOnly) = foundTab(tab) else { return }
        guard !isOnly else { return fail("\(Lines.tab(tab)) is the window's only tab, and the window would close with it: window close does that") }
        let ref = tab.ref
        guard let inside = send(SnapshotMethod.self, .init(target: target, root: ref, maxNodes: 50, maxDepth: 10)) else { return }
        guard let button = Lines.closeButton(in: inside.root) else {
            return act(CloseTabMethod.self, .init(target: target, tab: ref), worded: Lines.closedTab)
        }
        press(button.ref)
    }

    /// Quits the app, or kills it.
    func quit(force: Bool) {
        guard let result = send(QuitMethod.self, .init(app: target.app, force: force)) else { return }
        if result.quit {
            succeed(result.message)
        } else {
            fail(Lines.failure(message: result.message))
        }
    }

    /// Reads the clipboard.
    func clipboard() {
        guard let result = send(ClipboardMethod.self, .init()) else { return }
        succeed(Lines.clipboard(result))
    }

    /// Does what `line` asks of the simulator or Android device the session is for.
    func device(_ line: DeviceLine) {
        if line.action == .list, target.simulatorDevice == nil, target.androidDevice == nil { return listDevices() }
        do {
            switch try line.request(for: target, directory: options.directory) {
            case .simulator(let params):
                let limit: TimeInterval = params.action == .boot ? 900 : params.action == .install ? 360 : 180
                guard var result = send(SimulatorMethod.self, params, timeout: limit) else { return }
                result.notices = Lines.worded(result.notices)
                succeed(Lines.joined(Render.simulator(result)))
            case .android(let params):
                let limit: TimeInterval = [.boot, .install].contains(params.action) ? 360 : 180
                guard var result = send(AndroidMethod.self, params, timeout: limit) else { return }
                result.notices = Lines.worded(result.notices)
                succeed(Lines.joined(Render.android(result)))
            }
        } catch {
            refuse(error)
        }
    }

    /// Lists the simulators and the Android devices there are, each kind with how a call names one.
    private func listDevices() {
        guard let simulators = attempt({ Render.simulator(try connection.call(SimulatorMethod.self, .init(action: .list))) }),
              let android = attempt({ Render.android(try connection.call(AndroidMethod.self, .init(action: .list))) }) else { return }
        func said(_ kind: String, _ list: Result<String, any Error>) -> String {
            switch list {
            case .success(let list): "\(kind): \(Lines.joined(list))"
            case .failure(let error): "\(kind): \(Lines.reason(error))"
            }
        }
        succeed([said("simulators, as app sim:<name>", simulators), said("Android, as app android:<name>", android)].joined(separator: " | "))
    }

    /// Starts a build, or builds to the end for a caller that waits for it.
    func build(_ line: BuildLine) {
        let request = line.request(for: target, directory: options.directory)
        guard options.waitsForBuilds else {
            let id = BuildJobs.shared.start(request, run: line.run)
            return succeed("started \(id); build status \(id) says how it goes")
        }
        guard let built = attempt({ try AppBuilder.run(request, running: line.run, caller: connection) }) else { return }
        switch built {
        case .success(let report) where report.build.succeeded: succeed(Lines.joined(Lines.worded(report.text)), made: report)
        case .success(let report): fail(Lines.failure(message: report.text))
        case .failure(let error): refuse(error)
        }
    }

    /// Saves stills of a movie.
    func saveFrames(of movie: String, every: Double, in folder: String?) {
        let file = URL(fileURLWithPath: LaunchMethod.openItem(movie, relativeTo: options.directory))
        let place = folder.map { LaunchMethod.openItem($0, relativeTo: options.directory) } ?? file.deletingPathExtension().path + "-frames"
        guard FileManager.default.fileExists(atPath: file.path) else { return fail(Lines.failure(message: "There is no file \(file.path).")) }
        do {
            let written = try FrameExtractor.extract(from: file, every: every, into: place)
            succeed("saved \(written) still\(written == 1 ? "" : "s") to \(place)", made: SavedFrames(frames: written, folder: place))
        } catch let problem as LineProblem {
            fail(Lines.failure(message: problem.message))
        } catch {
            fail(Lines.failure(message: "Couldn't read \(file.lastPathComponent): \(error.localizedDescription)"), of: error)
        }
    }

    /// Says how a build started by a line is doing.
    func buildStatus(_ id: String) {
        do {
            succeed(Lines.joined(try BuildJobs.shared.status(id)))
        } catch {
            refuse(error)
        }
    }

    /// Starts recording the app to `path`, or to a file of Otto's own.
    func startRecording(_ path: String?, seconds: Double) {
        let file: String
        do {
            file = try path.map { LaunchMethod.openItem($0, relativeTo: options.directory) } ?? TemporaryScreenshots.movie(of: target.app).path
        } catch {
            return fail(Lines.failure(message: "Couldn't make a file for the recording: \((error as? LineProblem)?.message ?? error.localizedDescription)"))
        }
        guard let result = send(RecordStartMethod.self, .init(target: target, path: file, maxSeconds: seconds)) else { return }
        succeed("recording \(result.id) to \(result.path); record stop ends it")
    }

    /// Stops one recording, or every one of the caller's.
    func stopRecording(_ id: String?) {
        guard let result = send(RecordStopMethod.self, .init(id: id)) else { return }
        let stopped = result.recordings.map { "\($0.id): \($0.path) (\($0.seconds.short) s, \($0.bytes) bytes)" }
        succeed(stopped.isEmpty ? "no recordings were running" : stopped.joined(separator: "; "))
    }
}

/// Where a read of a list stopped, for one that goes on from there.
struct ReadSoFar {
    /// What was read, and the items' role.
    var list: Lines.ItemList
    var role: String
    var columns: [String]?
    /// The items read and not given, which the next read starts with.
    var left: [CollectMethod.Item]
}

/// What `record frames` saved.
struct SavedFrames: Encodable {
    var frames: Int
    var folder: String
}
