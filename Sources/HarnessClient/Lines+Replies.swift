import Foundation
import HarnessProtocol

extension Lines {
    /// Most elements `find` gives.
    static let findLimit = 20

    /// Most characters of a row's text that `find` gives.
    static let rowLimit = 120

    /// The reply to `find`: each element found, saying which are out of view, what the table row
    /// it is in says, and when there are several what each is in.
    static func found(_ result: FindMethod.Result, _ target: Target) -> String {
        var parts = result.matches.map { match in
            var text = element(match.node)
            if result.matches.count > 1, let place = match.path.last { text += " in \(place)" }
            if match.node.hit == nil { text += " (out of view)" }
            if let row = match.row { text += " in the row \(Render.quote(row, limit: rowLimit, escaped: true))" }
            return text
        }
        if parts.isEmpty { parts = ["nothing matches \(target.written)"] }
        if result.matches.count >= findLimit { parts.append("(the first \(findLimit); a longer text narrows it)") }
        return (parts + messages(result.notices).map { "(note: \($0))" }).joined(separator: " | ")
    }

    /// The reply to `find ocr`: each place the text is drawn, as a point of the picture `measure`
    /// describes, with the line it is in.
    static func drawn(_ result: FindMethod.Result, text: String, measure: PictureMeasure) -> String {
        var parts = result.matches.compactMap { drawn($0.node, text: text, measure: measure) }
        if parts.isEmpty { parts = ["no text drawn in the window holds \(Render.quote(text, limit: 80, escaped: true))"] }
        if result.matches.count >= findLimit { parts.append("(the first \(findLimit); a longer text narrows it)") }
        return (parts + messages(result.notices).map { "(note: \($0))" }).joined(separator: " | ")
    }

    /// One place `text` is drawn, as a point of the picture `measure` describes, with the line it is
    /// in; nil when it has no point.
    static func drawn(_ node: UINode, text: String, measure: PictureMeasure) -> String? {
        node.hit.map { hit in
            let point = measure.pixel(hit)
            let line = node.value.map { " in \(Render.quote($0, limit: 120, escaped: true))" } ?? ""
            return "\(Render.quote(node.label ?? text, limit: 80, escaped: true)) at \(point.x.short),\(point.y.short)\(line)"
        }
    }

    /// Most characters of the text last read that a `wait ocr` that gave up says.
    static let lastReadLimit = 200

    /// Why `wait ocr` gave up: the text, how long it waited and what it read last.
    static func undrawn(_ text: String, _ result: WaitMethod.Result) -> String {
        let read = result.lastRead.map { lines in
            lines.isEmpty ? "; no text was read there" : "; the last text read there was " + Render.quote(lines.joined(separator: " | "), limit: lastReadLimit, escaped: true)
        }
        return "\(Render.quote(text, limit: 80, escaped: true)) wasn't drawn in the window in \(seconds(result.milliseconds)) s" + (read ?? "")
    }

    /// Milliseconds as whole seconds.
    static func seconds(_ milliseconds: Int) -> Int {
        Int((Double(milliseconds) / 1000).rounded())
    }

    /// An error's message as a note gives it, on one line and without its closing full stop.
    static func reason(_ error: any Error) -> String {
        let message = failure(of: error)
        return message.hasSuffix(".") ? String(message.dropLast()) : message
    }

    /// How many elements of a role, `article` or `row`, are in a listing.
    static func count(_ role: String, in root: UINode) -> Int {
        let isOne = role == "article" ? root.subrole == "AXDocumentArticle" : root.role == "AXRow"
        return (isOne ? 1 : 0) + root.children.reduce(0) { $0 + count(role, in: $1) }
    }

    /// What a read couldn't show, in the lines' wording.
    static func partial(_ result: ReadMethod.Result) -> [String] {
        result.notices.filter { ["partialList", "truncated", "incompleteRows"].contains($0.kind) }.map(message)
    }

    /// Roles of elements that hold items, one below the other or in a grid.
    static let listRoles: Set<String> = ["AXTable", "AXOutline", "AXList", "AXCollectionView", "AXGrid", "AXOpaqueProviderGroup"]

    /// Whether a plain read of an element showed only part of a list the element is, or scrolls: a
    /// table some of whose rows weren't read, or a list that has only its rows on screen.
    static func showsPartOfList(_ result: ReadMethod.Result) -> Bool {
        if let table = result.table { return table.rows.count < table.total }
        guard listRoles.contains(result.element.role) || result.element.role == "AXScrollArea" else { return false }
        return result.notices.contains { $0.kind == "partialList" }
    }

    /// A list to read by scrolling: the element that holds it, nil for the whole window, the roles
    /// its items may have, the likeliest first, and what else tells an item.
    struct ItemList: Equatable, Encodable {
        var within: String?
        var roles: [String]
        var text: String?
        var identifier: String?
        /// Whether the text is the whole of an item's label.
        var isExact = false

        init(within: String?, roles: [String]) {
            (self.within, self.roles) = (within, roles)
        }

        /// Every element `element` names in the window.
        init(every element: Target) {
            let selector = element.selector
            self.init(within: nil, roles: [selector.role ?? Self.anyRole])
            (text, identifier, isExact) = (selector.text, selector.identifier, selector.exact)
        }

        /// What stands for a role when any will do.
        static let anyRole = "AXGroup"
        private var isAnyRole: Bool { within == nil && roles == [Self.anyRole] && (text ?? identifier) != nil }

        /// What an item of this role is searched by.
        func item(_ role: String) -> ElementSelector {
            ElementSelector(text: text, role: isAnyRole ? nil : role, identifier: identifier, exact: isExact)
        }
    }

    /// The list `root` is or holds: rows when there are any, else articles, else the commonest kind
    /// of child of its fullest list, or of `root` itself when it scrolls; nil when it holds none. A
    /// listing leaves out groups that only hold others, as a web list's items often are, so groups
    /// come first for a list that shows none.
    static func list(in root: UINode) -> ItemList? {
        var nodes: [UINode] = []
        func visit(_ node: UINode) {
            nodes.append(node)
            node.children.forEach(visit)
        }
        visit(root)
        if nodes.contains(where: { $0.role == "AXRow" }) { return ItemList(within: root.ref, roles: ["row"]) }
        if nodes.contains(where: { $0.subrole == "AXDocumentArticle" }) { return ItemList(within: root.ref, roles: ["article"]) }
        let lists = nodes.filter { listRoles.contains($0.role) && !$0.children.isEmpty }
        let fullest = lists.max { $0.children.count < $1.children.count } ?? (root.role == "AXScrollArea" && root.children.count > 1 ? root : nil)
        guard let fullest else { return nil }
        let children = fullest.children.filter { $0.role != "AXListMarker" }
        let counts = Dictionary(grouping: children, by: \.role).mapValues(\.count)
        guard let most = counts.values.max(), let role = children.first(where: { counts[$0.role] == most })?.role else { return nil }
        let mayHideGroups = fullest.role == "AXList" && !["AXGroup", "AXCell"].contains(role)
        return ItemList(within: fullest.ref, roles: mayHideGroups ? ["AXGroup", role] : [role])
    }

    /// The reply to `read` for a list read by scrolling: how many items and why it stopped, where
    /// it started unless that was the top, the columns, then each item with its ref on one line,
    /// within `limit` characters: the last ones when it read `until` a text, otherwise the
    /// first. A helper that doesn't say where it `started` read a table that gives its columns
    /// from the top, and anything else from where it stood.
    static func items(
        _ items: [CollectMethod.Item], stopped: String, columns: [String]?, started: String? = nil, role: String, until: String?, interrupted: String? = nil,
        limit: Int = readLimit
    ) -> String {
        let why = switch stopped {
        case _ where interrupted != nil: "until it couldn't be read on: \(interrupted ?? "")"
        case "max": "with maybe more below; read <el> more goes on"
        case "until": "the last one holding the text"
        case "end": "to the end of the list"
        case "time": "before the time ran out; read <el> more goes on"
        case "stuck": "which is all that shows without scrolling it: use scroll, then read it again"
        default: stopped
        }
        let noun = role == "AXGroup" ? "item" : Render.shortRole(role)
        var head = "\(items.count) \(noun)\(items.count == 1 ? "" : "s"), \(why)"
        if stopped == "end", interrupted == nil, let until { head += ", and none holds \(Render.quote(until, limit: 80, escaped: true))" }
        if started == "stood" || (started == nil && columns == nil) {
            head += " (read from where the list stood, not from its top: scroll it up and read again for anything above)"
        }
        let texts = items.map(line)
        let fromEnd = stopped == "until"
        let kept = Array((fromEnd ? Array(texts.reversed()) : texts).prefix(fitting(items, fromEnd: fromEnd, limit: limit)))
        let left = texts.count - kept.count
        var parts = [columns.flatMap { $0.isEmpty ? nil : $0.joined(separator: " | ") }].compactMap(\.self)
        if fromEnd, left > 0 { parts.append("(\(left) before these)") }
        parts += fromEnd ? kept.reversed() : kept
        if !fromEnd, left > 0 { parts.append("(+\(left) more; read <el> more gives them)") }
        return "\(head): " + parts.joined(separator: "; ")
    }

    /// An item of a list on one line, with its ref, cut at `readLimit` characters.
    private static func line(_ item: CollectMethod.Item) -> String {
        let text = item.ref + " " + item.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: " | ")
        return text.count > readLimit ? String(text.prefix(readLimit)) + "…(+\(text.count - readLimit) more characters)" : text
    }

    /// How many of `items`, counted from the last when `fromEnd`, a reply has room for; one at least.
    static func fitting(_ items: [CollectMethod.Item], fromEnd: Bool, limit: Int = readLimit) -> Int {
        var length = 0
        return (fromEnd ? items.reversed() : items).enumerated().prefix { index, item in
            length += line(item).count + 2
            return index == 0 || length <= limit
        }.count
    }

    /// The reply to `menus`: the items, a submenu marked ›, with their shortcuts.
    static func menus(_ result: MenuMethod.Result) -> String {
        let items = result.items.filter { !$0.isSeparator }.map { item in
            [item.mark, item.title, item.hasSubmenu ? "›" : nil, item.shortcut, item.enabled ? nil : "disabled"].compactMap(\.self).joined(separator: " ")
        }
        return ((items.isEmpty ? ["nothing listed"] : items) + messages(result.notices).map { "(note: \($0))" }).joined(separator: " | ")
    }

    /// The reply to `windows`: each window's ID, title, size, place and state.
    static func windows(_ windows: [WindowInfo]) -> String {
        guard !windows.isEmpty else { return "no windows" }
        return windows.map { window in
            if window.simulator != nil || window.android != nil { return "\(window.id) " + Render.windowHeader(window) }
            let frame = window.frame
            let place = "\(Int(bounded: frame.width))x\(Int(bounded: frame.height)) at \(Int(bounded: frame.x)),\(Int(bounded: frame.y))"
            return (["\(window.id) \(Render.quote(window.title, limit: .max, escaped: true)) \(place)"] + Render.states(of: window)).joined(separator: " ")
        }.joined(separator: " | ")
    }

    /// A tab as `tabs` gives it: `e3 tab "Inbox" selected`.
    static func tab(_ tab: UINode) -> String {
        "\(tab.ref) tab \(Render.quote(tab.label ?? "untitled", limit: 80, escaped: true))" + (tab.selected == true ? " selected" : "")
    }

    /// The reply to `tabs`: each tab, then the address of the page showing and the window's profile.
    static func tabs(_ result: TabsMethod.Result) -> String {
        let showing = result.url.map { "showing \($0)" }
        let profile = result.profile.map { "profile \(Render.quote($0, limit: 80, escaped: true))" }
        return (result.tabs.map(tab) + [showing, profile].compactMap(\.self)).joined(separator: " | ")
    }

    /// The tab of `tabs` that `title` means: the one with exactly that title, else, unless it has to
    /// be `exactly` that, the one whose title holds it, ignoring case.
    static func tab(titled title: String, exactly: Bool = false, in tabs: [UINode]) throws -> UINode {
        let exact = tabs.filter { $0.label?.caseInsensitiveCompare(title) == .orderedSame }
        let holding = exact.isEmpty && !exactly ? tabs.filter { $0.label?.range(of: title, options: .caseInsensitive) != nil } : exact
        if holding.count == 1 { return holding[0] }
        guard holding.isEmpty else { throw LineProblem("\(holding.count) tabs match \"\(title)\": \(holding.map(tab).joined(separator: "; ")). Use one of these refs.") }
        throw LineProblem("no tab matches \"\(title)\"; there are \(tabs.map(tab).joined(separator: "; "))")
    }

    /// The tab of `tabs` next to the selected one, after it or before it, going round at either end.
    static func tab(after: Bool, in tabs: [UINode]) throws -> UINode {
        guard let showing = tabs.firstIndex(where: { $0.selected == true }) else {
            throw LineProblem("the window doesn't say which of its tabs shows; there are \(tabs.map(tab).joined(separator: "; "))")
        }
        return tabs[(showing + (after ? 1 : tabs.count - 1)) % tabs.count]
    }

    /// The tab of `tabs` with this ref.
    static func tab(_ ref: String, in tabs: [UINode]) throws -> UINode {
        guard let found = tabs.first(where: { $0.ref == ref }) else {
            throw LineProblem("\(ref) isn't a tab of this window; there are \(tabs.map(tab).joined(separator: "; "))")
        }
        return found
    }

    /// The Close button inside the tab `root`, known by its label, subrole or identifier; nil when
    /// none is, whatever other button the tab has.
    static func closeButton(in root: UINode) -> UINode? {
        var buttons: [UINode] = []
        func visit(_ node: UINode) {
            if node.role == "AXButton" { buttons.append(node) }
            node.children.forEach(visit)
        }
        root.children.forEach(visit)
        return buttons.first { button in
            button.subrole == "AXCloseButton" || [button.label, button.identifier].contains { $0?.lowercased().hasPrefix("close") == true }
        }
    }

    /// The reply to `close-tab` for a tab closed without a button: which one, then the notices, such as
    /// which tab shows instead.
    static func closedTab(_ result: ActionResult) -> String {
        let closed = "closed tab \(Render.quote(result.element?.label ?? "untitled", limit: 80, escaped: true))"
        return ([closed] + messages(result.notices)).joined(separator: "; ")
    }

    /// The reply to `clipboard`: its text, or what it holds instead.
    static func clipboard(_ result: ClipboardMethod.Result) -> String {
        if result.items == 0 { return "(empty)" }
        if result.concealed { return "(a password manager marked it concealed, so its text isn't given)" }
        guard let text = result.text else { return "(no text; it holds \(result.types.prefix(8).joined(separator: ", ")))" }
        guard text.count > readLimit else { return text }
        return String(text.prefix(readLimit)) + "…(+\(text.count - readLimit) more characters)"
    }

    /// A reply made of the lines of one of the longer texts, on one line.
    static func joined(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " | ")
    }
}
