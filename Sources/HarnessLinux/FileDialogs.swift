import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// Finding the file dialog an app has open: its own, or one a desktop portal shows for it in
/// another process.
struct FileDialog: Sendable {
    var app: ATSPIApp
    var path: String
    var title: String
    var connection: DBusConnection

    /// The file dialogs among an app's windows that show.
    static func dialogs(of app: ATSPIApp, on connection: DBusConnection) async -> [FileDialog] {
        let items = (try? await ATSPI.walk(app.bus, on: connection, from: ATSPI.root, limit: 200, depth: 2)) ?? []
        var found: [FileDialog] = []
        for item in items where AppWindows.isWindow(item) && item.states.contains(.showing) {
            let identifier = (try? await connection.property(app.bus, item.path, ATSPI.accessible, "AccessibleId", timeout: ATSPI.timeout))?.string ?? ""
            if item.childCount > 0, FileDialogTree.kind(role: item.role, identifier: identifier) != nil {
                found.append(FileDialog(app: app, path: item.path, title: item.name, connection: connection))
            }
        }
        return found
    }

    /// What the first elements of the dialog show, to compare with another reading; only those, since
    /// KDE's dialog answers for one element at a time and holds every folder there is. Empty once
    /// it has closed.
    func reading() async -> [String] {
        let items = (try? await ATSPI.walk(app.bus, on: connection, from: path, limit: 200, breadth: 20)) ?? []
        return items.map { "\($0.path)|\($0.role)|\($0.name)|\($0.states.bits)|\($0.childCount)" }
    }

    /// The dialog as it is now; nil once it has closed. Its elements are asked for one by one, since
    /// GTK 4's cache lags behind a list as it scrolls, and only the first of a long list, since
    /// KDE's holds every folder there is.
    func tree() async -> FileDialogTree? {
        guard let items = try? await ATSPI.walk(app.bus, on: connection, from: path, limit: 6000, breadth: 400),
              let window = items.first(where: { $0.path == path }),
              window.states.contains(.showing) else { return nil }
        let nodes = await withTaskGroup(of: (Int, FileDialogTree.Node).self) { group in
            for (index, item) in ATSPITree.select(items, from: path, limit: 4000).enumerated() {
                group.addTask { (index, await node(item)) }
            }
            var nodes: [(Int, FileDialogTree.Node)] = []
            for await node in group { nodes.append(node) }
            return nodes.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return FileDialogTree(nodes)
    }

    private func node(_ item: ATSPIItem) async -> FileDialogTree.Node {
        let isEditable = item.interfaces.contains(LinuxDesktop.Element.editableText) && item.states.contains(.editable)
        async let identifier = try? connection.property(app.bus, item.path, ATSPI.accessible, "AccessibleId", timeout: ATSPI.timeout)
        async let actions = item.interfaces.contains(LinuxDesktop.Element.action)
            ? await ATSPITree.actionNames(of: item.path, bus: app.bus, on: connection) : []
        async let relations = isEditable
            ? try? connection.call(app.bus, item.path, ATSPI.accessible, "GetRelationSet", timeout: ATSPI.timeout) : nil
        return FileDialogTree.Node(
            path: item.path, parent: item.parent, role: item.role, name: item.name, identifier: await identifier?.string ?? "",
            states: item.states, actions: await actions, isEditable: isEditable, isLabelled: ATSPITree.labelledBy(in: await relations?.first) != nil
        )
    }

    /// Whether a dialog is showing.
    enum Presence {
        case open, closed
        /// Its app didn't answer.
        case unknown
    }

    /// Whether it is still open. Only an answer that leaves it out, or its app being gone, means
    /// that it closed.
    func presence() async -> Presence {
        do {
            let children = try await connection.call(app.bus, ATSPI.root, ATSPI.accessible, "GetChildren", timeout: ATSPI.timeout).first?.elements ?? []
            guard children.contains(where: { $0.fields?.last?.string == path }) else { return .closed }
            let states = try await connection.call(app.bus, path, ATSPI.accessible, "GetState", timeout: ATSPI.timeout).first?.elements ?? []
            return ATSPIStates(words: states.compactMap(\.int)).contains(.showing) ? .open : .closed
        } catch DBusError.failed(let name, _) where ["UnknownObject", "ServiceUnknown", "UnknownMethod"].contains(where: name.hasSuffix) {
            return .closed
        } catch {
            return .unknown
        }
    }

    /// Performs the action called `name` of the element at `path`.
    func perform(_ name: String, on node: FileDialogTree.Node) async throws -> Bool {
        guard let index = node.actions.firstIndex(of: name) else { return false }
        return try await perform(index, on: node.path)
    }

    private func perform(_ index: Int, on path: String) async throws -> Bool {
        try await connection.call(
            app.bus, path, LinuxDesktop.Element.action, "DoAction", [.int32(Int32(index))], timeout: ATSPI.timeout
        ).first?.bool != false
    }

    /// Presses a button.
    func press(_ node: FileDialogTree.Node) async throws -> Bool {
        let names = await ATSPITree.actionNames(of: node.path, bus: app.bus, on: connection)
        guard let index = ATSPIRoles.actionIndex("AXPress", in: names) else { return false }
        return try await perform(index, on: node.path)
    }

    func text(of node: FileDialogTree.Node) async -> String? {
        try? await connection.call(
            app.bus, node.path, LinuxDesktop.Element.text, "GetText", [.int32(0), .int32(-1)], timeout: ATSPI.timeout
        ).first?.string
    }

    func setText(_ text: String, of node: FileDialogTree.Node) async throws -> Bool {
        try await connection.call(
            app.bus, node.path, LinuxDesktop.Element.editableText, "SetTextContents", [.string(text)], timeout: ATSPI.timeout
        ).first?.bool != false
    }

    /// Deselects everything in GTK 3's table of files; false when that can't be told to have worked.
    func clearSelection(in table: FileDialogTree.Node) async -> Bool {
        _ = try? await connection.call(app.bus, table.path, LinuxDesktop.Element.selection, "ClearSelection", timeout: ATSPI.timeout)
        return (try? await connection.property(app.bus, table.path, Self.table, "NSelectedRows", timeout: ATSPI.timeout))?.int == 0
    }

    private static let table = "org.a11y.atspi.Table"

    /// The names in the first column of GTK 3's table of files, and whether each can be chosen; nil
    /// when it is too long to read or doesn't answer.
    func names(in table: FileDialogTree.Node) async -> [String: Bool]? {
        guard let rows = (try? await connection.property(app.bus, table.path, Self.table, "NRows", timeout: ATSPI.timeout))?.int, rows <= 5000 else { return nil }
        return await withTaskGroup(of: (String, Bool)?.self) { group in
            for row in 0..<max(rows, 0) {
                group.addTask {
                    let reply = try? await connection.call(
                        app.bus, table.path, Self.table, "GetAccessibleAt", [.int32(Int32(clamping: row)), .int32(0)], timeout: ATSPI.timeout
                    )
                    guard let cell = reply?.first?.fields?.last?.string,
                          let parts = try? await ATSPI.walk(app.bus, on: connection, from: cell, limit: 6, depth: 2),
                          let name = parts.first(where: { !$0.name.isEmpty }) else { return nil }
                    return (name.name, name.states.contains(.sensitive))
                }
            }
            var names: [String: Bool] = [:]
            var missed = false
            for await entry in group {
                guard let (name, isSensitive) = entry else {
                    missed = true
                    continue
                }
                names[name] = isSensitive
            }
            return missed ? nil : names
        }
    }

    /// The path of the only item selected in a list; nil when none or several are.
    func onlySelected(in list: FileDialogTree.Node) async -> String? {
        guard (try? await connection.property(app.bus, list.path, LinuxDesktop.Element.selection, "NSelectedChildren", timeout: ATSPI.timeout))?.int == 1 else { return nil }
        return try? await connection.call(
            app.bus, list.path, LinuxDesktop.Element.selection, "GetSelectedChild", [.int32(0)], timeout: ATSPI.timeout
        ).first?.fields?.last?.string
    }

    /// The positions of the items a list has built, and whether one of them starts with `name`.
    func rows(of list: FileDialogTree.Node, called name: String) async -> (positions: [Int], found: Bool) {
        let children = try? await connection.call(app.bus, list.path, ATSPI.accessible, "GetChildren", timeout: ATSPI.timeout).first?.elements
        let paths = (children ?? []).compactMap { $0.fields?.last?.string }
        async let places = LinuxDesktop.listPositions(of: paths, bus: app.bus, on: connection)
        let names = await withTaskGroup(of: String?.self) { group in
            for path in paths {
                group.addTask { try? await connection.property(app.bus, path, ATSPI.accessible, "Name", timeout: ATSPI.timeout).string }
            }
            var names: [String] = []
            for await name in group { names += [name].compactMap(\.self) }
            return names
        }
        return (await places.values.map(\.position).sorted(), names.contains { $0 == name || $0.hasPrefix(name + " ") || $0.hasPrefix(name + ". ") })
    }

    /// Selects an item of a list, whose place among the list's children is `index`.
    func select(_ item: FileDialogTree.Node, at index: Int, in list: FileDialogTree.Node) async throws -> Bool {
        let holder = ATSPIItem(
            path: list.path, parent: "", index: 0, childCount: 0, interfaces: [], name: "", role: list.role, description: "", states: list.states
        )
        let element = LinuxDesktop.Element(bus: app.bus, item: holder, connection: connection, name: title)
        if try await LinuxDesktop.select(item.path, at: index, in: list.path, of: element) == .selected { return true }
        guard let goal = await position(of: item.path) else { return false }
        return await Self.seek(goal) { place in
            guard (try? await element.call(LinuxDesktop.Element.selection, "SelectChild", [.int32(Int32(clamping: place))]).first?.bool) == true else { return .none }
            guard let path = try? await element.call(LinuxDesktop.Element.selection, "GetSelectedChild", [.int32(0)]).first?.fields?.last?.string,
                  let position = await position(of: path) else { return .unnamed }
            return .item(position)
        }
    }

    private func position(of path: String) async -> Int? {
        await LinuxDesktop.listPositions(of: [path], bus: app.bus, on: connection)[path]?.position
    }

    /// What selecting a place in a list selected.
    enum Sought: Equatable {
        /// The item at this position of the whole list.
        case item(Int)
        /// One that isn't in the tree.
        case unnamed
        /// The list has no such place.
        case none
    }

    /// Selects the item at the position `goal` of a table of GTK 4's, which takes places among the
    /// rows it keeps, some hundred more than it shows, in order. Each selection that says which
    /// row it took tells how far to go. False when it isn't found.
    static func seek(_ goal: Int, select: (Int) async -> Sought) async -> Bool {
        var place = 0
        var tried: Set<Int> = []
        while tried.count < 400, place >= 0 {
            guard tried.insert(place).inserted else {
                place += 1
                continue
            }
            switch await select(place) {
            case .none: return false
            case .item(goal): return true
            case .item(let position) where position > goal: place -= position - goal
            case .item, .unnamed: place += 1
            }
        }
        return false
    }
}

/// The requests apps have open with the desktop portals, which show file dialogs for them.
enum PortalRequests {
    static let path = "/org/freedesktop/portal/desktop/request"
    static let backendPrefix = "org.freedesktop.impl.portal.desktop."

    /// One request an app has open.
    struct Request: Hashable, Sendable {
        /// The process of the portal backend that answers it.
        var backend: Int32
        /// The process of the app that made it.
        var requester: Int32
        var path: String
    }

    /// The process ids of the apps with a request open in each running portal backend, by the
    /// backend's process id.
    static func requesters() async -> [Int32: Set<Int32>] {
        Dictionary(grouping: await open(), by: \.backend).mapValues { Set($0.map(\.requester)) }
    }

    /// Every request open in a running portal backend. Its path says which bus connection made it.
    static func open() async -> Set<Request> {
        guard let bus = try? await SessionBus.shared.connection(),
              let names = try? await bus.call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames").first?.elements else {
            return []
        }
        var found: Set<Request> = []
        for name in names.compactMap(\.string) where name.hasPrefix(backendPrefix) || name == "org.gnome.Nautilus" {
            guard let backend = await pid(of: name, on: bus) else { continue }
            for sender in await children(of: path, in: name, on: bus) {
                let tokens = await children(of: path + "/" + sender, in: name, on: bus)
                guard !tokens.isEmpty, let requester = await pid(of: busName(sender), on: bus) else { continue }
                for token in tokens { found.insert(Request(backend: backend, requester: requester, path: "\(path)/\(sender)/\(token)")) }
            }
        }
        return found
    }

    /// The bus name a request's path gives as `1_42`.
    static func busName(_ sender: String) -> String {
        ":" + sender.replacingOccurrences(of: "_", with: ".")
    }

    /// The names of the nodes right below an object, from its introspection data.
    static func childNames(in introspection: String) -> [String] {
        introspection.components(separatedBy: "<node name=\"").dropFirst().compactMap { $0.split(separator: "\"").first.map(String.init) }
    }

    private static func children(of path: String, in name: String, on bus: DBusConnection) async -> [String] {
        let reply = try? await bus.call(name, path, "org.freedesktop.DBus.Introspectable", "Introspect", timeout: .seconds(2))
        return reply?.first?.string.map(childNames) ?? []
    }

    private static func pid(of name: String, on bus: DBusConnection) async -> Int32? {
        let reply = try? await bus.call(
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID", [.string(name)]
        )
        return reply?.first?.int.map { Int32(truncatingIfNeeded: $0) }
    }
}

/// Answers an open file dialog with a path through accessibility.
struct FileDialogAnswer: Sendable {
    var dialog: FileDialog
    /// The app that asked for the file, as messages name it.
    var name: String
    /// The home folder of the process that shows the dialog.
    var home: String
    var aborted: @Sendable () async -> Bool

    /// Chooses the file at `url` and returns once the dialog has closed on that. Open is pressed
    /// only when what it would open is that file, by its whole path. The dialog is left open when it
    /// doesn't take the file; one that closes before Open was pressed was cancelled.
    func choose(_ url: URL) async throws {
        do {
            guard let tree = await dialog.tree() else { throw cancelled }
            try await refuseUntakeable(url, in: tree)
            if tree.kind == .nautilus, let list = tree.fileList, tree.node(identifier: "accept_button")?.states.contains(.sensitive) == true,
               await dialog.onlySelected(in: list) == nil, (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true {
                throw notTaken(url)
            }
            switch tree.kind {
            case .gtk3: try await typePathGTK3(url, in: tree)
            case .qt: try await typePathQt(url, in: tree)
            case .gtk4, .nautilus: try await pickInList(url, in: tree)
            }
        } catch let error as RPCError where error.code == RPCErrorCode.stoppedByUser {
            throw error
        } catch {
            throw await dialog.presence() == .closed ? cancelled : error
        }
        guard try await waitUntilClosed() else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog didn't close with \(url.lastPathComponent); it may not take it, or be asking something. Look at it.")
        }
    }

    /// Refuses what the dialog wouldn't let a user choose, where it shows that: a file in one for
    /// folders, or one that is disabled or missing in the list while that shows the file's folder.
    /// A name that starts with a dot is left out of the list, but can be chosen.
    private func refuseUntakeable(_ url: URL, in tree: FileDialogTree) async throws {
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        if tree.takesOnlyFolders, !isFolder {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog takes only folders, and \(url.lastPathComponent) isn't one, so nothing was chosen. The dialog is still open.")
        }
        if tree.kind == .gtk4 || tree.kind == .nautilus, tree.showsDisabled(url.lastPathComponent) { throw notTaken(url) }
        guard let table = tree.fileTable, tree.pathBarFolder(home: home) == url.deletingLastPathComponent().path, !url.lastPathComponent.hasPrefix("."),
              let names = await dialog.names(in: table), !names.isEmpty else { return }
        guard let canBeChosen = names[url.lastPathComponent] else { throw notListed(url) }
        if !canBeChosen { throw notTaken(url) }
    }

    /// Does what accepts the file: `press` gives false when the dialog refused it. The dialog may
    /// be gone before it answers.
    private func accept(_ press: () async throws -> Bool) async throws {
        try await checkStop()
        do {
            guard try await press() else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog refused to be accepted, so nothing was chosen. The dialog is still open.")
            }
        } catch DBusError.timedOut {
        } catch DBusError.failed(let name, _) where name.hasSuffix("NoReply") {
        }
    }

    /// Brings up GTK 3's path field, puts the path in it and does what Return does there, once the
    /// field holds just that and no file is selected in the list, so that there is nothing else to
    /// open.
    private func typePathGTK3(_ url: URL, in tree: FileDialogTree) async throws {
        var tree = tree
        if tree.pathField == nil {
            guard let widget = tree.nodes.last(where: { $0.role == 19 && $0.actions.contains("Show location") }) else { throw noPathField }
            try await checkStop()
            _ = try await dialog.perform("Show location", on: widget)
            tree = try await wait(for: { $0.pathField != nil }, orElse: noPathField)
        }
        guard let field = tree.pathField else { throw noPathField }
        try await put(url.path, in: field)
        if let table = tree.fileTable {
            guard await dialog.clearSelection(in: table) else { throw somethingElse(url) }
        }
        try await Task.sleep(for: .milliseconds(200))
        guard let now = await dialog.tree() else { throw cancelled }
        guard let shown = now.pathField, await dialog.text(of: shown) == url.path else { throw somethingElse(url) }
        guard let action = shown.actions.first(where: { $0.lowercased() == "activate" }) else { throw noPathField }
        try await accept { try await dialog.perform(action, on: shown) }
    }

    /// Puts the path in Qt's name field and presses the button that this makes pressable, once the
    /// field holds just that, which is what the button opens.
    private func typePathQt(_ url: URL, in tree: FileDialogTree) async throws {
        guard let field = tree.pathField else { throw noPathField }
        var before = tree.pressableButtons
        if !tree.takesOnlyFolders {
            try await put("", in: field)
            try await Task.sleep(for: .milliseconds(150))
            before = await dialog.tree()?.pressableButtons ?? []
        }
        try await put(url.path, in: field)
        let ready = try await wait(for: { $0.acceptButton(before: before) != nil }, orElse: notTaken(url))
        try await Task.sleep(for: .milliseconds(150))
        guard let button = ready.acceptButton(before: before), let shown = await dialog.tree()?.pathField, await dialog.text(of: shown) == url.path else {
            throw somethingElse(url)
        }
        try await accept { try await dialog.press(button) }
    }

    private func put(_ text: String, in field: FileDialogTree.Node) async throws {
        try await checkStop()
        guard try await dialog.setText(text, of: field) else { throw noPathField }
        for _ in 0..<20 {
            if await dialog.text(of: field) == text { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw noPathField
    }

    /// Goes up to the file's folder, selects the file in the list and accepts it, for the dialogs
    /// that go to a path only with a key.
    private func pickInList(_ url: URL, in tree: FileDialogTree) async throws {
        let folder = url.deletingLastPathComponent().path
        let shown = try await shownFolder(in: tree)
        guard let shown, FileDialogTree.isAbove(folder, shown) else { throw outOfReach(shown) }
        if shown != folder { try await goUp(to: folder, from: shown, in: tree) }
        let there = try await wait(for: { $0.itemCount > 0 }, orElse: notListed(url))
        let selected = try await listing(url, in: there)
        let items = selected.items(called: url.lastPathComponent)
        guard let list = selected.fileList, items.count == 1,
              let index = selected.children(of: list.path).firstIndex(where: { $0.path == items[0].path }) else { throw notListed(url) }
        try await checkStop()
        try await refuseUntakeable(url, in: selected)
        guard try await dialog.select(items[0], at: index, in: list) else { throw notListed(url) }
        if selected.kind == .nautilus {
            _ = try await wait(for: { $0.node(identifier: "accept_button")?.states.contains(.sensitive) == true }, orElse: notTaken(url))
        }
        guard let now = await dialog.tree(), let window = now.nodes.first else { throw cancelled }
        guard now.items(called: url.lastPathComponent).map(\.path) == [items[0].path], await dialog.onlySelected(in: list) == items[0].path else {
            throw somethingElse(url)
        }
        if let button = now.node(identifier: "accept_button") {
            try await accept { try await dialog.press(button) }
        } else {
            try await accept { try await dialog.perform("default.activate", on: window) }
        }
    }

    /// The folder the dialog shows; nil when it can't be told, as for recent files.
    private func shownFolder(in tree: FileDialogTree) async throws -> String? {
        if tree.kind == .gtk4 {
            return tree.pathBar.flatMap { bar in FileDialogTree.folder(bar.folders.prefix(bar.shown + 1).map(\.name), home: home) }
        }
        guard let toolbar = tree.node(identifier: "toolbar"), try await dialog.perform("toolbar.edit-location", on: toolbar) else { return nil }
        let edited = try await wait(for: { $0.pathField != nil }, orElse: noPathField)
        guard let field = edited.pathField else { return nil }
        let text = await dialog.text(of: field)
        if let holder = edited.nodes.first(where: { $0.path == field.parent }),
           let cancel = edited.below(holder.path).first(where: { $0.role == 43 }) {
            _ = try await dialog.press(cancel)
            _ = try await wait(for: { $0.pathField == nil }, orElse: noPathField)
        }
        guard var path = text, path.hasPrefix("/") else { return nil }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    private func goUp(to folder: String, from shown: String, in tree: FileDialogTree) async throws {
        if tree.kind == .gtk4 {
            guard let bar = tree.pathBar else { throw outOfReach(shown) }
            let names = bar.folders.map(\.name)
            guard let index = names.indices.first(where: { FileDialogTree.folder(Array(names.prefix($0 + 1)), home: home) == folder }) else { throw outOfReach(shown) }
            try await checkStop()
            _ = try await dialog.press(bar.folders[index])
            _ = try await wait(for: { $0.pathBar?.shown == index }, orElse: outOfReach(shown))
            try await Task.sleep(for: .milliseconds(300))
            return
        }
        var current = shown
        for _ in 0..<60 where current != folder {
            try await checkStop()
            guard let window = await dialog.tree()?.nodes.first else { throw cancelled }
            _ = try await dialog.perform("slot.up", on: window)
            try await Task.sleep(for: .milliseconds(400))
            guard let tree = await dialog.tree(), let next = try await shownFolder(in: tree), next.count < current.count else { throw outOfReach(current) }
            current = next
        }
        guard current == folder else { throw outOfReach(current) }
    }

    /// The dialog with the file at `url` among the items its list has built, scrolled to when it
    /// wasn't yet.
    private func listing(_ url: URL, in tree: FileDialogTree) async throws -> FileDialogTree {
        let name = url.lastPathComponent
        guard let list = tree.fileList else { throw notListed(url) }
        if !tree.items(called: name).isEmpty { return tree }
        let known = await LinuxDesktop.listPositions(of: tree.children(of: list.path).map(\.path), bus: dialog.app.bus, on: dialog.connection)
        guard let count = known.values.first?.count, count > known.count, let bar = scrollBar(of: list, in: tree) else { throw notListed(url) }
        let sawAll = try await ListPager(bus: dialog.app.bus, connection: dialog.connection, count: count).run(bar: bar.path, aborted: aborted) {
            await dialog.rows(of: list, called: name)
        }
        guard sawAll else { throw tooMany(url, of: count) }
        guard let paged = await dialog.tree() else { throw cancelled }
        return paged
    }

    /// The nearest scroll bar beside the list or beside what holds it that can be moved up and down.
    private func scrollBar(of list: FileDialogTree.Node, in tree: FileDialogTree) -> FileDialogTree.Node? {
        var current = list
        for _ in 0..<8 {
            guard let holder = tree.nodes.first(where: { $0.path == current.parent }) else { return nil }
            if let bar = tree.below(holder.path).last(where: { $0.role == 48 }) { return bar }
            current = holder
        }
        return nil
    }

    /// The dialog read again until `isReady` holds, for up to 4 s.
    private func wait(for isReady: (FileDialogTree) -> Bool, orElse error: RPCError) async throws -> FileDialogTree {
        let deadline = Date().addingTimeInterval(4)
        repeat {
            try await checkStop()
            guard let tree = await dialog.tree() else { throw cancelled }
            if isReady(tree) { return tree }
            try await Task.sleep(for: .milliseconds(80))
        } while Date() < deadline
        throw error
    }

    private func waitUntilClosed() async throws -> Bool {
        let deadline = Date().addingTimeInterval(8)
        while await dialog.presence() != .closed {
            guard Date() < deadline else { return false }
            try await checkStop()
            try await Task.sleep(for: .milliseconds(80))
        }
        return true
    }

    private func checkStop() async throws {
        if await aborted() { throw LinuxDesktop.stoppedPartway }
    }

    private var cancelled: RPCError {
        RPCError(code: RPCErrorCode.failed, message: "The file dialog closed before the file was chosen in it, so nothing was chosen; the user or the app may have cancelled it.")
    }

    private func somethingElse(_ url: URL) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog has something else selected than \(url.path), or doesn't say what is, so Open wasn't pressed. The dialog is still open.")
    }

    private func notTaken(_ url: URL) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog doesn't take \(url.lastPathComponent): it shows that it can't be chosen there, or keeps its Open button disabled. The dialog is still open.")
    }

    private var noPathField: RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog didn't take a path through accessibility, so nothing was chosen. The dialog is still open.")
    }

    private func notListed(_ url: URL) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog doesn't list \(url.lastPathComponent) in its folder; it may be hidden or of a type it doesn't take. The dialog is still open.")
    }

    /// The error for a file not yet come to when the time for looking through its folder ran out.
    private func tooMany(_ url: URL, of count: Int) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(url.lastPathComponent) wasn't among the first files of its folder in \(name)'s file dialog, and with \(count) there the rest weren't looked through, so nothing was chosen. The dialog is still open.")
    }

    /// The error for a file in a folder the dialog can't be taken to without a key.
    private func outOfReach(_ shown: String?) -> RPCError {
        let place = shown.map { "It shows \($0)" } ?? "It doesn't say which folder it shows"
        return RPCError(
            code: RPCErrorCode.failed,
            message: "\(name)'s file dialog goes to a path only with the keyboard; through accessibility it can only go to the folder it shows and those above it. \(place), and nothing was chosen. Send key ctrl+l to the dialog, type the path with the real keyboard and send key return."
        )
    }
}

extension LinuxDesktop {
    /// The file or folder `path` names, `~` as the home folder; an error when it isn't a whole path
    /// or there is nothing there.
    static func file(at path: String) throws -> URL {
        let expanded = (path.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "choose-file needs the whole path, starting with / or ~, not “\(path)”.")
        }
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RPCError(code: RPCErrorCode.notFound, message: "There is no file at \(url.path), so nothing was chosen.")
        }
        return url
    }

    /// The home folder of a process, from its environment; the helper's own when it can't be read.
    static func home(of pid: Int32?) -> String {
        pid.flatMap { LinuxProcesses().environment(of: $0)["HOME"] } ?? NSHomeDirectory()
    }

    /// The file dialog `place`'s app has open: one of its own windows, else one a portal shows that
    /// the app asked for.
    /// With a window named that isn't the dialog, `isNamed`, it is that window's only when the app
    /// has no other, since accessibility doesn't say which window a dialog belongs to.
    static func fileDialog(of place: Place, isNamed: Bool) async throws -> FileDialog {
        let dialog = try await anyFileDialog(of: place)
        guard isNamed, dialog.path != place.window.path else { return dialog }
        let dialogs = Set(await FileDialog.dialogs(of: place.app, on: place.connection).map(\.path))
        let others = place.items.filter { item in
            AppWindows.isWindow(item) && item.path != place.window.path && !dialogs.contains(item.path) && !item.name.isEmpty
                && (item.states.contains(.showing) || item.states.contains(.iconified))
        }
        guard others.isEmpty else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(place.ref.name) has a file dialog open and several windows, and on Linux it can't be told which of them it belongs to; run choose-file without naming a window.")
        }
        return dialog
    }

    private static func anyFileDialog(of place: Place) async throws -> FileDialog {
        let own = await FileDialog.dialogs(of: place.app, on: place.connection)
        if let dialog = own.first(where: { $0.path == place.window.path }) ?? own.last { return dialog }
        let none = RPCError(code: RPCErrorCode.failed, message: "\(place.ref.name) has no file dialog open; press the button that opens it first.")
        let backends = await PortalRequests.requesters().filter { $0.value.contains(place.ref.pid) }
        guard !backends.isEmpty else { throw none }
        let apps = try await ATSPI.apps(on: place.connection)
        var shown: [FileDialog] = []
        for app in apps where app.pid.map({ backends[$0] != nil }) == true { shown += await FileDialog.dialogs(of: app, on: place.connection) }
        guard backends.values.allSatisfy({ $0.count == 1 }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Several apps have a file dialog open with the desktop's portal, so it can't be told which is \(place.ref.name)'s; answer or cancel the others first.")
        }
        guard let dialog = shown.last else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(place.ref.name) asked the desktop's portal for something, but no file dialog of it shows through accessibility; look at the screen.")
        }
        return dialog
    }

    /// Chooses a file in the app's open file dialog and says what the window made of it.
    static func chooseFile(_ params: ActMethod.Params, context: ActionContext) async throws -> ActionResult {
        let url = try file(at: try ActionService.required(params.value, "choose-file needs the path of a file"))
        let (target, dialog) = try await lookingAgain(in: params.target, context: context) {
            await portalDialogs(for: params.target)
        } _: {
            let target = try await place(params.target)
            try OwnUI.refuse(target)
            return (target, try await fileDialog(of: target, isNamed: params.target.window != nil))
        }
        guard let tree = await dialog.tree(), !tree.isSave else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(target.ref.name)'s dialog is for saving, and choose-file only answers one that opens files; set its name field and press Save.")
        }
        let isOwn = dialog.app.bus == target.app.bus
        let shown = isOwn && dialog.path == target.window.path ? await owner(of: dialog, app: target) : target
        try await claim(shown ?? target, context: context)
        try await context.ask(before: AskedStep(.other("Choose “\(url.path)” in \(target.ref.name)?"), in: target))
        var before: RawNode?
        if let shown { before = try await self.tree(of: shown, limit: 4000) }
        beginWait(context.early?.wait, in: shown ?? target)
        let answer = FileDialogAnswer(dialog: dialog, name: target.ref.name, home: home(of: dialog.app.pid), aborted: context.shouldAbort)
        try await answer.choose(url)
        var result = ActionResult(
            app: target.ref, window: (shown ?? target).info, element: nil,
            performed: "chose \(url.path) in \(target.ref.name)'s file dialog, which closed", via: "at-spi", notices: target.notices
        )
        judge(&result, step: .element(.chooseFile), compared: false, outcome: .took)
        if let before, let shown {
            await settle(&result, before: before, place: shown, changes: nil, context: context, early: context.early, patient: true)
            judge(&result, step: .element(.chooseFile), compared: true, outcome: .took)
        }
        return result
    }

    /// The file dialogs portals show now for the app `target` names, as text.
    static func portalDialogs(for target: Target) async -> [String] {
        guard let place = try? await place(target, isTelling: false), let apps = try? await ATSPI.apps(on: place.connection) else { return [] }
        let backends = Set(await PortalRequests.requesters().filter { $0.value.contains(place.ref.pid) }.keys)
        var found: [String] = []
        for backend in apps where backend.pid.map(backends.contains) == true {
            found += await FileDialog.dialogs(of: backend, on: place.connection).map { "dialog \($0.app.bus)\($0.path)" }
        }
        return found
    }

    /// The app's window to look at once a dialog of its own closes: the first other one that shows.
    static func owner(of dialog: FileDialog, app: Place) async -> Place? {
        let others = app.items.filter { AppWindows.isWindow($0) && $0.path != dialog.path && $0.states.contains(.showing) && !$0.name.isEmpty }
        guard let window = others.first else { return nil }
        var owner = app
        owner.window = window
        owner.placed = await Compositors.placed(pid: app.app.pid, title: window.name)
        let box = await box(of: window.path, bus: app.app.bus, on: app.connection)
        owner.info = info(window, app: app.app, box: box, placed: owner.placed)
        owner.places = await places(in: window, box: box, placed: owner.placed, items: app.items, bus: app.app.bus, on: app.connection)
        return owner
    }
}
