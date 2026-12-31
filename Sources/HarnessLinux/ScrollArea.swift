#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore

/// A part of a window that scrolls, as far as the tree tells.
struct ScrollArea: Equatable {
    /// Which way what an area shows moves: up and left for a positive distance, as a scroll says it.
    struct Way: Equatable {
        var dx: Double
        var dy: Double

        /// The longer of the two, with the sign it has.
        var distance: Double { isUpright ? dy : dx }
        var isUpright: Bool { dy.magnitude >= dx.magnitude }

        /// The limits of a frame along it.
        func limits(_ frame: CGRect) -> (low: Double, high: Double) {
            isUpright ? (frame.minY, frame.maxY) : (frame.minX, frame.maxX)
        }
    }

    var path: String
    /// Whether it is a web page or a box in one, whose elements keep their identity as they move.
    var isInPage: Bool
    var frame: CGRect
    /// The part of it that shows.
    var visible: CGRect
    /// What it scrolls over, as far as its first and last children or its scroll bar tell; nil when they don't.
    var content: CGRect?
    /// The children in a page that tell, each with its place.
    var ends: [String: CGRect] = [:]

    /// The children to move the content of a page by, the longest along `way` first: those that reach out of the area,
    /// which nothing that stays put as the page scrolls does. One that `isWhole` is longer than the area.
    func movers(_ way: Way) -> [(path: String, isWhole: Bool)] {
        func length(_ frame: CGRect) -> Double { way.limits(frame).high - way.limits(frame).low }
        let outer = way.limits(frame)
        return ends.filter { way.limits($0.value).low < outer.low - 2 || way.limits($0.value).high > outer.high + 2 }
            .sorted { (length($0.value), $1.key) > (length($1.value), $0.key) }.map { ($0.key, length($0.value) > length(frame)) }
    }

    /// Whether there is more than fits along `way`; nil when that isn't told.
    func scrolls(_ way: Way) -> Bool? {
        guard let content, isInPage || way.isUpright else { return nil }
        let (inner, outer) = (way.limits(content), way.limits(frame))
        return inner.low < outer.low - 2 || inner.high > outer.high + 2
    }

    /// Whether nothing more comes along `way`; nil when that isn't told.
    func isAtEnd(_ way: Way) -> Bool? {
        guard let content, isInPage || way.isUpright else { return nil }
        let (inner, outer) = (way.limits(content), way.limits(frame))
        return way.distance > 0 ? inner.low >= outer.low - 1 : inner.high <= outer.high + 1
    }

    /// Whether at least two of `frames`, of elements in it, lie past its edge along `way`. One alone may be a thing a page
    /// keeps out of sight, such as a link for screen readers.
    func isPassed(by frames: [CGRect], along way: Way) -> Bool {
        let outer = way.limits(frame)
        return frames.filter { frame in
            guard frame.width > 2, frame.height > 2, !LinuxLists.isUntold(frame) else { return false }
            return way.distance > 0 ? way.limits(frame).low < outer.low - 2 : way.limits(frame).high > outer.high + 2
        }.count > 1
    }

    /// Where a scroll bar and elements of an area stand at a moment.
    struct Standing: Equatable {
        var position: Double?
        var frames: [String: CGRect] = [:]

        /// Whether it has moved along `way` since `start`; nil when something else changed or nothing says.
        func hasMoved(since start: Standing, along way: Way) -> Bool? {
            if let before = start.position, let position {
                return (before - position).magnitude < 0.5 ? false : (before - position > 0) == (way.distance > 0) ? true : nil
            }
            guard !start.frames.isEmpty, frames.count == start.frames.count else { return nil }
            let shifts = start.frames.compactMap { path, frame in frames[path].map { way.limits($0).low - way.limits(frame).low } }
            if shifts.contains(where: { $0.magnitude >= 1 && ($0 > 0) == (way.distance > 0) }) { return true }
            return shifts.allSatisfy { $0.magnitude < 1 } ? false : nil
        }
    }

    /// Whether it is a smaller one that leaves less than a quarter of `outer` free.
    private func fills(_ outer: ScrollArea) -> Bool {
        let (own, all) = (visible.area, outer.visible.area)
        return own < all && own > all * 0.75 && outer.visible.contains(visible.insetBy(dx: 1, dy: 1))
    }

    /// The areas of a window, the outer before the ones in them, and what else takes the wheel for itself.
    struct Map: Equatable {
        var areas: [ScrollArea] = []
        /// Controls whose value a wheel changes.
        var controls: [CGRect] = []

        /// The area a scroll of the window along `way` is meant for: the one of which most shows, among those that have more
        /// to show that way when any has. A box that fills nearly all of it takes its place.
        func main(along way: Way) -> ScrollArea? {
            let known = areas.filter { $0.scrolls(way) == true }
            let open = known.isEmpty ? areas.filter { $0.scrolls(way) == nil } : known
            var main = (open.isEmpty ? areas : open).reduce(nil as ScrollArea?) { $1.visible.area > $0?.visible.area ?? 0 ? $1 : $0 }
            while let outer = main, let inner = known.first(where: { $0.fills(outer) }) { main = inner }
            return main
        }

        /// The areas other than `main` that may scroll along `way` themselves.
        func inner(than main: ScrollArea, along way: Way) -> Set<String> {
            Set(areas.filter { $0.path != main.path && $0.scrolls(way) != false && !$0.visible.contains(main.visible) }.map(\.path))
        }

        /// What in `main` takes the wheel instead of it: smaller boxes that scroll along `way`, and controls.
        func boxes(in main: ScrollArea, along way: Way) -> [CGRect] {
            let inner = areas.filter { $0.path != main.path && $0.scrolls(way) != false && !$0.visible.contains(main.visible) }.map(\.visible)
            return (inner + controls).compactMap { $0.visiblePart(in: main.visible) }
        }
    }

    /// Up to two points to put the mouse at to scroll `area`, the best first: over none of `boxes` with some room around,
    /// and as near its middle as that allows; the second one a quarter of its height away or more. Its middle when the boxes leave
    /// no room.
    static func points(in area: CGRect, avoiding boxes: [CGRect]) -> [CGPoint] {
        let middle = CGPoint(x: area.midX, y: area.midY)
        let rows = 24, columns = 8
        var spots = [middle]
        for row in 0..<rows {
            for column in 0..<columns {
                spots.append(CGPoint(
                    x: area.minX + area.width * (Double(column) + 0.5) / Double(columns), y: area.minY + area.height * (Double(row) + 0.5) / Double(rows)
                ))
            }
        }
        func room(_ point: CGPoint) -> Double {
            boxes.reduce(min(16, min(area.width, area.height) / 4)) { room, box in
                let x = max(box.minX - point.x, point.x - box.maxX), y = max(box.minY - point.y, point.y - box.maxY)
                return min(room, max(x, y))
            }
        }
        func distance(_ point: CGPoint, _ other: CGPoint) -> Double { hypot(point.x - other.x, point.y - other.y) }
        let free = spots.map { (point: $0, room: room($0)) }.filter { $0.room > 2 }
        func best(_ among: [(point: CGPoint, room: Double)]) -> CGPoint? {
            among.max { one, other in
                one.room == other.room ? distance(one.point, middle) > distance(other.point, middle) : one.room < other.room
            }?.point
        }
        guard let first = best(free) else { return [middle] }
        return [first, best(free.filter { distance($0.point, first) >= area.height / 4 })].compactMap(\.self)
    }

    /// The children whose places tell how far a container's content reaches: the first two and the last two that aren't
    /// hidden, and the one that holds the most, as `sizes` has it; pages often have bars that stay put around that one.
    static func ends(of children: [ATSPIItem], sizes: [String: Int] = [:]) -> [String] {
        let shown = children.filter { $0.states.contains(.visible) || $0.states.contains(.showing) }.map(\.path)
        guard shown.count > 4 else { return shown }
        let ends = Array(shown.prefix(2) + shown.suffix(2))
        guard let fullest = shown.max(by: { sizes[$0] ?? 0 < sizes[$1] ?? 0 }), sizes[fullest] ?? 0 > 0, !ends.contains(fullest) else { return ends }
        return ends + [fullest]
    }

    /// How many elements are below each of those that have children.
    static func sizes(_ children: [String: [String]]) -> [String: Int] {
        var order: [String] = [], queue = Array(children.keys.filter { $0 == ATSPI.root }), seen: Set<String> = [ATSPI.root]
        while let next = queue.popLast() {
            order.append(next)
            queue += (children[next] ?? []).filter { seen.insert($0).inserted }
        }
        var sizes: [String: Int] = [:]
        for path in order.reversed() { sizes[path] = (children[path] ?? []).reduce(0) { $0 + 1 + (sizes[$1] ?? 0) } }
        return sizes
    }

    /// Up to `most` elements from all over the one at `path`, in the page's order, without what is in those `outside`.
    static func samples(of path: String, outside: Set<String>, in items: [ATSPIItem], most: Int = 48) -> [String] {
        let children = ATSPI.children(of: items)
        let hidden = Set(items.filter { !$0.states.contains(.visible) && !$0.states.contains(.showing) }.map(\.path))
        var found: [String] = [], queue = [path], seen: Set<String> = [path]
        while let next = queue.popLast() {
            let below = (children[next] ?? []).filter { !outside.contains($0) && !hidden.contains($0) && seen.insert($0).inserted }
            if below.isEmpty, next != path { found.append(next) }
            queue += below.reversed()
        }
        guard found.count > most else { return found }
        return (0..<most).map { found[$0 * (found.count - 1) / (most - 1)] }
    }

    /// The containers of `tree` that may scroll, each with the children that tell, for at most `limit` in web pages; and
    /// the controls a wheel changes.
    static func candidates(in tree: RawNode, items: [ATSPIItem], limit: Int = 400) -> (containers: [Candidate], controls: [CGRect]) {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let children = ATSPI.children(of: items), sizes = sizes(children)
        var found: [Candidate] = [], controls: [CGRect] = []
        func visit(_ node: RawNode, clip: CGRect, isInPage: Bool) {
            guard let frame = node.frame, let path = (node.key?.base as? ATSPIKey)?.path else {
                return node.children.forEach { visit($0, clip: clip, isInPage: isInPage) }
            }
            let isInPage = isInPage || node.role == "AXWebArea"
            var clip = clip
            if node.role == "AXScrollArea" || (isInPage && !node.children.isEmpty && found.count < limit), let part = frame.visiblePart(in: clip) {
                let ends = isInPage ? ends(of: (children[path] ?? []).compactMap { byPath[$0] }, sizes: sizes) : []
                found.append(Candidate(path: path, isInPage: isInPage, isPage: node.role == "AXWebArea", frame: frame, visible: part, ends: ends))
                if ["AXScrollArea", "AXWebArea"].contains(node.role) { clip = part }
            } else if ["AXSlider", "AXIncrementor", "AXPopUpButton", "AXComboBox"].contains(node.role) {
                controls.append(frame)
            }
            node.children.forEach { visit($0, clip: clip, isInPage: isInPage) }
        }
        visit(tree, clip: tree.frame ?? .infinite, isInPage: false)
        return (found, controls)
    }

    /// A container that may scroll.
    struct Candidate: Equatable {
        var path: String
        var isInPage: Bool
        /// Whether it is the page itself.
        var isPage: Bool
        var frame: CGRect
        var visible: CGRect
        /// The children whose places tell.
        var ends: [String]

        /// The area it is, with where the children that tell are and what a scroll bar says of a pane; nil for a part of a page
        /// that holds all it has.
        func area(_ frames: [String: CGRect], bar: LinuxLists.Bar?) -> ScrollArea? {
            var area = ScrollArea(path: path, isInPage: isInPage, frame: frame, visible: visible)
            if let bar {
                area.content = CGRect(x: frame.minX, y: frame.minY - (bar.position - bar.low), width: frame.width, height: frame.height + bar.high - bar.low)
            } else if isInPage {
                area.ends = frames.filter { ends.contains($0.key) && $0.value.width > 2 && $0.value.height > 2 && !LinuxLists.isUntold($0.value) }
                let parts = area.ends.values
                area.content = parts.dropFirst().reduce(parts.first ?? frame) { $0.union($1) }
                if !isPage, area.scrolls(.init(dx: 0, dy: 1)) == false, area.scrolls(.init(dx: 1, dy: 0)) == false { return nil }
            }
            return area
        }
    }
}
