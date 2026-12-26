import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import HarnessProtocol

/// Tells when what `read` returned is only part of a list that scrolls, and points to `collect`.
public enum ListHint {
    static let listRoles: Set<String> = ["AXTable", "AXOutline", "AXList", "AXCollectionView", "AXGrid", "AXOpaqueProviderGroup"]
    /// Roles whose text or page is read whole however much of it shows.
    private static let wholeRoles: Set<String> = ["AXTextArea", "AXWebArea"]

    /// What a platform knows of an element that scrolls.
    public enum Scroller: Equatable, Sendable {
        /// Its content is this high in all, in the points its frames are in.
        case content(height: CGFloat)
        /// The tree holds only what is in view, and there is more to scroll to or there isn't.
        case hidesMore(Bool)
        /// It scrolls, `visible` points of its content showing, and doesn't say how high that is.
        case scrolls(visible: CGFloat)
    }

    /// The notice that `node` is, or holds, a list some of whose items weren't read; nil when all
    /// of them were, or nothing tells. `scroller` says what is known of an element that may
    /// scroll, nil for one that doesn't or isn't known to; `around` is the nearest element around
    /// `node` that scrolls, for a read of a list itself. `contentHeight` says how high all of a
    /// list's items are together, the ones not made included: its own frame's height where that is
    /// what the frame means, and nil where the frame is only the part of the window the list fills.
    public static func notice(
        for node: RawNode, around: RawNode? = nil, scroller: (RawNode) -> Scroller? = { _ in nil },
        contentHeight: (RawNode) -> CGFloat? = { $0.frame?.height }
    ) -> Notice? {
        guard isPartial(node, contentHeight: contentHeight, scroller: scroller, depth: 0) || isPartial(node, inside: around, scroller: scroller) else { return nil }
        let isSure = !endsWithAScrollersView(node, scroller: scroller) && !endsWithAScrollersView(around, scroller: scroller)
        return Notice(
            kind: "partialList",
            message: isSure
                ? "This reads a scrolling list, and only part of its items."
                : "This reads a scrolling list that may have more items."
        )
    }

    /// Whether `node`, or something in it, scrolls without saying how high its content is.
    private static func endsWithAScrollersView(_ node: RawNode?, scroller: (RawNode) -> Scroller?) -> Bool {
        guard let node else { return false }
        if case .scrolls? = scroller(node) { return true }
        return node.children.contains { endsWithAScrollersView($0, scroller: scroller) }
    }

    /// Whether something in `node`, itself included, scrolls over items that weren't read.
    private static func isPartial(
        _ node: RawNode, contentHeight: (RawNode) -> CGFloat?, scroller: (RawNode) -> Scroller?, depth: Int
    ) -> Bool {
        guard depth < 40, !wholeRoles.contains(node.role) || depth == 0 else { return false }
        let holdsWhole = node.children.contains { wholeRoles.contains($0.role) }
        switch scroller(node) {
        case .hidesMore(true)? where !holdsWhole: return true
        case .content(let height)? where !holdsWhole && lacksItems(node, of: height): return true
        case .scrolls(let visible)? where !holdsWhole && endsWithView(node, visible): return true
        default: break
        }
        if listRoles.contains(node.role), let height = contentHeight(node), lacksItems(node, of: height) { return true }
        return node.children.contains { isPartial($0, contentHeight: contentHeight, scroller: scroller, depth: depth + 1) }
    }

    /// Whether `node` is a list inside `around`, which scrolls over items of it that weren't read.
    private static func isPartial(_ node: RawNode, inside around: RawNode?, scroller: (RawNode) -> Scroller?) -> Bool {
        guard let around, listRoles.contains(node.role) else { return false }
        switch scroller(around) {
        case .hidesMore(let more)?: return more
        case .content(let height)?: return around.children.count <= 1 && lacksItems(node, of: height)
        case .scrolls(let visible)?: return around.children.count <= 1 && endsWithView(node, visible)
        case nil: return false
        }
    }

    /// Whether the elements read inside `node` leave out more than two of their usual heights of a
    /// content `height` high.
    private static func lacksItems(_ node: RawNode, of height: CGFloat) -> Bool {
        let frames = items(of: node).compactMap(\.frame).filter { $0.height >= 1 }
        guard let top = frames.map(\.minY).min(), let bottom = frames.map(\.maxY).max() else { return false }
        let usual = frames.map(\.height).sorted()[frames.count / 2]
        return height - (bottom - top) > max(2 * usual, 48)
    }

    /// Whether the elements read inside `node`, a list of small ones, reach no further than one
    /// more view past the `visible` points that show: what a list that makes its items shortly
    /// before they scroll into view holds, and a short one that is whole.
    private static func endsWithView(_ node: RawNode, _ visible: CGFloat) -> Bool {
        let frames = items(of: node).compactMap(\.frame).filter { $0.height >= 1 }
        guard frames.count >= 4, let top = frames.map(\.minY).min(), let bottom = frames.map(\.maxY).max() else { return false }
        let usual: CGFloat = frames.map(\.height).sorted()[frames.count / 2]
        guard usual <= visible / 4 else { return false }
        let span: CGFloat = bottom - top
        return span >= visible / 2 && span <= 2 * visible + 1.5 * usual
    }

    /// The children of `node`, or of the only container in it, without its scroll bars.
    private static func items(of node: RawNode) -> [RawNode] {
        let items = node.children.filter { $0.role != "AXScrollBar" }
        guard items.count == 1, let only = items.first, !only.children.isEmpty else { return items }
        return self.items(of: only)
    }
}
