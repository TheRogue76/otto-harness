#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore

/// Finding, among an app's items, the menu or list a control opened and the options in it.
struct OptionLists {
    /// Lists, menus and list boxes.
    static let listRoles: Set<UInt32> = [31, 33, 41, 98]
    /// List items and menu items.
    static let optionRoles: Set<UInt32> = [8, 32, 35, 45]

    private let byPath: [String: ATSPIItem]
    private let childPaths: [String: [String]]
    private let items: [ATSPIItem]

    init(_ items: [ATSPIItem]) {
        self.items = items
        byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        childPaths = ATSPI.children(of: items)
    }

    func item(_ path: String) -> ATSPIItem? { byPath[path] }

    func children(of path: String) -> [ATSPIItem] {
        (childPaths[path] ?? []).compactMap { byPath[$0] }
    }

    /// Everything below `path`, nearest first, without what is below an item `stop` holds for.
    func below(_ path: String, limit: Int = 20_000, stop: (ATSPIItem) -> Bool = { _ in false }) -> [ATSPIItem] {
        var found: [ATSPIItem] = []
        var queue = children(of: path)[...]
        while let item = queue.popFirst(), found.count < limit {
            found.append(item)
            if !stop(item) { queue.append(contentsOf: children(of: item.path)) }
        }
        return found
    }

    /// Whether `path` is in a web page.
    func isInPage(_ path: String) -> Bool {
        var current = byPath[path]
        for _ in 0..<500 {
            guard let item = current else { return false }
            if item.role == 95 { return true }
            current = byPath[item.parent]
        }
        return false
    }

    /// The options below `path` in the order they show, leaving out those of a submenu.
    func options(in path: String) -> [ATSPIItem] {
        var found: [ATSPIItem] = []
        func visit(_ path: String, depth: Int) {
            guard depth < 40 else { return }
            for child in children(of: path) {
                if Self.optionRoles.contains(child.role) { found.append(child) } else { visit(child.path, depth: depth + 1) }
            }
        }
        visit(path, depth: 0)
        return found
    }

    /// Whether the list at `path` is open: it shows, and so do its options. Firefox's list inside a
    /// closed pop-up says it shows, but of its options only the chosen one does.
    func isShown(_ path: String) -> Bool {
        guard let list = byPath[path], list.states.contains(.showing) else { return false }
        let options = options(in: path)
        return !options.isEmpty && options.count { $0.states.contains(.showing) } >= min(2, options.count)
    }

    /// The open lists of the app that aren't inside another one.
    var shown: [ATSPIItem] {
        items.filter { item in
            guard Self.listRoles.contains(item.role), isShown(item.path) else { return false }
            var parent = byPath[item.parent]
            for _ in 0..<500 {
                guard let current = parent else { return true }
                if Self.listRoles.contains(current.role) { return false }
                parent = byPath[current.parent]
            }
            return true
        }
    }

    /// The options a control lists inside itself while it is closed.
    func closedOptions(of control: String) -> [ATSPIItem] {
        guard let list = below(control, limit: 200).first(where: { Self.listRoles.contains($0.role) }), !isShown(list.path) else { return [] }
        return options(in: list.path)
    }

    /// The open list that belongs to `control`: one inside it, else one it is linked to.
    func ownList(of control: String, linked: [String]) -> ATSPIItem? {
        if let inside = below(control, limit: 400).first(where: { Self.listRoles.contains($0.role) && isShown($0.path) }) { return inside }
        for link in linked {
            guard let target = byPath[link] else { continue }
            if let list = ([target] + below(link, limit: 200)).first(where: { Self.listRoles.contains($0.role) && isShown($0.path) }) { return list }
        }
        return nil
    }

    /// The menus that are open over the app's windows: menus outside web pages, whose own are part
    /// of them, and the list of a combo box.
    var openMenus: [ATSPIItem] {
        shown.filter { item in
            switch item.role {
            case 33, 41: !isInPage(item.path)
            case 98: byPath[item.parent]?.role == ATSPIRoles.comboBox
            default: false
            }
        }
    }

    /// Whether the keyboard focus is in the list at `path`.
    func hasFocus(_ path: String) -> Bool {
        byPath[path]?.states.contains(.focused) == true || below(path, limit: 4000).contains { $0.states.contains(.focused) }
    }

    /// The text of an option: its name, else the names of the texts in it; nil when it has neither.
    func label(of option: ATSPIItem) -> String? {
        let texts = option.name.isEmpty ? below(option.path, limit: 60).filter { ATSPIRoles.textual.contains($0.role) }.map(\.name) : [option.name]
        return Self.label(texts.filter { !$0.isEmpty }.joined(separator: " "))
    }

    /// A name without the bullet Firefox puts before that of a list's item; nil when nothing is left.
    static func label(_ name: String) -> String? {
        var text = Substring(name.trimmingCharacters(in: .whitespacesAndNewlines))
        if let bullet = text.first, "•◦▪".contains(bullet), text.dropFirst().first == " " { text = text.dropFirst(2) }
        return text.isEmpty ? nil : String(text)
    }

    /// Whether a list that came up is the copy of the options a control has inside it that a
    /// browser shows apart from the page: all of those are in it.
    static func isCopy(_ shown: [String], of own: [String]) -> Bool {
        !own.isEmpty && Set(own).isSubset(of: Set(shown))
    }

    /// Which of the lists at these frames a control at `control` opened: the nearest that lies above,
    /// below or over it, sharing some of its width, within `reach` points. Nil when none does.
    static func nearest(to control: CGRect, among lists: [CGRect?], reach: CGFloat = 80) -> Int? {
        let gaps = lists.enumerated().compactMap { index, frame -> (index: Int, gap: CGFloat)? in
            guard let frame, frame.height >= 1, frame.maxX > control.minX, frame.minX < control.maxX else { return nil }
            let gap = max(frame.minY - control.maxY, control.minY - frame.maxY, 0)
            return gap <= reach ? (index, gap) : nil
        }
        return gaps.min { $0.gap < $1.gap }?.index
    }
}
