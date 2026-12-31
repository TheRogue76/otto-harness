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

    private func item(_ path: String, in parent: String, _ index: Int = 0, isHidden: Bool = false) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: index, childCount: 0, interfaces: [], name: "", role: 39, description: "",
            states: ATSPIStates(bits: isHidden ? 0 : 1 << ATSPIState.visible.rawValue), children: nil
        )
    }

    /// A page with a link, two bars, a long middle part of `rows` rows, a box of its own and two more bars.
    private func barredPage(rows: Int) -> [ATSPIItem] {
        let parts = ["link", "bar", "menu", "middle", "box", "cookies", "chat"].enumerated().map { item($1, in: "page", $0) }
        return [item("page", in: ATSPI.root)] + parts + (0..<rows).map { item("row\($0)", in: "middle", $0) } + (0..<9).map { item("line\($0)", in: "box", $0) }
    }

    @Test func thePartThatHoldsTheMostTellsOfThePageToo() {
        let items = barredPage(rows: 60), children = ATSPI.children(of: items)
        let sizes = ScrollArea.sizes(children), parts = items.filter { $0.parent == "page" }
        #expect(sizes["middle"] == 60 && sizes["page"] == 76)
        #expect(ScrollArea.ends(of: parts, sizes: sizes) == ["link", "bar", "cookies", "chat", "middle"])
        #expect(ScrollArea.ends(of: parts) == ["link", "bar", "cookies", "chat"])
        #expect(ScrollArea.ends(of: Array(parts.prefix(3)), sizes: sizes) == ["link", "bar", "menu"])
    }

    @Test func samplesAreFromAllOverThePageAndNotFromItsBoxes() {
        let samples = ScrollArea.samples(of: "page", outside: ["box"], in: barredPage(rows: 200) + [item("gone", in: "page", 9, isHidden: true)], most: 10)
        #expect(samples.count == 10 && samples.first == "link" && samples.last == "chat")
        #expect(samples.filter { $0.hasPrefix("row") }.count >= 7)
        #expect(!samples.contains { $0.hasPrefix("line") || $0 == "gone" })
        #expect(ScrollArea.samples(of: "page", outside: ["middle", "box"], in: barredPage(rows: 200)) == ["link", "bar", "menu", "cookies", "chat"])
    }

    @Test func whatLiesPastTheEdgeShowsThatThereIsMore() {
        let row = CGRect(x: 0, y: 900, width: 300, height: 20), shown = CGRect(x: 0, y: 300, width: 300, height: 20)
        let whole = area("page", page, content: page)
        #expect(whole.isPassed(by: [shown, row, row], along: down))
        #expect(!whole.isPassed(by: [shown, row, row], along: up))
        #expect(!whole.isPassed(by: [shown, row, CGRect(x: 0, y: 950, width: 1, height: 1)], along: down))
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

    @Test func aScrollRightAfterAnotherGoesOnFromWhereThatOneWent() {
        typealias Asked = LinuxDesktop.WindowScroll.Asked
        let now = ContinuousClock.now, down = ScrollArea.Way(dx: 0, dy: -300), up = ScrollArea.Way(dx: 0, dy: 300)
        let last = Asked(target: CGPoint(x: 12, y: -379), way: down, at: now)
        func target(from y: Double, by way: ScrollArea.Way, after last: Asked?, later: Duration = .milliseconds(700)) -> Double {
            Asked.target(from: CGPoint(x: 12, y: y), by: way, after: last, now: now + later).y
        }
        #expect(target(from: -79, by: down, after: nil) == -379)
        #expect(target(from: -79, by: down, after: last) == -679)
        #expect(target(from: -379, by: down, after: last) == -679)
        #expect(target(from: -500, by: down, after: last) == -800)
        #expect(target(from: -79, by: down, after: last, later: .seconds(2)) == -379)
        #expect(target(from: -379, by: up, after: last) == -79)
    }
}
