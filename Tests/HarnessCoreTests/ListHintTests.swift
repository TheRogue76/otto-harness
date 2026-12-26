import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import HarnessCore
import Testing

@Suite struct ListHintTests {
    private func rows(_ count: Int, from top: CGFloat = 0, height: CGFloat = 20) -> [RawNode] {
        (0..<count).map { RawNode(role: "AXStaticText", value: "Row \($0)", frame: CGRect(x: 0, y: top + CGFloat($0) * height, width: 100, height: height)) }
    }

    private func scrolling(_ children: [RawNode]) -> RawNode {
        RawNode(role: "AXScrollArea", frame: CGRect(x: 0, y: 0, width: 100, height: 100), children: children + [RawNode(role: "AXScrollBar")])
    }

    private func content(_ height: CGFloat) -> (RawNode) -> ListHint.Scroller? {
        { $0.role == "AXScrollArea" ? .content(height: height) : nil }
    }

    @Test func aListWhoseRowsWereNotAllReadSaysSo() {
        let window = RawNode(role: "AXWindow", children: [RawNode(role: "AXGroup", children: [scrolling([RawNode(role: "AXList", children: rows(6))])])])
        #expect(ListHint.notice(for: window, scroller: content(1200))?.kind == "partialList")
    }

    @Test func aListThatWasReadWholeHasNoHint() {
        #expect(ListHint.notice(for: scrolling([RawNode(role: "AXList", children: rows(60))]), scroller: content(1200)) == nil)
        #expect(ListHint.notice(for: scrolling(rows(2)), scroller: content(60)) == nil)
        #expect(ListHint.notice(for: scrolling([RawNode(role: "AXTable", children: rows(3))])) == nil)
    }

    @Test func aPageOrATextIsReadWhole() {
        for role in ["AXWebArea", "AXTextArea"] {
            #expect(ListHint.notice(for: scrolling([RawNode(role: role, children: rows(3))]), scroller: content(5000)) == nil)
        }
    }

    @Test func theListItselfIsJudgedByWhatScrollsAroundIt() {
        let list = RawNode(role: "AXList", frame: CGRect(x: 0, y: 0, width: 100, height: 120), children: rows(6))
        let around = RawNode(role: "AXScrollArea", children: [RawNode(role: "AXList")])
        #expect(ListHint.notice(for: list, around: around, scroller: content(1200))?.kind == "partialList")
        #expect(ListHint.notice(for: list, around: around, scroller: content(130)) == nil)
        #expect(ListHint.notice(for: rows(1)[0], around: around, scroller: content(1200)) == nil)
    }

    @Test func aDevicesListSaysSoWhileItHasMoreToScrollTo() {
        let list = RawNode(role: "AXList", actions: ["scroll"], children: rows(6))
        let scroller: (RawNode) -> ListHint.Scroller? = { $0.actions.contains("scroll") ? .hidesMore(true) : nil }
        #expect(ListHint.notice(for: list, scroller: scroller)?.kind == "partialList")
        #expect(ListHint.notice(for: RawNode(role: "AXList", children: rows(6)), around: list, scroller: scroller)?.kind == "partialList")
        #expect(ListHint.notice(for: RawNode(role: "AXList", children: rows(2)), scroller: scroller) == nil)
    }

    @Test func aListTallerThanItsItemsHasMore() {
        let list = RawNode(role: "AXList", frame: CGRect(x: 0, y: 0, width: 100, height: 6000), children: rows(8))
        #expect(ListHint.notice(for: list)?.kind == "partialList")
    }

    @Test func aScrollerThatDoesNotSayItsHeightMayHaveMoreWhenItsItemsEndNearTheView() {
        let scroller: (RawNode) -> ListHint.Scroller? = { $0.role == "AXScrollArea" ? .scrolls(visible: 100) : nil }
        for count in [6, 11] {
            #expect(ListHint.notice(for: scrolling(rows(count)), scroller: scroller)?.message.contains("may have more") == true)
        }
        #expect(ListHint.notice(for: scrolling(rows(6)), scroller: content(1200))?.message.contains("may") == false)
        #expect(ListHint.notice(for: scrolling(rows(30)), scroller: scroller) == nil)
        #expect(ListHint.notice(for: scrolling(rows(2)), scroller: scroller) == nil)
        #expect(ListHint.notice(for: scrolling(rows(3, height: 45)), scroller: scroller) == nil)
    }

    @Test func aListsOwnFrameCountsOnlyWhereItIsItsContents() {
        let list = RawNode(role: "AXList", frame: CGRect(x: 0, y: 0, width: 100, height: 600), children: rows(8))
        #expect(ListHint.notice(for: list)?.kind == "partialList")
        #expect(ListHint.notice(for: list, contentHeight: { _ in nil }) == nil)
        #expect(ListHint.notice(for: list, contentHeight: { _ in 170 }) == nil)
        #expect(ListHint.notice(for: scrolling([list]), scroller: content(1200), contentHeight: { _ in nil })?.kind == "partialList")
    }
}
