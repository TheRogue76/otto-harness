#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus

/// What identifies an element on the accessibility bus: its app's bus name and its object path.
struct ATSPIKey: Hashable, Sendable {
    var bus: String
    var path: String
}

/// AT-SPI roles in the AX vocabulary the rest of the harness speaks.
enum ATSPIRoles {
    /// The AX role and subrole for an AT-SPI role number and states.
    static func ax(_ role: UInt32, states: ATSPIStates) -> (role: String, subrole: String?)? {
        switch role {
        case 43: return ("AXButton", nil)
        case 129: return ("AXMenuButton", nil)
        case 62: return ("AXCheckBox", "AXToggle")
        case 7: return ("AXCheckBox", nil)
        case 130: return ("AXCheckBox", "AXSwitch")
        case 44: return ("AXRadioButton", nil)
        case 40: return ("AXTextField", "AXSecureTextField")
        case 79: return ("AXTextField", nil)
        case 76: return ("AXComboBox", nil)
        case 61:
            if states.contains(.editable) {
                return states.contains(.multiLine) ? ("AXTextArea", nil) : ("AXTextField", nil)
            }
            return ("AXStaticText", nil)
        case 60: return ("AXTextArea", nil)
        case 29, 116, 81, 73, 122, 123: return ("AXStaticText", nil)
        case 83: return ("AXHeading", nil)
        case 88: return ("AXLink", nil)
        case 51: return ("AXSlider", nil)
        case 52: return ("AXIncrementor", nil)
        case 48: return ("AXScrollBar", nil)
        case 42: return ("AXProgressIndicator", nil)
        case 103, 114: return ("AXLevelIndicator", nil)
        case 11: return states.contains(.editable) ? ("AXComboBox", nil) : ("AXPopUpButton", nil)
        case 31, 98, 121: return ("AXList", nil)
        case 32, 90: return ("AXRow", nil)
        case 91: return ("AXRow", "AXOutlineRow")
        case 55, 92: return ("AXTable", nil)
        case 56: return ("AXCell", nil)
        case 10, 57, 47, 58: return ("AXCell", "AXColumnHeader")
        case 65, 66: return ("AXOutline", nil)
        case 34: return ("AXMenuBar", nil)
        case 33, 41: return ("AXMenu", nil)
        case 35, 8, 45, 59: return ("AXMenuItem", nil)
        case 38: return ("AXTabGroup", nil)
        case 37: return ("AXRadioButton", "AXTabButton")
        case 63: return ("AXToolbar", nil)
        case 27, 26, 13: return ("AXImage", nil)
        case 23, 69, 14: return ("AXWindow", "AXStandardWindow")
        case 16, 2, 19, 22, 9, 36: return ("AXWindow", "AXDialog")
        case 49: return ("AXScrollArea", nil)
        case 53: return ("AXSplitGroup", nil)
        case 95, 25: return ("AXWebArea", nil)
        case 109: return ("AXGroup", "AXDocumentArticle")
        case 64: return ("AXHelpTag", nil)
        case 12: return ("AXDateField", nil)
        case 75: return ("AXApplication", nil)
        case 50: return nil
        default: return ("AXGroup", nil)
        }
    }

    /// Windows and containers, whose actions are only GTK's action groups (`win.close`), which
    /// can be slow to list while a popover animates, so they aren't asked for.
    static let containers: Set<UInt32> = [2, 9, 14, 16, 19, 20, 22, 23, 24, 30, 36, 39, 46, 49, 53, 68, 69, 75, 85, 99]

    /// The role of a password field.
    static let password: UInt32 = 40
    /// The role of a tab.
    static let tab: UInt32 = 37
    /// The roles of a slider and a spin button.
    static let numeric: Set<UInt32> = [51, spinButton]
    static let spinButton: UInt32 = 52
    /// The role of a pop-up button or combo box.
    static let comboBox: UInt32 = 11
    /// Roles whose checked state is their value.
    static let checkable: Set<UInt32> = [7, 8, 44, 45, 62, 130, 37]
    /// Roles whose text is their value rather than their name.
    static let textual: Set<UInt32> = [29, 116, 81, 73, 122, 123, 61, 79, 40, 60, 76]
    /// Roles named by their text when they have no name of their own.
    static let editable: Set<UInt32> = [61, 79, 40, 60, 76]

    /// An element's AT-SPI action names in the AX vocabulary, once each. GTK's action-group names,
    /// like `win.close`, belong to the window or app rather than the element, so they're left out,
    /// and so are the ones browsers give elements that do nothing of their own.
    static func actions(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.filter { isNamed($0) && !$0.contains(".") && !idle.contains($0.lowercased()) }.map(action)
            .filter { seen.insert($0).inserted }
    }

    /// Actions that only pass a click on or take the focus: Chrome's and Firefox's names for a click
    /// on something that isn't a control, and Qt's for focusing.
    static let idle: Set<String> = ["dodefault", "clickancestor", "click ancestor", "setfocus"]

    /// Whether an action name in a `GetActions` reply says anything: Chrome leaves them all empty,
    /// and Firefox gives the key bindings, `;;` or `A;`, in their place.
    static func isNamed(_ name: String) -> Bool {
        !name.contains(";") && name.contains { !$0.isWhitespace }
    }

    /// The position of the action that does `wanted`. For a press it is one that means a press, or
    /// else the first that isn't known to do something else, as a click passed on to an ancestor is.
    static func actionIndex(_ wanted: String, in names: [String]) -> Int? {
        let own = names.indices.filter { isNamed(names[$0]) && !names[$0].contains(".") }
        if let index = own.first(where: { action(names[$0]) == wanted }) { return index }
        guard wanted == "AXPress" else { return nil }
        return own.first { names[$0].lowercased() != "setfocus" && !["AXShowMenu", "AXIncrement", "AXDecrement"].contains(action(names[$0])) }
    }

    /// An AT-SPI action name in the AX vocabulary.
    static func action(_ name: String) -> String {
        switch name.lowercased() {
        case "click", "press", "activate", "toggle", "jump", "switch", "open", "close", "select", "check", "uncheck", "cycle", "dodefault": "AXPress"
        case "showmenu", "show menu", "menu", "showcontextmenu", "show context menu", "context menu": "AXShowMenu"
        case "increment", "increase": "AXIncrement"
        case "decrement", "decrease": "AXDecrement"
        case "expand or contract", "expand", "collapse": "AXPress"
        default: name
        }
    }
}

/// An app's accessibility tree as raw nodes.
enum ATSPITree {
    struct Extras: Sendable {
        var frame: CGRect?
        var actions: [String] = []
        var value: Double?
        var text: String?
        /// The text of an element that has no other way to say it.
        var held: String?
        var identifier: String?
        /// The text of the element that labels this one, from its "labelled by" relation.
        var label: String?
    }

    /// The raw tree below `start`, with frames put in its window as `places` says, up to `limit`
    /// elements; with `outOfView` also what is scrolled out of view.
    static func read(
        _ items: [ATSPIItem], bus: String, from start: String, places: WindowPlaces, on connection: DBusConnection, limit: Int,
        outOfView: Bool = false
    ) async -> (root: RawNode, count: Int)? {
        var chosen = select(items, from: start, limit: limit, outOfView: outOfView)
        guard !chosen.isEmpty else { return nil }
        let extras = await fetchExtras(
            chosen, texts: holdingText(chosen, in: items), places: places, apart: places.apart(chosen.map(\.path), in: items), bus: bus, on: connection
        )
        let unplaced = outOfView ? Set(chosen.filter { $0.path != start && !hasPlace($0, frame: extras[$0.path]?.frame) }.map(\.path)) : []
        chosen.removeAll { unplaced.contains($0.path) }
        guard let root = assemble(items, chosen: chosen, bus: bus, from: start, extras: extras, outOfView: outOfView, unplaced: unplaced) else { return nil }
        return (root, chosen.count)
    }

    /// The elements below `start` that are showing, breadth first, up to `limit`; with `outOfView`
    /// then also those scrolled out of view, as far as the limit allows.
    static func select(_ items: [ATSPIItem], from start: String, limit: Int, outOfView: Bool = false) -> [ATSPIItem] {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let children = ATSPI.children(of: items)
        let showingKnown = items.contains { $0.states.contains(.showing) }
        var chosen: [ATSPIItem] = []
        var later: [(path: String, below: Surroundings)] = []
        var queue = [(path: start, below: Surroundings(above: start, in: byPath))][...]
        while let (path, below) = queue.popFirst(), chosen.count < limit {
            guard let item = byPath[path] else { continue }
            if path != start, showingKnown, !item.states.contains(.showing) {
                if outOfView, below.holdsOutOfView(item) { later.append((path, below)) }
                continue
            }
            chosen.append(item)
            queue.append(contentsOf: (children[path] ?? []).map { ($0, below.entering(item)) })
        }
        var rest = later[...]
        while let (path, below) = rest.popFirst(), chosen.count < limit {
            guard let item = byPath[path], below.holdsOutOfView(item) else { continue }
            chosen.append(item)
            rest.append(contentsOf: (children[path] ?? []).map { ($0, below.entering(item)) })
        }
        return chosen
    }

    /// What the elements around one say about its being out of view: a web page marks what is
    /// scrolled away as visible but not showing, and a list that manages its rows, as Qt's do,
    /// keeps the ones out of view without either state.
    struct Surroundings: Equatable {
        var isInPage = false
        var isInManagedList = false

        /// Those of an element right below the ones above `path`.
        init(above path: String, in items: [String: ATSPIItem]) {
            var current = items[path]
            for _ in 0..<500 {
                guard let parent = current.flatMap({ items[$0.parent] }) else { return }
                let outer = Surroundings(isInPage: false, isInManagedList: false).entering(parent)
                if current?.path == path { isInManagedList = outer.isInManagedList }
                isInPage = isInPage || outer.isInPage
                current = parent
            }
        }

        init(isInPage: Bool, isInManagedList: Bool) {
            self.isInPage = isInPage
            self.isInManagedList = isInManagedList
        }

        /// Those of the children of `item`.
        func entering(_ item: ATSPIItem) -> Surroundings {
            Surroundings(
                isInPage: isInPage || ATSPIRoles.ax(item.role, states: item.states)?.role == "AXWebArea",
                isInManagedList: item.states.contains(.managesDescendants) || (isInManagedList && !item.states.contains(.showing))
            )
        }

        /// Whether `item`, which isn't showing, is only scrolled out of view, not hidden.
        func holdsOutOfView(_ item: ATSPIItem) -> Bool {
            isInPage ? item.states.contains(.visible) : isInManagedList
        }
    }

    /// Whether the app says where an element is, or it is showing. GTK 3 gives the lowest number
    /// there is for the rows it doesn't show, filtered ones among them, and Qt no size for a row
    /// that is hidden.
    static func hasPlace(_ item: ATSPIItem, frame: CGRect?) -> Bool {
        if item.states.contains(.showing) { return true }
        guard let frame else { return item.states.contains(.visible) }
        guard frame.minX > CGFloat(Int32.min), frame.minY > CGFloat(Int32.min) else { return false }
        return item.states.contains(.visible) || !frame.isEmpty
    }

    /// AT-SPI roles of the items of lists, tables and trees.
    static let rowRoles: Set<UInt32> = [32, 56, 90, 91]

    /// The raw tree of the chosen elements, counting the children left out as unread, and the rows
    /// among those that are out of view; with `outOfView` the ones out of view count as unread too,
    /// but for those `unplaced`.
    static func assemble(
        _ items: [ATSPIItem], chosen: [ATSPIItem], bus: String, from start: String, extras: [String: Extras],
        outOfView: Bool = false, unplaced: Set<String> = []
    ) -> RawNode? {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let children = ATSPI.children(of: items)
        let showingKnown = items.contains { $0.states.contains(.showing) }
        let kept = Set(chosen.map(\.path))
        func build(_ item: ATSPIItem, _ around: Surroundings) -> RawNode? {
            let childPaths = children[item.path] ?? []
            let readChildren = childPaths.filter(kept.contains)
            let below = around.entering(item)
            let built = readChildren.compactMap { byPath[$0] }.compactMap { build($0, below) }
            guard var node = makeNode(item, bus: bus, extras: extras[item.path] ?? Extras()) else {
                return built.count == 1 ? built[0] : nil
            }
            node.children = ["AXTable", "AXOutline"].contains(node.role) ? withoutHeaderRows(built) : built
            let hidden = showingKnown ? childPaths.compactMap { byPath[$0] }.filter { !$0.states.contains(.showing) && !kept.contains($0.path) } : []
            let scrolledAway = hidden.filter(below.holdsOutOfView)
            let missed = outOfView ? scrolledAway.filter { !unplaced.contains($0.path) }.count : 0
            node.unread = max(0, item.childCount - readChildren.count - hidden.count + missed)
            node.rowsOutOfView = scrolledAway.filter { rowRoles.contains($0.role) }.count
            if node.title == nil, labeledByText.contains(node.role) {
                node.title = extras[item.path]?.label ?? text(below: node)
            }
            if node.role == "AXPopUpButton", let chosen = chosenOption(below: item.path, byPath: byPath, children: children), chosen != node.title {
                node.value = chosen
            }
            return node
        }
        return byPath[start].flatMap { build($0, Surroundings(above: start, in: byPath)) }
    }

    /// The children of a table with the row of headers beside its list of rows, as GTK 4's column
    /// views have, made a group, since it's no row of the table's.
    static func withoutHeaderRows(_ children: [RawNode]) -> [RawNode] {
        guard children.contains(where: { $0.role == "AXList" }) else { return children }
        return children.map { child in
            var child = child
            if child.role == "AXRow" { child.role = "AXGroup" }
            return child
        }
    }

    /// AT-SPI roles whose relations are read when they have no name.
    static let unnamedRoles: Set<UInt32> = [7, 8, 32, 35, 37, 43, 44, 45, 62, 91, 129, 130]

    /// The first element a relation set says labels this one (relation type 2, "labelled by").
    static func labelledBy(in relations: DBusValue?) -> String? {
        for relation in relations?.elements ?? [] {
            guard let fields = relation.fields, fields.count == 2, fields[0].int == 2 else { continue }
            if let path = fields[1].elements?.first?.fields?.last?.string { return path }
        }
        return nil
    }

    /// Roles that take their name from the text inside them when they have none, as GTK 4's menu
    /// items do.
    static let labeledByText: Set<String> = ["AXMenuItem", "AXButton", "AXCheckBox", "AXRadioButton", "AXMenuButton", "AXRow"]

    /// The name of the one item that is selected in the menu or list inside a pop-up button, as
    /// browsers have a `<select>`'s while it is closed; nil when several say they are, as in Chrome
    /// after a choice in another group of the options.
    static func chosenOption(below path: String, byPath: [String: ATSPIItem], children: [String: [String]]) -> String? {
        var selected: [String] = []
        var queue = (children[path] ?? [])[...]
        var looked = 0
        while let path = queue.popFirst(), looked < 1000 {
            looked += 1
            guard let item = byPath[path] else { continue }
            if OptionLists.optionRoles.contains(item.role) {
                if item.states.contains(.selected) { selected.append(item.name) }
            } else {
                queue += children[path] ?? []
            }
        }
        return selected.count == 1 && !selected[0].isEmpty ? selected[0] : nil
    }

    /// The text of the static texts inside a node, in order, or nil when there's none.
    static func text(below node: RawNode) -> String? {
        var parts: [String] = []
        func visit(_ child: RawNode, depth: Int) {
            guard depth < 4 else { return }
            if child.role == "AXStaticText", let value = child.value ?? child.title, !value.isEmpty, !parts.contains(value) { parts.append(value) }
            child.children.forEach { visit($0, depth: depth + 1) }
        }
        node.children.forEach { visit($0, depth: 0) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// The value of an element with a checked state: `1` when it's on, for a tab when it's the
    /// selected one, `2` in the third state some have, else `0`.
    static func checkedValue(_ states: ATSPIStates, role: UInt32 = 7) -> String {
        if states.contains(.indeterminate) { return "2" }
        if role == ATSPIRoles.tab, states.contains(.selected) { return "1" }
        return states.contains(.checked) || states.contains(.pressed) ? "1" : "0"
    }

    /// The text of an element without the marks that stand for the elements inside it; nil when
    /// nothing else is in it.
    static func ownText(_ text: String) -> String? {
        let own = text.replacingOccurrences(of: "\u{fffc}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? nil : own
    }

    /// The number an element holds, as its text writes it when that is a number: a web number field
    /// may show `0.80`.
    static func shownNumber(_ number: Double, text: String?) -> String {
        guard let text = text?.trimmingCharacters(in: .whitespaces), ControlValue.shownNumber(text) != nil, !text.hasSuffix("%") else { return decimal(number) }
        return text
    }

    /// A number as elements' values show it: a whole one that fits in 64 bits without a fraction,
    /// one of single precision with no more digits than that has, since Chrome gives 0.8 as
    /// 0.800000011920929, and any other as someone would write it.
    static func decimal(_ number: Double) -> String {
        if let whole = Int64(exactly: number) { return String(whole) }
        let single = Float(number)
        return Double(single) == number ? String(single) : number.plain
    }

    /// The paths of the elements whose text only their Text interface has: ones of no particular
    /// role, without a name or children, as Firefox gives the text right inside an article or a
    /// div. An element inside a password field is never one.
    static func holdingText(_ chosen: [ATSPIItem], in items: [ATSPIItem]) -> Set<String> {
        let candidates = chosen.filter {
            $0.name.isEmpty && $0.childCount == 0 && ($0.children ?? []).isEmpty && $0.interfaces.contains("org.a11y.atspi.Text")
                && !ATSPIRoles.editable.contains($0.role) && !ATSPIRoles.textual.contains($0.role) && !$0.states.contains(.editable)
        }
        guard !candidates.isEmpty else { return [] }
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(candidates.map(\.path).filter { !isInPassword($0, in: byPath) })
    }

    /// Whether the element at `path` is a password field or inside one.
    private static func isInPassword(_ path: String, in items: [String: ATSPIItem]) -> Bool {
        var current = items[path]
        for _ in 0..<500 {
            guard let item = current else { return false }
            if item.role == ATSPIRoles.password { return true }
            current = items[item.parent]
        }
        return true
    }

    /// The raw node for one element.
    static func makeNode(_ item: ATSPIItem, bus: String, extras: Extras) -> RawNode? {
        guard let (role, subrole) = ATSPIRoles.ax(item.role, states: item.states) else { return nil }
        let name = item.name.isEmpty ? nil : item.name
        let text = extras.text.flatMap { $0.isEmpty ? nil : $0 }
        let value: String?
        var title = name
        if ATSPIRoles.checkable.contains(item.role) {
            value = checkedValue(item.states, role: item.role)
        } else if ATSPIRoles.editable.contains(item.role), role != "AXStaticText" {
            value = subrole == "AXSecureTextField" ? nil : text
        } else if ATSPIRoles.textual.contains(item.role) {
            value = text ?? name
            title = nil
        } else if item.role == ATSPIRoles.comboBox {
            value = text.flatMap(ownText)
        } else if let number = extras.value {
            value = shownNumber(number, text: text)
        } else {
            value = nil
        }
        if title == nil, let held = extras.held { title = ownText(held) }
        let description = item.description.isEmpty || item.description == item.name ? nil : item.description
        return RawNode(
            key: AnyHashable(ATSPIKey(bus: bus, path: item.path)), role: role, subrole: subrole, title: title,
            details: description, value: value, identifier: extras.identifier.flatMap { $0.isEmpty ? nil : $0 },
            enabled: item.states.contains(.sensitive) || item.states.contains(.enabled),
            focused: item.states.contains(.focused), selected: item.states.contains(.selected),
            actions: extras.actions, frame: extras.frame
        )
    }

    /// Frames, actions, values, text and identifiers for every item, asked for all at once.
    /// The elements at `texts` are asked for the text they hold too, and those at `apart` for places
    /// in the surface they are in.
    static func fetchExtras(
        _ items: [ATSPIItem], texts: Set<String> = [], places: WindowPlaces = .asGiven, apart: Set<String> = [], bus: String, on connection: DBusConnection
    ) async -> [String: Extras] {
        await withTaskGroup(of: (String, Extras).self) { group in
            for item in items {
                group.addTask {
                    var extras = await extras(
                        for: item, holdsText: texts.contains(item.path),
                        coordinates: apart.contains(item.path) ? WindowPlaces.window : places.coordinates, bus: bus, on: connection
                    )
                    extras.frame = extras.frame.map { places.place($0, isApart: apart.contains(item.path)) }
                    return (item.path, extras)
                }
            }
            var result: [String: Extras] = [:]
            for await (path, extras) in group { result[path] = extras }
            return result
        }
    }

    /// An element's action names, asked for one at a time when the app lists them without names.
    static func actionNames(of path: String, bus: String, on connection: DBusConnection) async -> [String] {
        let listed = (try? await connection.call(bus, path, "org.a11y.atspi.Action", "GetActions", timeout: ATSPI.timeout))?.first?.elements ?? []
        let names = listed.map { $0.fields?.first?.string ?? "" }
        guard !names.isEmpty, !names.contains(where: ATSPIRoles.isNamed) else { return names }
        return await withTaskGroup(of: (Int, String).self) { group in
            for index in names.indices.prefix(20) {
                group.addTask {
                    let reply = try? await connection.call(
                        bus, path, "org.a11y.atspi.Action", "GetName", [.int32(Int32(index))], timeout: ATSPI.timeout
                    )
                    return (index, reply?.first?.string ?? "")
                }
            }
            var named = names
            for await (index, name) in group { named[index] = name }
            return named
        }
    }

    private static func extras(
        for item: ATSPIItem, holdsText: Bool, coordinates: UInt32, bus: String, on connection: DBusConnection
    ) async -> Extras {
        let path = item.path
        let timeout = ATSPI.timeout
        async let extents = item.interfaces.contains("org.a11y.atspi.Component")
            ? LinuxDesktop.box(of: path, bus: bus, coordinates: coordinates, on: connection) : nil
        async let actions = item.interfaces.contains("org.a11y.atspi.Action") && !ATSPIRoles.containers.contains(item.role)
            ? await actionNames(of: path, bus: bus, on: connection) : nil
        async let value = item.interfaces.contains("org.a11y.atspi.Value")
            ? try? connection.property(bus, path, "org.a11y.atspi.Value", "CurrentValue", timeout: timeout) : nil
        async let held = holdsText
            ? try? connection.call(bus, path, "org.a11y.atspi.Text", "GetText", [.int32(0), .int32(-1)], timeout: timeout) : nil
        async let text = item.interfaces.contains("org.a11y.atspi.Text")
            && (ATSPIRoles.editable.contains(item.role) || [ATSPIRoles.comboBox, ATSPIRoles.spinButton].contains(item.role)
                || (ATSPIRoles.textual.contains(item.role) && item.name.isEmpty))
            ? try? connection.call(bus, path, "org.a11y.atspi.Text", "GetText", [.int32(0), .int32(-1)], timeout: timeout) : nil
        async let identifier = try? connection.property(bus, path, ATSPI.accessible, "AccessibleId", timeout: timeout)
        async let relations = item.name.isEmpty && unnamedRoles.contains(item.role)
            ? try? connection.call(bus, path, ATSPI.accessible, "GetRelationSet", timeout: timeout) : nil
        var extras = Extras()
        extras.frame = await extents
        extras.actions = ATSPIRoles.actions(await actions ?? [])
        extras.value = await value?.double
        extras.text = await text?.first?.string
        extras.held = await held?.first?.string
        extras.identifier = await identifier?.string
        if let labelPath = labelledBy(in: await relations?.first) {
            let name = (try? await connection.property(bus, labelPath, ATSPI.accessible, "Name", timeout: timeout))?.string ?? ""
            let text = name.isEmpty
                ? (try? await connection.call(bus, labelPath, "org.a11y.atspi.Text", "GetText", [.int32(0), .int32(-1)], timeout: timeout))?.first?.string
                : name
            extras.label = text.flatMap { $0.isEmpty ? nil : $0 }
        }
        return extras
    }
}
