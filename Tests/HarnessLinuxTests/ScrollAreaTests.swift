import Foundation
import HarnessCore
import Testing
@testable import HarnessLinux

struct ScrollAreaTests {
    private let up = ScrollArea.Way(dx: 0, dy: 300), down = ScrollArea.Way(dx: 0, dy: -300), left = ScrollArea.Way(dx: 300, dy: 0)
    private let page = CGRect(x: 0, y: 100, width: 1000, height: 700)

    private func area(_ path: String, _ frame: CGRect, content: CGRect?, isInPage: Bool = true) -> ScrollArea {
        ScrollArea(path: path, isInPage: isInPage, frame: frame, visible: frame, content: content)
    }

    private func long(_ frame: CGRect, above: Double = 500, below: Double = 500) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY - above, width: frame.width, height: frame.height + above + below)
    }

    @Test func aFreeAreaIsScrolledAtItsMiddle() {
        let points = ScrollArea.points(in: page, avoiding: [])
        #expect(points.first == CGPoint(x: 500, y: 450))
        #expect(points.count == 2)
        #expect(hypot(points[1].x - points[0].x, points[1].y - points[0].y) >= 175)
    }

    @Test func thePointIsOverNoSmallerBox() {
        let boxes = [CGRect(x: 0, y: 120, width: 1000, height: 260), CGRect(x: 0, y: 440, width: 1000, height: 260)]
        let points = ScrollArea.points(in: page, avoiding: boxes)
        #expect(points.count == 2)
        #expect(points.allSatisfy { point in page.contains(point) && !boxes.contains { $0.contains(point) } })
        #expect((380...440).contains(points[0].y))
    }

    @Test func aFullAreaIsStillScrolledAtItsMiddle() {
        #expect(ScrollArea.points(in: page, avoiding: [page]) == [CGPoint(x: 500, y: 450)])
    }

    @Test func theLargestThatScrollsIsMeant() {
        let list = CGRect(x: 0, y: 100, width: 240, height: 700), main = CGRect(x: 240, y: 100, width: 760, height: 700)
        let map = ScrollArea.Map(areas: [area("page", page, content: page), area("list", list, content: long(list)), area("main", main, content: long(main))])
        #expect(map.main(along: up)?.path == "main")
        #expect(map.main(along: left)?.path == "page")
    }

    @Test func aBoxThatFillsAPageTakesItsPlace() {
        let box = CGRect(x: 0, y: 160, width: 1000, height: 640), small = CGRect(x: 0, y: 300, width: 1000, height: 260)
        let outer = area("page", page, content: long(page, above: 0, below: 20))
        #expect(ScrollArea.Map(areas: [outer, area("box", box, content: long(box))]).main(along: down)?.path == "box")
        let map = ScrollArea.Map(areas: [outer, area("small", small, content: long(small))], controls: [CGRect(x: 10, y: 700, width: 50, height: 20)])
        #expect(map.main(along: down)?.path == "page")
        #expect(map.boxes(in: outer, along: down) == [small, CGRect(x: 10, y: 700, width: 50, height: 20)])
    }

    @Test func anEndIsToldByWhereTheContentIs() {
        let top = area("page", page, content: long(page, above: 0)), bottom = area("page", page, content: long(page, below: 0))
        #expect([top.isAtEnd(up), top.isAtEnd(down), bottom.isAtEnd(up), bottom.isAtEnd(down)] == [true, false, false, true])
        #expect(top.scrolls(up) == true && top.scrolls(left) == false)
        #expect(area("pane", page, content: nil).isAtEnd(up) == nil)
        #expect(area("pane", page, content: long(page), isInPage: false).scrolls(left) == nil)
    }

    @Test func aPageIsMovedByWhatReachesOutOfIt() {
        var area = area("page", page, content: long(page))
        area.ends = ["bar": CGRect(x: 0, y: 100, width: 1000, height: 40), "skip": CGRect(x: 0, y: 40, width: 80, height: 20), "all": long(page)]
        let movers = area.movers(up)
        #expect(movers.map(\.path) == ["all", "skip"])
        #expect(movers.map(\.isWhole) == [true, false])
    }

    @Test func aMoveIsOneTheWayThatWasAsked() {
        typealias Standing = ScrollArea.Standing
        func at(_ y: Double) -> CGRect { CGRect(x: 0, y: y, width: 10, height: 10) }
        let start = Standing(frames: ["bar": at(0), "text": at(100)])
        #expect(Standing(frames: ["bar": at(0), "text": at(140)]).hasMoved(since: start, along: up) == true)
        #expect(Standing(frames: ["bar": at(0), "text": at(140)]).hasMoved(since: start, along: down) == nil)
        #expect(start.hasMoved(since: start, along: up) == false)
        #expect(Standing(frames: ["bar": at(0)]).hasMoved(since: start, along: up) == nil)
        #expect(Standing().hasMoved(since: Standing(), along: up) == nil)
        #expect(Standing(position: 60).hasMoved(since: Standing(position: 100), along: up) == true)
        #expect(Standing(position: 100).hasMoved(since: Standing(position: 100), along: up) == false)
    }

    @Test func aBoxInAPageIsFoundByItsContent() {
        func item(_ path: String, in parent: String, _ index: Int, role: UInt32) -> ATSPIItem {
            ATSPIItem(path: path, parent: parent, index: index, childCount: 0, interfaces: [], name: "", role: role, description: "", states: ATSPIStates(bits: 1 << ATSPIState.visible.rawValue))
        }
        func node(_ role: String, _ path: String, _ frame: CGRect, _ children: [RawNode] = []) -> RawNode {
            RawNode(key: AnyHashable(ATSPIKey(bus: ":1.5", path: path)), role: role, frame: frame, children: children)
        }
        let all = long(page), box = CGRect(x: 0, y: 300, width: 1000, height: 200), row = CGRect(x: 0, y: 310, width: 1000, height: 20)
        let items = [
            item("/web", in: "/w", 0, role: 95), item("/all", in: "/web", 0, role: 85), item("/box", in: "/all", 0, role: 85),
            item("/first", in: "/box", 0, role: 73), item("/row", in: "/box", 1, role: 73),
        ]
        let tree = node("AXWindow", "/w", CGRect(x: 0, y: 0, width: 1000, height: 800), [
            node("AXWebArea", "/web", page, [node("AXGroup", "/all", all, [node("AXGroup", "/box", box, [node("AXStaticText", "/row", row)])])]),
            node("AXSlider", "/slider", row),
        ])
        let found = ScrollArea.candidates(in: tree, items: items)
        #expect(found.containers.map(\.path) == ["/web", "/all", "/box"])
        #expect(found.containers.map(\.ends) == [["/all"], ["/box"], ["/first", "/row"]])
        #expect(found.controls == [row])
        let frames = ["/all": all, "/box": box, "/row": row, "/first": row.offsetBy(dx: 0, dy: -400)]
        let areas = found.containers.compactMap { $0.area(frames, bar: nil) }
        #expect(areas.map(\.path) == ["/web", "/box"])
        #expect(ScrollArea.Map(areas: areas).main(along: up)?.path == "/web")
    }
}
