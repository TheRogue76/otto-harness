#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Where to put the mouse for a scroll of a window's main content, from what its tree tells.
public struct ScrollPlace: Equatable, Sendable {
    /// A part of a window that has more to show than fits.
    struct Area: Equatable, Sendable {
        var visible: CGRect
        var depth: Int
    }

    var areas: [Area] = []
    /// Controls whose value a wheel changes.
    var controls: [CGRect] = []

    /// The areas of `tree` that scroll upright, or sideways, and the controls that take the wheel.
    public init(_ tree: RawNode, isUpright: Bool) {
        visit(tree, clip: tree.frame ?? .infinite, isInPage: false, isUpright: isUpright, depth: 0)
    }

    private mutating func visit(_ node: RawNode, clip: CGRect, isInPage: Bool, isUpright: Bool, depth: Int) {
        let isInPage = isInPage || node.role == "AXWebArea"
        var clip = clip
        if let frame = node.frame {
            let visible = frame.intersection(clip)
            if Self.controls.contains(node.role) {
                if !visible.isEmpty { controls.append(visible) }
                return
            }
            if !visible.isEmpty, node.role == "AXScrollArea" || isInPage, Self.reachesOut(node, of: frame, isUpright: isUpright) {
                areas.append(Area(visible: visible, depth: depth))
                clip = visible
            }
        }
        for child in node.children { visit(child, clip: clip, isInPage: isInPage, isUpright: isUpright, depth: depth + 1) }
    }

    private static let controls: Set<String> = ["AXSlider", "AXIncrementor", "AXPopUpButton", "AXComboBox"]

    /// Whether there is more in a node than shows, above and below or beside: children that lie beyond its frame, or
    /// that are squeezed flat at its edge, as browsers on the Mac give those out of view, or a text of more lines
    /// than fit.
    private static func reachesOut(_ node: RawNode, of frame: CGRect, isUpright: Bool) -> Bool {
        let (low, high) = isUpright ? (frame.minY, frame.maxY) : (frame.minX, frame.maxX)
        return node.children.contains { child in
            guard child.role != "AXScrollBar", let part = child.frame else { return false }
            let (from, to, across) = isUpright ? (part.minY, part.maxY, part.width) : (part.minX, part.maxX, part.height)
            guard across > 2 else { return false }
            if to - from <= 1 { return high - low > 40 && (from <= low + 1 || to >= high - 1) }
            if from < low - 2 || to > high + 2 { return true }
            guard isUpright, child.role == "AXStaticText", let text = child.value else { return false }
            return Double(text.split(separator: "\n", omittingEmptySubsequences: false).count) * leastLine > part.height + 2 * leastLine
        }
    }

    /// How high a line of text is at least, in points.
    private static let leastLine = 10.0

    /// The area a scroll of the window is meant for: the one of which most shows, or a box in it that fills more than
    /// three quarters of it.
    var main: Area? {
        var main = areas.max { $0.visible.area < $1.visible.area }
        while let outer = main, let inner = areas.first(where: {
            $0.depth > outer.depth && $0.visible.area < outer.visible.area && $0.visible.area > outer.visible.area * 0.75 && outer.visible.contains($0.visible)
        }) { main = inner }
        return main
    }

    /// The point of the main area nearest its middle that no smaller box and no control covers, its middle when all of it is
    /// covered; nil when nothing is known to scroll.
    public var point: CGPoint? {
        guard let main else { return nil }
        let area = main.visible
        let boxes = (areas.filter { $0 != main && !$0.visible.contains(area) }.map(\.visible) + controls).map { $0.insetBy(dx: -6, dy: -6) }.filter { $0.intersects(area) }
        let middle = CGPoint(x: area.midX, y: area.midY)
        let (rows, columns) = (24, 8)
        let spots = (0..<rows * columns).map { index in
            CGPoint(
                x: area.minX + area.width * (Double(index % columns) + 0.5) / Double(columns), y: area.minY + area.height * (Double(index / columns) + 0.5) / Double(rows)
            )
        }
        func distance(_ spot: CGPoint) -> Double { hypot(spot.x - middle.x, spot.y - middle.y) }
        return ([middle] + spots).filter { spot in !boxes.contains { $0.contains(spot) } }.min { distance($0) < distance($1) } ?? middle
    }
}
