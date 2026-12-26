#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// Lists that scroll, as AT-SPI shows them: which element scrolls a list, how high its content is,
/// and what of it is in view.
enum LinuxLists {
    static let scrollPane: UInt32 = 49
    static let scrollBar: UInt32 = 48
    static let rowList: UInt32 = 31
    static let value = "org.a11y.atspi.Value"

    /// What scrolls the element at a path.
    enum Scroller: Equatable {
        /// A web page, or a box in one, which has no scroll bar in the tree.
        case page(ATSPIItem)
        /// A scroll pane, with the vertical scroll bar it shows, if any.
        case pane(ATSPIItem, bar: ATSPIItem?)
        case none
    }

    /// What scrolls the element at `path`: the scroll pane or web page nearest around it.
    static func scroller(around path: String, in items: [ATSPIItem]) -> Scroller {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var current = byPath[path].flatMap { byPath[$0.parent] }
        for _ in 0..<500 {
            guard let item = current else { return .none }
            if ATSPIRoles.ax(item.role, states: item.states)?.role == "AXWebArea" { return .page(item) }
            if item.role == scrollPane { return .pane(item, bar: verticalBar(of: item.path, in: items)) }
            current = byPath[item.parent]
        }
        return .none
    }

    /// The path of the scroll pane or web page that the element at `path` shows in; nil when none is
    /// around it, or a menu or window of its own is in between.
    static func holder(of path: String, in items: [ATSPIItem]) -> String? {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var current = byPath[path].flatMap { byPath[$0.parent] }
        for _ in 0..<500 {
            guard let item = current, !surfaces.contains(item.role) else { return nil }
            if item.role == scrollPane || ATSPIRoles.ax(item.role, states: item.states)?.role == "AXWebArea" { return item.path }
            current = byPath[item.parent]
        }
        return nil
    }

    /// AT-SPI roles that show above what holds them: alerts, dialogs, frames, menus, pop-up menus
    /// and windows.
    private static let surfaces: Set<UInt32> = [2, 16, 23, 33, 41, 69]

    /// Whether the app marks the element at `path` as showing, or marks none.
    static func isShowing(_ path: String, in items: [ATSPIItem]) -> Bool {
        items.first { $0.path == path }?.states.contains(.showing) == true || !items.contains { $0.states.contains(.showing) }
    }

    /// The middle of the part of `frame` that lies in `view`, or of all of it with no view; nil for
    /// what isn't showing or has no part there.
    static func middle(of frame: CGRect, isShowing: Bool, in view: CGRect?) -> CGPoint? {
        guard isShowing, let part = view.map({ frame.visiblePart(in: $0) }) ?? frame else { return nil }
        return CGPoint(x: part.midX, y: part.midY)
    }

    /// The vertical scroll bar a scroll pane shows; GTK 4 leaves one that isn't needed out of the
    /// tree, and GTK 3 keeps it without showing it.
    static func verticalBar(of pane: String, in items: [ATSPIItem]) -> ATSPIItem? {
        items.first {
            $0.parent == pane && $0.role == scrollBar && $0.states.contains(.vertical) && $0.states.contains(.showing) && $0.interfaces.contains(value)
        }
    }

    /// A GTK scroll bar's limits and position, in the points of what it scrolls over, and its
    /// length, which is the height of a page of it.
    struct Bar: Equatable {
        var low: Double
        var high: Double
        var position: Double
        var page: Double

        /// The height of everything the bar scrolls over.
        var contentHeight: Double { high - low + page }
        var isAtTop: Bool { position <= low + 0.5 }
        var isAtBottom: Bool { position >= high - 0.5 }
        /// The position most of a page further down, so that the last rows in view stay in view.
        var next: Double { min(high, position + max(page * 0.8, 1)) }

        /// The position that brings an element at `frame` into `view`, the part of the window the
        /// bar runs along, moving as little as it takes; one higher than `view` is brought to its
        /// top.
        func showing(_ frame: CGRect, in view: CGRect) -> Double {
            let move = if frame.height > view.height || frame.minY < view.minY {
                frame.minY - view.minY
            } else {
                max(0, frame.maxY - view.maxY)
            }
            return min(high, max(low, position + move))
        }
    }

    /// The elements whose content height is asked for in a read of `node`: its scroll panes.
    static func panes(in node: RawNode) -> [String] {
        let own = node.role == "AXScrollArea" ? [(node.key?.base as? ATSPIKey)?.path].compactMap(\.self) : []
        return own + node.children.flatMap(panes)
    }

    /// What is known of an element that may scroll: a scroll pane's content height from `heights`,
    /// or for a list in a web page the height of the one box in it, when that is higher than the
    /// list.
    static func known(of node: RawNode, heights: [String: CGFloat]) -> ListHint.Scroller? {
        if node.role == "AXScrollArea" {
            return (node.key?.base as? ATSPIKey).flatMap { heights[$0.path] }.map(ListHint.Scroller.content)
        }
        guard node.role == "AXList", node.children.count == 1, let box = node.children[0].frame, let frame = node.frame, box.height > frame.height else {
            return nil
        }
        return .content(height: box.height)
    }

    /// `node` with the rows of its grids, which GTK 4 keeps in a list of their own, put beside the
    /// headers.
    static func rowsBesideHeaders(_ node: RawNode) -> RawNode {
        var node = node
        node.children = node.children.map(rowsBesideHeaders)
        if ["AXTable", "AXOutline"].contains(node.role) {
            node.children = node.children.flatMap { $0.role == "AXList" ? $0.children : [$0] }
        }
        return node
    }

    /// How high all the items of a list in `node` are together, made or not, by the list's key, for
    /// those whose frame says so: the ones on a web page that reach past `page`, the part of the
    /// window the page takes. Any other's frame is only the part of the window it fills.
    static func contentHeights(in node: RawNode, page: CGRect?) -> [AnyHashable: CGFloat] {
        let page = node.role == "AXWebArea" ? node.frame : page
        var heights = node.children.reduce(into: [:]) { $0.merge(contentHeights(in: $1, page: page)) { first, _ in first } }
        if ["AXTable", "AXOutline", "AXList"].contains(node.role), let key = node.key, let frame = node.frame, let page, !page.contains(frame) {
            heights[key] = frame.height
        }
        return heights
    }

    /// The scroll pane `pane` as an element around the list at `path`, with one child when the list
    /// is all it scrolls, but for the headers of a table, and two otherwise.
    static func around(_ path: String, pane: ATSPIItem, bus: String, in items: [ATSPIItem]) -> RawNode {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let children = ATSPI.children(of: items)
        var isAlone = true
        var current = byPath[path]
        for _ in 0..<500 {
            guard let item = current, item.path != pane.path, let parent = byPath[item.parent] else { break }
            let others = (children[parent.path] ?? []).compactMap { byPath[$0] }
                .filter { $0.path != item.path && $0.role != scrollBar && $0.states.contains(.showing) }
            let isTable = ["AXTable", "AXOutline"].contains(ATSPIRoles.ax(parent.role, states: parent.states)?.role ?? "")
            if !others.isEmpty, !isTable { isAlone = false }
            current = parent
        }
        return RawNode(
            key: AnyHashable(ATSPIKey(bus: bus, path: pane.path)), role: "AXScrollArea",
            children: Array(repeating: RawNode(role: "AXGroup"), count: isAlone ? 1 : 2)
        )
    }

    /// `node` without the rows of its lists and tables that lie outside `clip`, the part of the
    /// window their scroll pane takes, counted as out of view.
    static func inView(_ node: RawNode, clip: CGRect? = nil) -> RawNode {
        var node = node
        let clip = node.role == "AXScrollArea" ? node.frame.map { clip?.intersection($0) ?? $0 } : clip
        if let clip, ["AXList", "AXTable", "AXOutline"].contains(node.role) {
            let all = node.children.count
            node.children.removeAll { ["AXRow", "AXCell"].contains($0.role) && $0.frame.map { $0.visiblePart(in: clip) == nil } == true }
            node.rowsOutOfView += all - node.children.count
        }
        node.children = node.children.map { inView($0, clip: clip) }
        return node
    }

    /// Whether the first and last row a scroll pane has made are where a list drawn after a scroll
    /// has them: in order, and the first near the pane's top or above it.
    static func isPlaced(first: CGRect?, last: CGRect?, below top: CGFloat) -> Bool {
        guard let first, let last, first.height > 0, last.height > 0 else { return false }
        return first.minY <= top + max(2 * first.height, 48) && last.maxY >= first.maxY
    }

    /// The nearest element around both elements.
    static func holder(of first: String, _ last: String, in items: [ATSPIItem]) -> ATSPIItem? {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        func around(_ path: String) -> [String] {
            var around: [String] = []
            var current = byPath[path].flatMap { byPath[$0.parent] }
            while let item = current, around.count < 500 {
                around.append(item.path)
                current = byPath[item.parent]
            }
            return around
        }
        let both = Set(around(last))
        return around(first).first(where: both.contains).flatMap { byPath[$0] }
    }

    /// The elements without children that come before the one at `path` in `holder`, the nearest
    /// first.
    static func leaves(before path: String, in holder: String, of items: [ATSPIItem]) -> [String] {
        let children = ATSPI.children(of: items)
        var leaves: [String] = []
        func visit(_ current: String, depth: Int) -> Bool {
            if current == path { return true }
            let below = children[current] ?? []
            if below.isEmpty { leaves.append(current) }
            return depth < 500 && below.contains { visit($0, depth: depth + 1) }
        }
        return visit(holder, depth: 0) ? leaves.reversed() : []
    }

    /// The element of `raw` to bring to the top to scroll a page on from `view`: the lowest that
    /// starts in its first four fifths, or else the first that starts below them; nil at the end.
    static func next(in raw: RawNode, view: CGRect) -> String? {
        var inView: (path: String, top: CGFloat)?
        var below: (path: String, top: CGFloat)?
        func visit(_ node: RawNode) {
            if let path = (node.key?.base as? ATSPIKey)?.path, let top = node.frame?.minY, node.frame?.isEmpty == false, top > view.minY + 40 {
                if top <= view.minY + view.height * 0.8 {
                    if top > inView?.top ?? 0 { inView = (path, top) }
                } else if top < below?.top ?? .infinity {
                    below = (path, top)
                }
            }
            node.children.forEach(visit)
        }
        func visitPages(_ node: RawNode) {
            if node.role == "AXWebArea" { visit(node) } else { node.children.forEach(visitPages) }
        }
        visitPages(raw)
        return (inView ?? below)?.path
    }

    /// The list an item is in: what holds the row around it, or the row it is, else what holds it;
    /// for the headers of a GTK 4 column view, the list of rows beside them.
    static func list(of path: String, in items: [ATSPIItem]) -> ATSPIItem? {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var list = byPath[path].flatMap { byPath[$0.parent] }
        var current = byPath[path]
        for _ in 0..<500 {
            guard let item = current, item.role != scrollPane else { break }
            if ATSPITree.rowRoles.contains(item.role) { list = byPath[item.parent] }
            current = byPath[item.parent]
        }
        return items.first { $0.parent == list?.path && $0.role == rowList } ?? list
    }

    /// Whether a frame is the one GTK 3 gives a row out of view, which says nothing of its place.
    static func isUntold(_ frame: CGRect?) -> Bool {
        frame.map { $0.minY <= CGFloat(Int32.min) } ?? false
    }
}

extension LinuxDesktop {
    /// The toolkit an app says it is made with, in small letters.
    static func toolkit(of place: Place) async -> String {
        await toolkit(on: place.app.bus, place.connection).lowercased()
    }

    /// Where an element is in its window now; nil when it's gone.
    static func extents(of path: String, in place: Place) async -> CGRect? {
        let isApart = !place.places.apart([path], in: place.items).isEmpty
        let coordinates = isApart ? WindowPlaces.window : place.places.coordinates
        return await box(of: path, bus: place.app.bus, coordinates: coordinates, on: place.connection)
            .map { place.places.place($0, isApart: isApart) }
    }

    /// A GTK scroll bar as it stands; nil when it doesn't say.
    static func reading(_ bar: ATSPIItem, in place: Place) async -> LinuxLists.Bar? {
        func number(_ name: String) async -> Double? {
            try? await place.connection.property(place.app.bus, bar.path, LinuxLists.value, name, timeout: ATSPI.timeout).double
        }
        async let low = number("MinimumValue")
        async let high = number("MaximumValue")
        async let position = number("CurrentValue")
        async let frame = extents(of: bar.path, in: place)
        guard let low = await low, let high = await high, let position = await position, let page = await frame?.height,
              low.isFinite, high.isFinite, position.isFinite, high >= low else { return nil }
        return LinuxLists.Bar(low: low, high: high, position: position, page: page)
    }

    /// The notice that `raw`, read from `place`, is or holds a list with items that weren't read.
    /// Only a GTK scroll bar says how high the content is, and a web list the height of the box its
    /// items are in; other apps' lists tell nothing.
    static func partialList(_ raw: RawNode, in place: Place) async -> Notice? {
        var around: RawNode?
        var panes = LinuxLists.panes(in: raw)
        if let key = raw.key?.base as? ATSPIKey, case .pane(let pane, _) = LinuxLists.scroller(around: key.path, in: place.items) {
            around = LinuxLists.around(key.path, pane: pane, bus: place.app.bus, in: place.items)
            panes.append(pane.path)
        }
        var heights: [String: CGFloat] = [:]
        if !panes.isEmpty, await toolkit(of: place) == "gtk" {
            for pane in panes {
                guard let bar = LinuxLists.verticalBar(of: pane, in: place.items), let reading = await reading(bar, in: place) else { continue }
                heights[pane] = reading.contentHeight
            }
        }
        var page: CGRect?
        if case .page(let area)? = (raw.key?.base as? ATSPIKey).map({ LinuxLists.scroller(around: $0.path, in: place.items) }) {
            page = await extents(of: area.path, in: place)
        }
        let contentHeights = LinuxLists.contentHeights(in: raw, page: page)
        return ListHint.notice(for: LinuxLists.rowsBesideHeaders(raw), around: around, scroller: { LinuxLists.known(of: $0, heights: heights) }) {
            $0.key.flatMap { contentHeights[$0] }
        }
    }
}
