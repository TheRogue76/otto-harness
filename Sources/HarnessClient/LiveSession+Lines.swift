import Foundation
import HarnessProtocol

extension LiveSession {
    /// The word a menu path starts with to mean the app's menu bar extras.
    static let extrasWord = "extras"

    /// `path` below the menu bar extras, when it starts with them; nil for the menu bar.
    static func extras(_ path: [String]) -> [String]? {
        path.first?.lowercased() == extrasWord ? Array(path.dropFirst()) : nil
    }

    /// Lists the elements `wanted` names.
    func find(_ wanted: LiveLines.Target) {
        let selector = wanted.selector
        guard let result = send(FindMethod.self, .init(
            target: target, text: selector.text, role: selector.role, identifier: selector.identifier, limit: LiveLines.findLimit
        )) else { return }
        remember(result.matches.first?.node.ref)
        succeed(LiveLines.found(result, wanted))
    }

    /// Reads what `params` name, `name` in a refusal. A list or table some of whose items a plain
    /// read leaves out is read again by scrolling it to its end; with `until` or `max` any list or
    /// table is, and what holds none is refused.
    func read(_ params: ReadMethod.Params, until: String?, max: Int?, named name: String) {
        let limited = until != nil || max != nil
        var params = params
        if limited { params.visible = true }
        guard let result = send(ReadMethod.self, params) else { return }
        remember(result.element.ref)
        let plain = LiveLines.read(result, limit: params.page == true ? LiveLines.listReadLimit : nil)
        guard limited || LiveLines.showsPartOfList(result) else { return succeed(plain) }
        settleRunning()
        guard !lost else { return }
        var list: LiveLines.ItemList?
        if result.table != nil {
            list = LiveLines.ItemList(within: result.element.ref, roles: ["row"])
        } else if params.page == true, let role = commonerRole(["article", "row"]) {
            list = LiveLines.ItemList(within: result.element.ref, roles: [role])
        } else {
            guard !lost else { return }
            guard let tree = send(SnapshotMethod.self, .init(target: target, root: result.element.ref, maxNodes: 250, maxDepth: 40)) else { return }
            list = LiveLines.list(in: tree.root)
        }
        guard let list else {
            guard limited else { return succeed(plain) }
            return fail("until and max go with a list or a table, and \(name) holds none; read it without them")
        }
        guard let read = collect(list, until: until, max: max) else { return }
        succeed(LiveLines.items(read.items, stopped: read.stopped, columns: read.columns, role: read.role, until: until))
    }

    /// The one of `roles` that the most elements in the window have, in view or not; nil when none
    /// has any.
    private func commonerRole(_ roles: [String]) -> String? {
        var most: (role: String, count: Int)?
        for role in roles {
            guard case .success(let found)? = attempt({ try connection.call(FindMethod.self, .init(target: target, role: role, limit: Self.presenceLimit)) })
            else { return nil }
            if found.matches.count > most?.count ?? 0 { most = (role, found.matches.count) }
        }
        return most?.role
    }

    /// The longest a list is scrolled, in seconds.
    static let listPatience: Double = 45

    /// The items of `list`, scrolling it: through the first that holds `until`, `max` at most, or
    /// all there are in `listPatience` seconds. The helper gives a limited number at a time, so
    /// it is asked again for the next ones. The items are those of the first role of the list's
    /// that any element has; nil when it failed, after writing why.
    private func collect(_ list: LiveLines.ItemList, until: String?, max: Int?) -> CollectedList? {
        let deadline = Date().addingTimeInterval(Self.listPatience)
        var roles = list.roles[...]
        var items: [CollectMethod.Item] = []
        var columns: [String]?
        while let role = roles.first {
            let wanted = max.map { $0 - items.count } ?? Int(Int32.max)
            let asked = attempt { try connection.call(CollectMethod.self, .init(
                target: target, item: ElementSelector(role: role), within: list.within, max: wanted, until: until,
                maxSeconds: Swift.max(deadline.timeIntervalSinceNow, 1), continue: items.isEmpty ? nil : true
            )) }
            let result: CollectMethod.Result
            switch asked {
            case .success(let given)?: result = given
            case .failure(let error as RPCError)? where error.code == RPCErrorCode.notFound && items.isEmpty && roles.count > 1:
                roles = roles.dropFirst()
                continue
            case .failure(let error)?:
                refuse(error)
                return nil
            case nil: return nil
            }
            items += result.items
            columns = columns ?? result.columns
            guard result.stopped == "max", result.items.count < wanted, !result.items.isEmpty else {
                return CollectedList(items: items, stopped: result.stopped, columns: columns, role: role)
            }
            guard deadline.timeIntervalSinceNow > 0 else { return CollectedList(items: items, stopped: "time", columns: columns, role: role) }
        }
        return nil
    }

    /// What reading a list by scrolling it gave: its items, why it stopped, a table's columns, and
    /// the items' role.
    private struct CollectedList {
        var items: [CollectMethod.Item]
        var stopped: String
        var columns: [String]?
        var role: String
    }

    /// Checks an element until it is as expected, failing after `timeout` seconds.
    func expect(_ element: LiveLines.Target, _ expectation: Expectation, timeout: Double) {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            guard let checked = attempt({ try matches(element) }) else { return }
            switch checked {
            case .failure(let error): return refuse(error)
            case .success(let nodes):
                guard let problem = FlowRunner.check(nodes, expectation, line: LiveLines.element) else {
                    remember(nodes.first?.ref)
                    return succeed(expectation.gone ? "gone" : nodes.first.map(LiveLines.element) ?? "ok")
                }
                guard deadline.timeIntervalSinceNow > 0 else {
                    let said = nodes.isEmpty ? "nothing matches \(element.written)" : problem
                    return fail(LiveLines.failure(message: "\(said) (waited \(FlowRunner.seconds(timeout)))"))
                }
            }
            Thread.sleep(forTimeInterval: min(0.25, Swift.max(deadline.timeIntervalSinceNow, 0.01)))
        }
    }

    /// The elements in the window that `element` names; none when its ref is of an element that
    /// is gone.
    private func matches(_ element: LiveLines.Target) throws -> [UINode] {
        guard case .ref(let ref) = element else {
            let selector = element.selector
            return try connection.call(FindMethod.self, .init(
                target: target, text: selector.text, role: selector.role, identifier: selector.identifier, limit: LiveLines.findLimit
            )).matches.map(\.node)
        }
        let node: UINode
        do {
            node = try connection.call(ReadMethod.self, .init(target: target, element: ElementSelector(ref: ref), visible: true)).element
        } catch let error as RPCError where error.message.contains(RefAdvice.goneMiddle) {
            return []
        }
        return try isInWindow(node) ? [node] : []
    }

    /// Most elements searched for one that a ref still reaches.
    private static let presenceLimit = 500

    /// Whether `node`, which its ref still reaches, is in the window: a search for its label or
    /// identifier finds the same ref. True when it has neither, or too many elements match.
    private func isInWindow(_ node: UINode) throws -> Bool {
        guard let text = node.label ?? node.identifier, !text.isEmpty, text.count <= 100 else { return true }
        let found = try connection.call(FindMethod.self, .init(target: target, text: text, limit: Self.presenceLimit)).matches
        return found.count >= Self.presenceLimit || found.contains { $0.node.ref == node.ref }
    }

    /// Lists the menu bar, or the menu at `path`.
    func menus(_ path: [String]) {
        settleRunning()
        let extras = Self.extras(path)
        guard !lost, let result = send(MenuMethod.self, .init(app: target.app, path: extras ?? path, extras: extras == nil ? nil : true)) else { return }
        succeed(LiveLines.menus(result))
    }

    /// Lists the app's windows.
    func windows() {
        settleRunning()
        guard !lost, let result = send(WindowsMethod.self, .init(app: target.app)) else { return }
        succeed(LiveLines.windows(result.windows))
    }

    /// Lists the window's tabs.
    func tabs() {
        settleRunning()
        guard !lost, let result = send(TabsMethod.self, .init(target: target)) else { return }
        remember(result.tabs.first?.ref)
        succeed(LiveLines.tabs(result))
    }

    /// The ref of a tab, looked up among the window's tabs when it is named by its title; nil when
    /// that failed, after writing why.
    func tabRef(_ tab: LiveLines.Target) -> String? {
        switch tab {
        case .ref, .identifier:
            return ref(of: tab)
        case .label(let title), .named(_, let title):
            settleRunning()
            guard !lost, let found = send(TabsMethod.self, .init(target: target)) else { return nil }
            do {
                let ref = try LiveLines.tab(titled: title, in: found.tabs).ref
                remember(ref)
                return ref
            } catch {
                refuse(error)
                return nil
            }
        }
    }

    /// Presses the element `ref` names.
    func press(_ ref: String) {
        act(ActMethod.self, .init(target: target, element: ElementSelector(ref: ref), action: .press, live: true))
    }

    /// Presses the Close button inside a tab.
    func closeTab(_ tab: LiveLines.Target) {
        guard let ref = tabRef(tab) else { return }
        guard let inside = send(SnapshotMethod.self, .init(target: target, root: ref, maxNodes: 50, maxDepth: 10)) else { return }
        guard let button = LiveLines.closeButton(in: inside.root) else {
            return fail("\(ref) shows no Close button; tab \(ref) and then key \(LiveLines.shortcutKey)+w closes it")
        }
        press(button.ref)
    }

    /// Starts the app, or opens files and addresses with it.
    func launch(_ line: LaunchLine) {
        guard let result = attempt({ try line.run(app: target.app, window: target.window.map { String($0) }, on: connection) }) else { return }
        switch result {
        case .success(let reply): succeed(reply)
        case .failure(let error): refuse(error)
        }
    }

    /// Quits the app, or kills it.
    func quit(force: Bool) {
        guard let result = send(QuitMethod.self, .init(app: target.app, force: force)) else { return }
        if result.quit {
            succeed(result.message)
        } else {
            fail(LiveLines.failure(message: result.message))
        }
    }

    /// Reads the clipboard.
    func clipboard() {
        settleRunning()
        guard !lost, let result = send(ClipboardMethod.self, .init()) else { return }
        succeed(LiveLines.clipboard(result))
    }

    /// Does what `line` asks of the simulator or Android device the session is for.
    func device(_ line: DeviceLine) {
        do {
            switch try line.request(for: target) {
            case .simulator(let params):
                guard let result = send(SimulatorMethod.self, params) else { return }
                succeed(LiveLines.joined(Render.simulator(result)))
            case .android(let params):
                guard let result = send(AndroidMethod.self, params) else { return }
                succeed(LiveLines.joined(Render.android(result)))
            }
        } catch {
            refuse(error)
        }
    }

    /// Says how a build started by a line is doing.
    func buildStatus(_ id: String) {
        do {
            succeed(LiveLines.joined(try BuildJobs.shared.status(id, inLines: true)))
        } catch {
            refuse(error)
        }
    }

    /// Starts recording the app to `path`, or to a file of Otto's own.
    func startRecording(_ path: String?, seconds: Double) {
        let file: String
        do {
            file = try path.map { LaunchMethod.openItem($0) } ?? TemporaryScreenshots.movie(of: target.app).path
        } catch {
            return fail(LiveLines.failure(message: "Couldn't make a file for the recording: \(error.localizedDescription)"))
        }
        guard let result = send(RecordStartMethod.self, .init(target: target, path: file, maxSeconds: seconds)) else { return }
        succeed("recording \(result.id) to \(result.path); record stop ends it")
    }

    /// Stops one recording, or every one of the caller's.
    func stopRecording(_ id: String?) {
        settleRunning()
        guard !lost, let result = send(RecordStopMethod.self, .init(id: id)) else { return }
        let stopped = result.recordings.map { "\($0.id): \($0.path) (\($0.seconds.short) s, \($0.bytes) bytes)" }
        succeed(stopped.isEmpty ? "no recordings were running" : stopped.joined(separator: "; "))
    }
}

extension BuildLine {
    /// Starts the build for a session on `target`, and says its ID.
    func start(for target: Target) -> String {
        let id = BuildJobs.shared.start(request(for: target), run: run)
        return "\(id); build status \(id) says how it goes"
    }
}
