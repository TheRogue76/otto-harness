#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// A pop-up button, menu button, combo box or a web page's own version of one, opened, read and
/// pressed through AT-SPI.
actor DesktopOptions: OptionControl {
    private let element: LinuxDesktop.Element
    /// What a press goes to: the control, or the toggle inside it.
    private let pressed: LinuxDesktop.Element
    private let window: String
    private let role: String
    private let title: String?
    private let aborted: @Sendable () async -> Bool
    /// The open lists there were before the control was pressed; nil until then.
    private var known: Set<String>?
    /// The options of a web page's control that were selected when it was first read.
    private var selectedBefore: Set<String>?
    /// The labels of the options the control lists while it is closed.
    private var own: [String] = []
    /// The list the control opened, once found.
    private var list: String?

    /// `role` and `title` are the control's as its node has them, and `window` its window's path.
    init(
        _ element: LinuxDesktop.Element, pressed: LinuxDesktop.Element, role: String, title: String?, window: String,
        aborted: @escaping @Sendable () async -> Bool
    ) {
        (self.element, self.pressed, self.role, self.title) = (element, pressed, role, title)
        (self.window, self.aborted) = (window, aborted)
    }

    private var isMenuButton: Bool { role == "AXMenuButton" || role == "AXButton" }

    /// The app's items, or only the control's own, asked for one by one, when it holds the toggle
    /// that opens it, as GTK 4's do: GTK's cache lags behind a list as it scrolls.
    private func lists() async -> OptionLists {
        if pressed.item.path != element.item.path,
           let own = try? await ATSPI.walk(element.bus, on: element.connection, from: element.item.path, limit: 4000) {
            return OptionLists(own)
        }
        return OptionLists((try? await ATSPI.items(of: element.bus, on: element.connection)) ?? [])
    }

    /// In a web page the control is called after its label, and the option selected in the list
    /// inside it or its text says what is chosen; when Chrome says that of several, the one that
    /// came to be selected does. Elsewhere a text field or toggle inside it holds
    /// that, or else its name does.
    func chosen() async -> String? {
        guard !isMenuButton else { return nil }
        let lists = await lists()
        guard let control = lists.item(element.item.path) else { return nil }
        let inside = lists.below(control.path, limit: 400)
        if lists.isInPage(control.path) {
            let selected = inside.filter { OptionLists.optionRoles.contains($0.role) && $0.states.contains(.selected) }
            if selectedBefore == nil { selectedBefore = Set(selected.map(\.path)) }
            if selected.count > 1 {
                let new = selected.filter { selectedBefore?.contains($0.path) == false }
                return new.count == 1 ? lists.label(of: new[0]) : nil
            }
            if let only = selected.first { return lists.label(of: only) }
            return await text(of: control).flatMap(ATSPITree.ownText)
        }
        if let entry = inside.first(where: { $0.interfaces.contains(LinuxDesktop.Element.editableText) && $0.states.contains(.showing) }) {
            return await text(of: entry)
        }
        if let toggle = Self.toggle(in: lists, of: control.path) {
            let shown = lists.below(toggle.path, limit: 60).filter { ATSPIRoles.textual.contains($0.role) && $0.states.contains(.showing) }
            return shown.isEmpty ? nil : shown.map(\.name).filter { !$0.isEmpty }.joined(separator: " ")
        }
        return control.role == ATSPIRoles.comboBox && !control.name.isEmpty ? control.name : await text(of: control)
    }

    private func text(of item: ATSPIItem) async -> String? {
        guard item.interfaces.contains(LinuxDesktop.Element.text) else { return nil }
        return try? await element.connection.call(
            element.bus, item.path, LinuxDesktop.Element.text, "GetText", [.int32(0), .int32(-1)], timeout: ATSPI.timeout
        ).first?.string
    }

    func isNamed(after label: String) async -> Bool {
        let name = (try? await element.property(ATSPI.accessible, "Name"))?.string ?? ""
        return OptionChooser.showsChoice(label, before: title, now: name)
    }

    func closedOptions() async -> [ControlOption]? {
        let lists = await lists()
        let options = await options(lists.closedOptions(of: element.item.path), in: lists)
        own = options.map(\.label)
        return options.isEmpty ? nil : options
    }

    func openOptions() async -> [ControlOption]? {
        let lists = await lists()
        let open = list.flatMap { lists.isShown($0) ? lists.item($0) : nil }
        let own = await openList(in: lists)
        guard let found = own ?? (known == nil ? open : nil) else { return nil }
        list = found.path
        return await options(lists.options(in: found.path), in: lists)
    }

    /// The open list that is the control's, if any. GTK 4 goes on saying that the list of a closed
    /// one shows, so there its toggle decides. One that isn't in the control or linked to it has to
    /// be new since the press, and a copy of the options the control has inside it; without those,
    /// the one that has the keyboard focus, or the nearest beside the control.
    private func openList(in lists: OptionLists) async -> ATSPIItem? {
        if let toggle = Self.toggle(in: lists, of: element.item.path), !toggle.states.contains(.pressed) { return nil }
        if let own = lists.ownList(of: element.item.path, linked: await linked(in: lists)) { return own }
        guard let known else { return nil }
        let new = lists.shown.filter { !known.contains($0.path) }
        if !own.isEmpty { return await copy(among: new, in: lists) }
        if let focused = new.first(where: { lists.hasFocus($0.path) }) { return focused }
        guard let control = await frame(of: element.item.path) else { return nil }
        var frames: [CGRect?] = []
        for list in new { frames.append(await frame(of: list.path)) }
        return OptionLists.nearest(to: control, among: frames).map { new[$0] }
    }

    /// The one of `candidates` with the options the control has inside it, as a browser shows them
    /// apart from the page.
    private func copy(among candidates: [ATSPIItem], in lists: OptionLists) async -> ATSPIItem? {
        for list in candidates where OptionLists.isCopy(await options(lists.options(in: list.path), in: lists).map(\.label), of: own) { return list }
        return nil
    }

    func isOtherMenuOpen() async -> Bool {
        guard let items = try? await ATSPI.items(of: element.bus, on: element.connection) else { return false }
        let lists = OptionLists(items)
        let mine = await openList(in: lists)
        let others = lists.openMenus.filter { $0.path != mine?.path }
        guard !others.isEmpty else { return false }
        let copy = own.isEmpty ? nil : await copy(among: others, in: lists)
        list = copy?.path ?? list
        return others.contains { $0.path != copy?.path }
    }

    /// The elements the control, or the toggle inside it, says it controls.
    private func linked(in lists: OptionLists) async -> [String] {
        var found: [String] = []
        for path in [element.item.path, Self.toggle(in: lists, of: element.item.path)?.path].compactMap(\.self) {
            let reply = try? await element.connection.call(element.bus, path, ATSPI.accessible, "GetRelationSet", timeout: ATSPI.timeout)
            for relation in reply?.first?.elements ?? [] {
                guard let fields = relation.fields, fields.count == 2, fields[0].int == 3 else { continue }
                found += (fields[1].elements ?? []).compactMap { $0.fields?.last?.string }
            }
        }
        return found
    }

    /// The toggle GTK 4 keeps inside its drop-downs and menu buttons, which opens them.
    private static func toggle(in lists: OptionLists, of path: String) -> ATSPIItem? {
        lists.below(path, limit: 60) { OptionLists.listRoles.contains($0.role) }.first { $0.role == 62 }
    }

    private func frame(of path: String) async -> CGRect? {
        let reply = try? await element.connection.call(
            element.bus, path, LinuxDesktop.Element.component, "GetExtents", [.uint32(1)], timeout: ATSPI.timeout
        )
        guard let box = reply?.first?.fields?.compactMap(\.int), box.count == 4 else { return nil }
        return CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
    }

    /// `items` as options, without the ones that have no text; those that have neither a name nor a
    /// text in them are asked what labels them.
    private func options(_ items: [ATSPIItem], in lists: OptionLists) async -> [ControlOption] {
        let unnamed = items.filter { lists.label(of: $0) == nil }
        let extras = unnamed.isEmpty ? [:] : await ATSPITree.fetchExtras(unnamed, bus: element.bus, on: element.connection)
        let positions = await positions(of: items)
        return items.compactMap { item in
            guard let label = lists.label(of: item) ?? extras[item.path]?.label.flatMap(OptionLists.label) else { return nil }
            return ControlOption(
                label: label, isEnabled: item.states.contains(.sensitive) || item.states.contains(.enabled), path: item.path,
                position: positions[item.path]?.position
            )
        }
    }

    /// Where the items of a GTK list are in it, and how long it is.
    private func positions(of items: [ATSPIItem]) async -> [String: (position: Int, count: Int)] {
        guard items.first?.role == 32 else { return [:] }
        return await LinuxDesktop.listPositions(of: items.map(\.path), bus: element.bus, on: element.connection)
    }

    func options(seeking wanted: String, after shown: [ControlOption]) async throws -> [ControlOption] {
        guard OptionChoice.find(wanted, in: shown.map(\.label)) == .none, let list, let first = shown.first(where: { $0.position != nil }) else { return shown }
        let count = await LinuxDesktop.listPositions(of: [first.path], bus: element.bus, on: element.connection)[first.path]?.count ?? 0
        guard count > shown.count else { return shown }
        let pager = ListPager(bus: element.bus, connection: element.connection, count: count)
        guard let bar = await lists().below(element.item.path, limit: 4000).first(where: { $0.role == 48 && $0.interfaces.contains(LinuxDesktop.Element.value) }) else {
            return shown
        }
        var byPosition = Dictionary(shown.compactMap { option in option.position.map { ($0, option) } }, uniquingKeysWith: { first, _ in first })
        let sawAll = try await pager.run(bar: bar.path, aborted: aborted) {
            let lists = await lists()
            let options = await options(lists.options(in: list), in: lists)
            for option in options { if let position = option.position { byPosition[position] = option } }
            return (options.compactMap(\.position).sorted(), options.contains { OptionChoice.find(wanted, in: [$0.label]) != .none })
        }
        guard sawAll else {
            throw RPCError(code: RPCErrorCode.failed, message: "“\(wanted)” wasn't among the first of its \(count) options, and the rest weren't looked through, so nothing was chosen.")
        }
        return byPosition.sorted { $0.key < $1.key }.map(\.value)
    }

    func isOpen() async -> Bool {
        let lists = await lists()
        guard let control = lists.item(element.item.path) else { return false }
        if control.states.contains(.expanded) { return true }
        if let toggle = Self.toggle(in: lists, of: control.path) { return toggle.states.contains(.pressed) }
        if let list { return lists.isShown(list) }
        return await openList(in: lists) != nil
    }

    func open() async throws {
        if known == nil { known = Set(await lists().shown.map(\.path)) }
        try await LinuxDesktop.pacedPress(pressed)
    }

    func close() async {
        guard await isOpen() else { return }
        try? await LinuxDesktop.pacedPress(pressed)
    }

    /// Qt's items only become the selected one of the list when they are pressed, which leaves the
    /// control as it was, so those are refused.
    func press(_ option: ControlOption) async throws {
        let toolkit = try? await element.connection.property(element.bus, ATSPI.root, "org.a11y.atspi.Application", "ToolkitName", timeout: ATSPI.timeout)
        guard toolkit?.string != "Qt" else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(element.name) is one of Qt's, which takes a choice only from the mouse or keyboard; focus it and send key down or key up, or click it and the option."
            )
        }
        let lists = await lists()
        guard let item = lists.item(option.path) else {
            throw RPCError(code: RPCErrorCode.failed, message: "What \(element.name) opened changed before the option could be pressed; try again.")
        }
        let target = LinuxDesktop.Element(
            bus: element.bus, item: item, connection: element.connection, name: "“\(SetValue.shortened(option.label))” in \(element.name)"
        )
        let names = item.interfaces.contains(LinuxDesktop.Element.action)
            ? await ATSPITree.actionNames(of: item.path, bus: element.bus, on: element.connection) : []
        if ATSPIRoles.actionIndex("AXPress", in: names) != nil { return try await target.doAction("AXPress") }
        try await activate(option, item: item, in: lists)
    }

    /// Chooses an item of a GTK 4 list, which has no action of its own: it is selected by its
    /// position, then the popover is asked for what Return does, which takes the selected one.
    private func activate(_ option: ControlOption, item: ATSPIItem, in lists: OptionLists) async throws {
        let refused = RPCError(code: RPCErrorCode.failed, message: "\(element.name)'s options can't be pressed through accessibility; click it and the option.")
        guard let list, let holder = lists.selectionList(in: list), let index = lists.children(of: holder.path).firstIndex(where: { $0.path == item.path }),
              try await LinuxDesktop.select(item.path, at: index, in: holder.path, of: element) == .selected else { throw refused }
        var current = lists.item(holder.path)
        while let popover = current, popover.path != element.item.path {
            let names = await ATSPITree.actionNames(of: popover.path, bus: element.bus, on: element.connection)
            if let index = names.firstIndex(of: "default.activate") {
                _ = try await element.connection.call(
                    element.bus, popover.path, LinuxDesktop.Element.action, "DoAction", [.int32(Int32(index))], timeout: ATSPI.timeout
                )
                return
            }
            current = lists.item(popover.parent)
        }
        throw refused
    }

    func openingAdvice() async -> String {
        guard await element.states()?.contains(.expanded) != true else { return "" }
        let states = try? await element.connection.call(
            element.bus, window, ATSPI.accessible, "GetState", timeout: ATSPI.timeout
        ).first?.elements
        guard let states, !ATSPIStates(words: states.compactMap(\.int)).contains(.active) else { return "" }
        return " Its window isn't in front, and some apps, Firefox among them, open their pop-ups only there: bring it forward with window activate and try again."
    }
}

extension OptionLists {
    /// The list with the `Selection` interface at `path` or below it.
    func selectionList(in path: String) -> ATSPIItem? {
        ([item(path)].compactMap(\.self) + below(path, limit: 200)).first {
            Self.listRoles.contains($0.role) && $0.interfaces.contains(LinuxDesktop.Element.selection)
        }
    }
}

extension LinuxDesktop {
    /// Where the elements at `paths` are in their list, counted from 0, and how long it is, for
    /// those that say.
    static func listPositions(of paths: [String], bus: String, on connection: DBusConnection) async -> [String: (position: Int, count: Int)] {
        await withTaskGroup(of: (String, (Int, Int)?).self) { group in
            for path in paths {
                group.addTask {
                    let reply = try? await connection.call(bus, path, ATSPI.accessible, "GetAttributes", timeout: ATSPI.timeout)
                    let attributes = reply?.first?.dictionary ?? [:]
                    guard let place = attributes["posinset"]?.string.flatMap(Int.init), place > 0 else { return (path, nil) }
                    return (path, (place - 1, attributes["setsize"]?.string.flatMap(Int.init) ?? 0))
                }
            }
            var found: [String: (position: Int, count: Int)] = [:]
            for await (path, place) in group { found[path] = place }
            return found
        }
    }
}

/// Goes through a GTK 4 list that has built only the items around the ones it shows, by setting
/// its scroll bar.
struct ListPager {
    var bus: String
    var connection: DBusConnection
    /// How many items the list has.
    var count: Int
    /// When to stop short of the end.
    var limit = Duration.seconds(12)

    /// Scrolls from the top a page at a time until `read` says twice in a row that it found what it
    /// looks for at the same place, or the last item was seen. `read` gives the positions of the
    /// items there are now, and is called again while they are those of the page before. False when
    /// the time ran out with items still unseen.
    func run(
        bar: String, isolation: isolated (any Actor)? = #isolation, aborted: () async -> Bool,
        read: () async throws -> (positions: [Int], found: Bool)
    ) async throws -> Bool {
        let started = ContinuousClock.now
        func value(_ name: String) async -> Double? {
            (try? await connection.property(bus, bar, LinuxDesktop.Element.value, name, timeout: ATSPI.timeout))?.double
        }
        guard let top = await value("MinimumValue"), let bottom = await value("MaximumValue"), bottom > top else { return true }
        var next = top
        var seen: (positions: [Int], found: Bool) = ([], false)
        while ContinuousClock.now - started < limit {
            if await aborted() { throw LinuxDesktop.stoppedPartway }
            _ = try await connection.call(
                bus, bar, "org.freedesktop.DBus.Properties", "Set",
                [.string(LinuxDesktop.Element.value), .string("CurrentValue"), .variant(.double(next))], timeout: ATSPI.timeout
            )
            var page = seen
            for _ in 0..<12 where page.positions == seen.positions {
                try await Task.sleep(for: .milliseconds(20))
                page = try await read()
            }
            if page.found {
                try await Task.sleep(for: .milliseconds(80))
                let again = try await read()
                if again.found, again.positions == page.positions { return true }
                page = again
            }
            seen = page
            guard let first = page.positions.min(), let last = page.positions.max(), last < count - 1 else { return true }
            next = Self.next(after: next, first: first, last: last, count: count, top: top, bottom: bottom)
        }
        return false
    }

    /// Where to scroll to from `value` to show the items after `last`, when those from `first` are
    /// there now. It goes on by a little less than what is there, so that none is passed over.
    static func next(after value: Double, first: Int, last: Int, count: Int, top: Double, bottom: Double) -> Double {
        let perItem = (bottom - top) / Double(max(count - max(last - first, 1), 1))
        let goal = top + Double(max(last - 2, first)) * perItem
        return min(max(goal, value + perItem), bottom)
    }
}
