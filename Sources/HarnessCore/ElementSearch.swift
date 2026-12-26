#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol

/// Finds elements in a raw AX tree by text, role and identifier.
public enum ElementSearch {
    public struct Hit {
        public var raw: RawNode
        /// Labels of the nearest labeled ancestors, outermost first.
        public var path: [String]
        /// Visible part in global coordinates; nil when scrolled or clipped out of view.
        public var visible: CGRect?
        /// The cells of the table row the element is in, on one line and cut to `rowLimit`
        /// characters; nil outside a row, and when they say no more than the element itself.
        public var row: String?
    }

    /// Most characters of a row's text a hit carries.
    package static let rowLimit = 200

    /// The text of `row` for a hit on `node` inside it.
    private static func text(of row: RawNode?, around node: RawNode) -> String? {
        guard let row, node.role != "AXRow" else { return nil }
        let text = TableText.text(of: row)
        guard !text.isEmpty, text != (node.value ?? node.label) else { return nil }
        return text.count > rowLimit ? String(text.prefix(rowLimit)) + "…" : text
    }

    /// Short role names from `snapshot` output, mapped back to AX roles and subroles.
    package static let roleAliases: [String: (role: String, subrole: String?)] = [
        "text": ("AXStaticText", nil), "textfield": ("AXTextField", nil), "textarea": ("AXTextArea", nil),
        "checkbox": ("AXCheckBox", nil), "switch": ("AXCheckBox", "AXSwitch"), "radio": ("AXRadioButton", nil),
        "tab": ("AXRadioButton", "AXTabButton"), "popup": ("AXPopUpButton", nil), "menubutton": ("AXMenuButton", nil),
        "scroll": ("AXScrollArea", nil), "element": ("AXGenericElement", nil), "split": ("AXSplitGroup", nil),
        "disclosure": ("AXDisclosureTriangle", nil), "radiogroup": ("AXRadioGroup", nil), "tabs": ("AXTabGroup", nil),
        "combobox": ("AXComboBox", nil), "searchfield": ("AXTextField", "AXSearchField"), "link": ("AXLink", nil),
        "menuitem": ("AXMenuItem", nil), "row": ("AXRow", nil), "cell": ("AXCell", nil),
        "article": ("AXGroup", "AXDocumentArticle"),
    ]

    public static func roleMatches(_ wanted: String, _ node: RawNode) -> Bool {
        let key = wanted.lowercased()
        if let alias = roleAliases[key] {
            guard node.role == alias.role else { return false }
            return alias.subrole.map { $0 == node.subrole } ?? true
        }
        let axName = wanted.hasPrefix("AX") ? wanted : "AX" + wanted
        return axName.caseInsensitiveCompare(node.role) == .orderedSame
            || axName.caseInsensitiveCompare(node.subrole ?? "") == .orderedSame
    }

    /// What a text is looked for in, in lower case: the element's label and value, and its identifier
    /// when nothing on it says what it is called: it has no label, and isn't a text that shows its
    /// value.
    static func texts(_ node: RawNode) -> [String] {
        let shown = [node.label, node.value].compactMap { $0?.lowercased() }.filter { !$0.isEmpty }
        let isNamed = node.label?.isEmpty == false || (node.role == "AXStaticText" && !shown.isEmpty)
        return isNamed ? shown : shown + [node.identifier].compactMap { $0?.lowercased() }
    }

    public static func matches(_ node: RawNode, _ selector: ElementSelector) -> Bool {
        let asksForWindow = selector.role?.lowercased() == "window"
        guard !selector.isEmpty, node.role != "AXWindow" || asksForWindow, !TreeShaper.noiseRoles.contains(node.role) else { return false }
        if let role = selector.role, !roleMatches(role, node) { return false }
        if let identifier = selector.identifier, identifier.lowercased() != node.identifier?.lowercased() { return false }
        if let text = selector.text?.lowercased() {
            let candidates = texts(node)
            let hit = selector.exact ? candidates.contains(text) : candidates.contains { $0.contains(text) }
            if !hit { return false }
        }
        return true
    }

    /// Whether a search for `selector` in a browser window counts only matches inside the page:
    /// a search by text for anything but the window itself, whose title is its own.
    public static func pageOnly(_ selector: ElementSelector) -> Bool {
        selector.text != nil && selector.role?.lowercased() != "window"
    }

    /// Whether `address` is of something a Chromium browser draws as a page of its own around the
    /// one showing, such as the address bar's suggestions (`chrome://omnibox-popup.top-chrome`).
    public static func isBrowsersOwn(address: String?) -> Bool {
        guard let address, let host = URL(string: address)?.host else { return false }
        return host.hasSuffix(".top-chrome") || host.hasPrefix("omnibox-popup")
    }

    /// The browser page in a window's tree: its first `AXWebArea` that isn't one of the browser's
    /// own around it, outside which a browser keeps its toolbar, tabs and address bar; nil in other
    /// windows.
    public static func page(in root: RawNode) -> RawNode? {
        var queue = [root]
        while !queue.isEmpty {
            let node = queue.removeFirst()
            if node.role == "AXWebArea" {
                if !isBrowsersOwn(address: node.url) { return node }
                continue
            }
            queue += node.children
        }
        return nil
    }

    /// The profile a browser's window belongs to, as `browser` puts it at the end of the window's
    /// title when it has several: `Inbox - Google Chrome - Work`; nil when the title names none.
    public static func profile(inTitle title: String, of browser: String) -> String? {
        let plain = title.replacingOccurrences(of: " – ", with: " - ")
        guard let name = plain.range(of: " - \(browser) - ", options: .backwards) else { return nil }
        let profile = plain[name.upperBound...].trimmingCharacters(in: .whitespaces)
        return profile.isEmpty ? nil : profile
    }

    /// A browser window's tabs in order: its tab buttons (`AXRadioButton` with subrole
    /// `AXTabButton`, or `AXTab`), outside the page.
    public static func tabs(in root: RawNode) -> [RawNode] {
        var tabs: [RawNode] = []
        func visit(_ node: RawNode) {
            if node.role == "AXWebArea" { return }
            if (node.role == "AXRadioButton" && node.subrole == "AXTabButton") || node.role == "AXTab" {
                tabs.append(node)
                return
            }
            node.children.forEach(visit)
        }
        visit(root)
        return tabs
    }

    /// Whether a tab button is the one showing.
    public static func isSelected(tab: RawNode) -> Bool {
        tab.selected == true || tab.value == "1"
    }

    /// The keys of every element in `node`'s subtree.
    public static func keys(in node: RawNode) -> Set<AnyHashable> {
        var keys: Set<AnyHashable> = []
        func visit(_ node: RawNode) {
            if let key = node.key { keys.insert(key) }
            node.children.forEach(visit)
        }
        visit(node)
        return keys
    }

    /// Hits split by where they are in a browser window: inside `page`, or in the browser's own
    /// toolbar, tabs and address bar.
    /// Hits in the order they appear on screen: visible ones top to bottom, left to right within a
    /// line (tops within 4 points of each other), then those out of view in tree order.
    public static func onScreenOrder(_ hits: [Hit]) -> [Hit] {
        let shown = hits.compactMap { hit in hit.visible.map { (hit: hit, frame: $0) } }.sorted { $0.frame.minY < $1.frame.minY }
        var rows: [[(hit: Hit, frame: CGRect)]] = []
        for item in shown {
            if let top = rows.last?.first?.frame.minY, item.frame.minY - top <= 4 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.flatMap { $0.sorted { $0.frame.minX < $1.frame.minX }.map(\.hit) } + hits.filter { $0.visible == nil }
    }

    public static func split(_ hits: [Hit], page: RawNode) -> (page: [Hit], toolbar: [Hit]) {
        let inPage = keys(in: page)
        let page = hits.filter { $0.raw.key.map(inPage.contains) ?? false }
        let toolbar = hits.filter { !($0.raw.key.map(inPage.contains) ?? false) }
        return (page, toolbar)
    }

    public static func search(_ root: RawNode, for selector: ElementSelector, clip: CGRect, limit: Int) -> [Hit] {
        var hits: [Hit] = []
        var seen: Set<AnyHashable> = []
        func visit(_ node: RawNode, path: [String], clip: CGRect, row: RawNode?) {
            guard hits.count < limit else { return }
            if matches(node, selector), node.key.map({ seen.insert($0).inserted }) ?? true {
                let visible = node.frame?.visiblePart(in: clip)
                hits.append(Hit(raw: node, path: path, visible: visible, row: text(of: row, around: node)))
            }
            let childClip = node.role == "AXScrollArea" ? (node.frame?.intersection(clip) ?? clip) : clip
            let name = node.role == "AXWindow" || node.label == root.label ? nil : node.label.map { "\(node.role.dropFirst(2).lowercased()) \"\($0.prefix(40))\"" }
            for child in node.children {
                visit(child, path: name.map { path + [$0] } ?? path, clip: childClip, row: TableText.isRow(node) ? node : row)
            }
        }
        visit(root, path: [], clip: clip, row: nil)
        return hits
    }

    /// Most elements `candidates` gives that aren't exact matches.
    private static let candidateLimit = 60

    /// The hits `single` picks from: the first in the tree, and every exact match behind those.
    package static func candidates(_ root: RawNode, for selector: ElementSelector, clip: CGRect) -> [Hit] {
        let first = search(root, for: selector, clip: clip, limit: candidateLimit)
        guard first.count == candidateLimit, let text = selector.text?.lowercased() else { return first }
        return first + search(root, for: selector, clip: clip, limit: .max).dropFirst(candidateLimit).filter { isExact($0.raw, text) }
    }

    /// What an element is called: its label, or its value when it has none.
    private static func name(of node: RawNode) -> String? {
        (node.label.flatMap { $0.isEmpty ? nil : $0 } ?? node.value)?.lowercased()
    }

    /// Whether an element is called `text`, in small letters.
    private static func isExact(_ node: RawNode, _ text: String) -> Bool { name(of: node) == text }

    /// Roles of controls that hold a value, which a window often names by a text beside them.
    private static let valueRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXSlider", "AXIncrementor",
    ]

    /// Whether `hit` gives way to the elements called `text`: it is called something longer. A
    /// control that holds a value stays while none of those can be acted on, as with the field
    /// "Email address" beside the text "Email".
    private static func givesWay(_ hit: Hit, to text: String, whenActionable: Bool) -> Bool {
        guard let name = name(of: hit.raw), name != text, name.contains(text) else { return false }
        return whenActionable || !valueRoles.contains(hit.raw.role)
    }

    /// What the caller of `single` does with the element it picks.
    package enum Purpose: Sendable {
        /// Acts on it, so an element that can be acted on comes first.
        case acting
        /// Reads it, so only how well it matches counts.
        case reading
    }

    /// Picks the one element a selector means. Reading takes exact matches first (those whose
    /// label is the text or, with no label, whose value is), in view or not; then of those left,
    /// the ones in view; then those whose label is the text; then those whose label, value or
    /// identifier is. Acting leaves out first what is called something longer while anything, in
    /// view or not, is an exact match; then takes the ones in view, unless nothing in view is an
    /// exact match or can be acted on while something out of view is an exact match, when it takes
    /// the exact matches instead; then the ones that can be acted on; then those whose label is the
    /// text; then those whose label, value or identifier is. A step that would leave none is skipped.
    /// Throws with the candidates when it's ambiguous.
    package static func single(
        _ hits: [Hit], selector: ElementSelector, purpose: Purpose = .acting, describe: (Hit) -> String
    ) throws -> Hit {
        guard !hits.isEmpty else {
            throw RPCError(code: RPCErrorCode.notFound, message: "Nothing matches \(describeSelector(selector)). \(SelectorAdvice.nothingMatches)")
        }
        var pool = hits
        func narrow(_ keep: (Hit) -> Bool) {
            let kept = pool.filter(keep)
            if !kept.isEmpty { pool = kept }
        }
        let text = selector.text?.lowercased()
        let exact: (Hit) -> Bool = { hit in text.map { isExact(hit.raw, $0) } ?? false }
        let actionable: (Hit) -> Bool = {
            TreeShaper.interactiveRoles.contains($0.raw.role) || !TreeShaper.meaningfulActions($0.raw.actions).isEmpty
        }
        switch purpose {
        case .reading:
            narrow(exact)
        case .acting:
            let exacts = hits.filter(exact)
            if let text, !exacts.isEmpty {
                let canAct = exacts.contains(where: actionable)
                narrow { !givesWay($0, to: text, whenActionable: canAct) }
            }
            let inView = pool.filter { $0.visible != nil }
            if !inView.contains(where: { exact($0) || actionable($0) }), hits.contains(where: { $0.visible == nil && exact($0) }) {
                narrow(exact)
            }
        }
        narrow { $0.visible != nil }
        if purpose == .acting { narrow(actionable) }
        if pool.count > 1, let text {
            narrow { $0.raw.label?.lowercased() == text }
        }
        if pool.count > 1, let text {
            narrow { texts($0.raw).contains(text) }
        }
        guard pool.count == 1 else {
            let listed = pool.prefix(6).map(describe).joined(separator: "; ")
            throw RPCError(
                code: RPCErrorCode.ambiguous,
                message: "\(pool.count) elements match \(describeSelector(selector)): \(listed). \(SelectorAdvice.severalMatch)"
            )
        }
        return pool[0]
    }

    package static func describeSelector(_ selector: ElementSelector) -> String {
        var parts: [String] = []
        if let text = selector.text { parts.append("“\(text)”") }
        if let role = selector.role { parts.append("role \(role)") }
        if let identifier = selector.identifier { parts.append("id \(identifier)") }
        return parts.isEmpty ? "that selector" : parts.joined(separator: ", ")
    }
}

extension ElementSearch.Hit {
    /// The hit as `find` gives it, its node made by `shaper`.
    package func match(_ shaper: TreeShaper) -> FindMethod.Match {
        FindMethod.Match(node: shaper.makeNode(raw, visible: visible), path: path, row: row)
    }
}
