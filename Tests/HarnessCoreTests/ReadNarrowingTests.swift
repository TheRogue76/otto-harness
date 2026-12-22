import Foundation
import Testing
@testable import HarnessCore

struct ReadNarrowingTests {
    private static let wide = ReadLimits(maxNodes: 8000, maxDepth: 80, timeBudget: 5)

    private func node(
        _ title: String, role: String = "AXGroup", subrole: String? = nil, seconds: TimeInterval = 0.001, unread: Int = 0,
        putOff: Bool = false, rowsPutOff: Int = 0, children: [RawNode] = []
    ) -> RawNode {
        var node = RawNode(key: title, role: role, subrole: subrole, title: title, children: children, unread: unread)
        node.readSeconds = seconds
        node.putOff = putOff
        node.rowsPutOff = rowsPutOff
        return node
    }

    private func outline(_ node: RawNode, depth: Int = 0) -> [String] {
        let line = "\(String(repeating: "  ", count: depth))\(node.title ?? node.role) unread \(node.unread) out of view \(node.rowsOutOfView)"
        return [line] + node.children.flatMap { outline($0, depth: depth + 1) }
    }

    @Test func aSearchReadCoversACapture() {
        #expect(Self.wide.covers(ReadLimits(maxNodes: 3000, maxDepth: 60, timeBudget: 1.5)))
        #expect(!ReadLimits(maxNodes: 3000, maxDepth: 60, timeBudget: 1.5).covers(Self.wide))
        #expect(!ReadLimits(maxNodes: 9000, maxDepth: 60, timeBudget: 9).covers(Self.wide))
    }

    @Test func aTreeWithinTheLimitsIsKeptWhole() {
        let tree = node("window", role: "AXWindow", children: [
            node("toolbar", children: [node("back", role: "AXButton"), node("forward", role: "AXButton")]),
            node("count", role: "AXStaticText"),
        ])
        let narrowed = tree.narrowed(to: Self.wide)
        #expect(outline(narrowed) == outline(tree))
        #expect(Settle.contents(of: narrowed) == Settle.contents(of: tree))
        #expect(Settle.contents(of: narrowed) != nil)
    }

    @Test func rowsPutOffAreLeftOutAndCountedAsOutOfView() {
        let table = node("table", role: "AXTable", unread: 1, rowsPutOff: 3, children: [
            node("row 1", role: "AXRow", putOff: true),
            node("row 2", role: "AXRow"),
            node("row 3", role: "AXRow"),
            node("row 4", role: "AXRow", putOff: true),
        ])
        let tree = node("window", role: "AXWindow", children: [table])
        let narrowed = tree.narrowed(to: Self.wide)
        #expect(outline(narrowed) == [
            "window unread 0 out of view 0",
            "  table unread 0 out of view 3",
            "    row 2 unread 0 out of view 0",
            "    row 3 unread 0 out of view 0",
        ])
        #expect(Settle.contents(of: tree) == nil)
        #expect(Settle.contents(of: narrowed) != nil)
    }

    @Test func rowsPutOffDontCountAgainstTheNodeLimit() {
        let table = node("table", role: "AXTable", rowsPutOff: 3, children: [
            node("row 1", role: "AXRow", putOff: true),
            node("row 2", role: "AXRow"),
            node("row 3", role: "AXRow"),
            node("row 4", role: "AXRow", putOff: true),
            node("row 5", role: "AXRow", putOff: true),
        ])
        let tree = node("window", role: "AXWindow", children: [table, node("status", role: "AXStaticText")])
        let narrowed = tree.narrowed(to: ReadLimits(maxNodes: 5, maxDepth: 80, timeBudget: 5))
        #expect(outline(narrowed) == [
            "window unread 0 out of view 0",
            "  table unread 0 out of view 3",
            "    row 2 unread 0 out of view 0",
            "    row 3 unread 0 out of view 0",
            "  status unread 0 out of view 0",
        ])
    }

    @Test func elementsAtTheDepthLimitKeepNoChildren() {
        let tree = node("window", role: "AXWindow", children: [
            node("split", children: [
                node("list", unread: 1, children: [node("item 1"), node("item 2")]),
            ]),
        ])
        let narrowed = tree.narrowed(to: ReadLimits(maxNodes: 8000, maxDepth: 2, timeBudget: 5))
        #expect(outline(narrowed) == [
            "window unread 0 out of view 0",
            "  split unread 0 out of view 0",
            "    list unread 3 out of view 0",
        ])
        #expect(Settle.contents(of: narrowed) == nil)
    }

    @Test func theNodeLimitStopsWhereTheNarrowerReadWould() {
        let tree = node("window", role: "AXWindow", children: [
            node("a", children: [node("a1"), node("a2")]),
            node("b"),
            node("c"),
        ])
        let narrowed = tree.narrowed(to: ReadLimits(maxNodes: 3, maxDepth: 80, timeBudget: 5))
        #expect(outline(narrowed) == [
            "window unread 2 out of view 0",
            "  a unread 1 out of view 0",
            "    a1 unread 0 out of view 0",
        ])
    }

    @Test func aWindowsButtonsAreKeptPastTheLimit() {
        let tree = node("window", role: "AXWindow", children: [
            node("content", children: [node("text 1"), node("text 2")]),
            node("close", role: "AXButton", subrole: "AXCloseButton"),
            node("toolbar", children: [node("share", role: "AXButton")]),
            node("zoom", role: "AXButton", subrole: "AXZoomButton"),
        ])
        let narrowed = tree.narrowed(to: ReadLimits(maxNodes: 2, maxDepth: 80, timeBudget: 5))
        #expect(outline(narrowed) == [
            "window unread 1 out of view 0",
            "  content unread 2 out of view 0",
            "  close unread 0 out of view 0",
            "  zoom unread 0 out of view 0",
        ])
    }

    @Test func timeCountsOnlyWhatTheNarrowerReadReads() {
        let tree = node("window", role: "AXWindow", seconds: 0.1, children: [
            node("a", seconds: 0.2, children: [node("deep", seconds: 5)]),
            node("b", seconds: 0.2),
            node("c", seconds: 0.6),
            node("d", seconds: 0.1),
        ])
        let narrowed = tree.narrowed(to: ReadLimits(maxNodes: 8000, maxDepth: 1, timeBudget: 1))
        #expect(outline(narrowed) == [
            "window unread 1 out of view 0",
            "  a unread 1 out of view 0",
            "  b unread 0 out of view 0",
            "  c unread 0 out of view 0",
        ])
    }

    @Test func whereTheWiderReadStoppedTheNarrowerOneStopsToo() {
        let tree = node("window", role: "AXWindow", unread: 2, children: [
            node("content", unread: 3, children: [node("text 1")]),
            node("close", role: "AXButton", subrole: "AXCloseButton"),
        ])
        let narrowed = tree.narrowed(to: ReadLimits(maxNodes: 3000, maxDepth: 60, timeBudget: 1.5))
        #expect(outline(narrowed) == outline(tree))
        #expect(Settle.contents(of: narrowed) == nil)
    }

    @Test func putOffRowsTheWiderReadDidntReachArentUnreadInTheNarrowerOne() {
        let table = node("table", role: "AXTable", unread: 2, rowsPutOff: 3, children: [
            node("row 1", role: "AXRow"),
            node("row 2", role: "AXRow", putOff: true),
        ])
        let tree = node("window", role: "AXWindow", children: [table])
        let narrowed = tree.narrowed(to: Self.wide)
        #expect(outline(narrowed) == [
            "window unread 0 out of view 0",
            "  table unread 0 out of view 3",
            "    row 1 unread 0 out of view 0",
        ])
    }
}
