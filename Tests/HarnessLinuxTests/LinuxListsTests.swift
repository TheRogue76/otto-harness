import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinux

/// An element of a made-up AT-SPI tree.
private func item(
    _ path: String, in parent: String, _ index: Int = 0, role: UInt32, childCount: Int = 0, interfaces: Set<String> = [],
    _ states: ATSPIState..., children: [String]? = nil
) -> ATSPIItem {
    ATSPIItem(
        path: path, parent: parent, index: index, childCount: childCount, interfaces: interfaces, name: "", role: role, description: "",
        states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: children
    )
}

private func node(_ role: String, _ y: CGFloat = 0, height: CGFloat = 20, path: String? = nil, _ children: [RawNode] = []) -> RawNode {
    RawNode(
        key: path.map { AnyHashable(ATSPIKey(bus: ":1.5", path: $0)) }, role: role, frame: CGRect(x: 0, y: y, width: 100, height: height), children: children
    )
}

private func rows(_ count: Int, from y: CGFloat = 0) -> [RawNode] {
    (0..<count).map { node("AXRow", y + CGFloat($0) * 20) }
}

/// A GTK window with a list view of two rows in a scroll pane beside a button.
private let window = [
    item("/w", in: "/root", role: 23, childCount: 1, .showing), item("/box", in: "/w", role: 39, childCount: 2, .showing),
    item("/button", in: "/box", 0, role: 43, .showing), item("/pane", in: "/box", 1, role: 49, childCount: 2, .showing),
    item("/list", in: "/pane", 0, role: 31, childCount: 2, .showing),
    item("/bar", in: "/pane", 1, role: 48, interfaces: [LinuxLists.value], .showing, .vertical),
    item("/r0", in: "/list", 0, role: 32, childCount: 1, .showing), item("/r1", in: "/list", 1, role: 32, childCount: 1, .showing),
    item("/t0", in: "/r0", role: 29, .showing), item("/t1", in: "/r1", role: 29, .showing),
]

struct LinuxListScrollerTests {
    private func path(_ scroller: LinuxLists.Scroller) -> [String?] {
        switch scroller {
        case .page(let page): ["page", page.path]
        case .pane(let pane, let bar): ["pane", pane.path, bar?.path]
        case .none: ["none"]
        }
    }

    @Test func aListIsScrolledByThePaneAroundItAndItsBar() {
        #expect(path(LinuxLists.scroller(around: "/t1", in: window)) == ["pane", "/pane", "/bar"])
        #expect(path(LinuxLists.scroller(around: "/list", in: window)) == ["pane", "/pane", "/bar"])
        #expect(path(LinuxLists.scroller(around: "/button", in: window)) == ["none"])
        #expect(path(LinuxLists.scroller(around: "/gone", in: window)) == ["none"])
    }

    @Test func aBarThatIsNotNeededOrGoesSidewaysIsNoBar() {
        var hidden = window
        hidden[5] = item("/bar", in: "/pane", 1, role: 48, interfaces: [LinuxLists.value], .visible, .vertical)
        #expect(path(LinuxLists.scroller(around: "/r0", in: hidden)) == ["pane", "/pane", nil])
        hidden[5] = item("/bar", in: "/pane", 1, role: 48, interfaces: [LinuxLists.value], .showing)
        #expect(path(LinuxLists.scroller(around: "/r0", in: hidden)) == ["pane", "/pane", nil])
    }

    @Test func aPageComesBeforeThePaneAroundItsBrowserTab() {
        let browser = [
            item("/w", in: "/root", role: 23, .showing), item("/pane", in: "/w", role: 49, .showing), item("/page", in: "/pane", role: 95, .showing),
            item("/ul", in: "/page", role: 31, .showing), item("/li", in: "/ul", role: 32, .showing),
        ]
        #expect(path(LinuxLists.scroller(around: "/li", in: browser)) == ["page", "/page"])
    }

    @Test func aBarMovesMostOfAPageAndKnowsItsEnds() {
        let bar = LinuxLists.Bar(low: 0, high: 1000, position: 0, page: 200)
        #expect(bar.isAtTop && !bar.isAtBottom && bar.next == 160 && bar.contentHeight == 1200)
        let end = LinuxLists.Bar(low: 0, high: 1000, position: 999.8, page: 200)
        #expect(!end.isAtTop && end.isAtBottom && end.next == 1000)
        #expect(LinuxLists.Bar(low: 0, high: 10, position: 3, page: 0).next == 4)
    }

    @Test func aBarMovesAsLittleAsShowsAnElement() {
        let bar = LinuxLists.Bar(low: 0, high: 1000, position: 300, page: 200)
        let view = CGRect(x: 0, y: 50, width: 6, height: 200)
        func position(_ y: CGFloat, height: CGFloat = 20) -> Double {
            bar.showing(CGRect(x: 0, y: y, width: 100, height: height), in: view)
        }
        #expect(position(60) == 300 && position(230) == 300)
        #expect(position(240) == 310 && position(10) == 260)
        #expect(position(-900) == 0 && position(4000) == 1000)
        #expect(position(400, height: 900) == 650 && position(-100, height: 900) == 150)
    }

    @Test func whatHoldsTwoItemsIsTheNearestAroundThemBoth() {
        #expect(LinuxLists.holder(of: "/t0", "/t1", in: window)?.path == "/list")
        #expect(LinuxLists.holder(of: "/t0", "/t0", in: window)?.path == "/r0")
        #expect(LinuxLists.holder(of: "/t0", "/gone", in: window) == nil)
    }

    @Test func whatStandsBeforeAnItemComesNearestFirst() {
        #expect(LinuxLists.leaves(before: "/t1", in: "/list", of: window) == ["/t0"])
        #expect(LinuxLists.leaves(before: "/r0", in: "/box", of: window) == ["/button"])
        #expect(LinuxLists.leaves(before: "/r0", in: "/list", of: window).isEmpty)
        #expect(LinuxLists.leaves(before: "/bar", in: "/box", of: window) == ["/t1", "/t0", "/button"])
        #expect(LinuxLists.leaves(before: "/gone", in: "/box", of: window).isEmpty)
    }

    @Test func aPageGoesOnToWhatIsMostOfItsHeightFurtherDown() {
        let view = CGRect(x: 0, y: 100, width: 500, height: 500)
        func page(_ tops: [CGFloat]) -> RawNode {
            let parts = tops.map { node("AXGroup", $0, path: "/\(Int($0))") }
            return node("AXWindow", height: 700, [node("AXButton", 450, path: "/button"), node("AXWebArea", 100, height: 500, path: "/page", parts)])
        }
        #expect(LinuxLists.next(in: page([110, 300, 480, 520, 900]), view: view) == "/480")
        #expect(LinuxLists.next(in: page([110, 900, 1200]), view: view) == "/900")
        #expect(LinuxLists.next(in: page([-300, 110]), view: view) == nil)
    }

    @Test func theListOfAnItemHoldsItsRow() {
        #expect(LinuxLists.list(of: "/t0", in: window)?.path == "/list")
        #expect(LinuxLists.list(of: "/r1", in: window)?.path == "/list")
        #expect(LinuxLists.list(of: "/button", in: window)?.path == "/box")
        #expect(LinuxLists.list(of: "/gone", in: window) == nil)
        let grid = window + [item("/cell", in: "/r1", 1, role: 56, .showing), item("/ct", in: "/cell", role: 29, .showing)]
        #expect(LinuxLists.list(of: "/ct", in: grid)?.path == "/list")
        let headed = [
            item("/grid", in: "/pane", role: 66, .showing), item("/header", in: "/grid", 0, role: 90, .showing),
            item("/title", in: "/header", role: 29, .showing), item("/rows", in: "/grid", 1, role: 31, .showing),
        ]
        #expect(LinuxLists.list(of: "/title", in: headed)?.path == "/rows")
    }

    @Test func rowsCountAsPlacedOnlyInOrderFromThePanesTop() {
        func frame(_ y: CGFloat, height: CGFloat = 22) -> CGRect { CGRect(x: 0, y: y, width: 100, height: height) }
        #expect(LinuxLists.isPlaced(first: frame(15), last: frame(763), below: 34))
        #expect(LinuxLists.isPlaced(first: frame(59), last: frame(59), below: 34))
        #expect(!LinuxLists.isPlaced(first: frame(540), last: frame(518), below: 34))
        #expect(!LinuxLists.isPlaced(first: frame(34), last: frame(0, height: 0), below: 34))
        #expect(!LinuxLists.isPlaced(first: nil, last: frame(763), below: 34))
        #expect(LinuxLists.isUntold(frame(CGFloat(Int32.min))) && !LinuxLists.isUntold(frame(-5000)) && !LinuxLists.isUntold(nil))
    }
}

struct LinuxPartialListTests {
    /// Whether the notice is given for `raw` when each pane named scrolls over the height given.
    private func isPartial(_ raw: RawNode, around: RawNode? = nil, page: CGRect? = nil, heights: [String: CGFloat] = [:]) -> Bool {
        let contentHeights = LinuxLists.contentHeights(in: raw, page: page)
        return ListHint.notice(for: LinuxLists.rowsBesideHeaders(raw), around: around, scroller: { LinuxLists.known(of: $0, heights: heights) }) {
            $0.key.flatMap { contentHeights[$0] }
        } != nil
    }

    private func pane(_ list: RawNode) -> RawNode {
        node("AXScrollArea", height: 200, path: "/pane", [node("AXGroup", height: 200, [list]), node("AXScrollBar", height: 200)])
    }

    @Test func aGTKListIsPartialByWhatItsBarScrollsOver() {
        let lazy = node("AXList", height: 200, path: "/list", rows(11))
        #expect(isPartial(pane(lazy), heights: ["/pane": 1200]))
        #expect(isPartial(node("AXWindow", height: 800, [node("AXButton"), pane(lazy)]), heights: ["/pane": 1200]))
        #expect(!isPartial(pane(lazy), heights: [:]))
        #expect(!isPartial(pane(node("AXList", height: 200, path: "/list", rows(60))), heights: ["/pane": 1200]))
    }

    @Test func aListWhollyInViewIsNotPartialThoughItFillsMoreThanItsRows() {
        let short = node("AXList", height: 200, path: "/list", rows(3))
        #expect(!isPartial(short))
        #expect(!isPartial(pane(short)))
        #expect(!isPartial(short, page: CGRect(x: 0, y: 0, width: 500, height: 500)))
    }

    @Test func aListReadByItselfGoesByThePaneAroundIt() {
        let around = LinuxLists.around("/list", pane: window[3], bus: ":1.5", in: window)
        #expect(around.children.count == 1)
        #expect(isPartial(node("AXList", height: 200, rows(11)), around: around, heights: ["/pane": 1200]))
        #expect(!isPartial(node("AXList", height: 200, rows(60)), around: around, heights: ["/pane": 1200]))
        let shared = window.filter { !["/list", "/r0", "/r1", "/t0", "/t1"].contains($0.path) } + [
            item("/view", in: "/pane", 0, role: 39, childCount: 2, .showing),
            item("/list", in: "/view", 0, role: 31, .showing), item("/other", in: "/view", 1, role: 31, .showing),
        ]
        #expect(LinuxLists.around("/list", pane: window[3], bus: ":1.5", in: shared).children.count == 2)
    }

    @Test func aGridsRowsAreMeasuredBesideItsHeaders() {
        func grid(_ count: Int) -> RawNode {
            node("AXOutline", height: 200, path: "/grid", [node("AXRow"), node("AXList", 20, height: 180, rows(count, from: 20))])
        }
        #expect(isPartial(pane(grid(10)), heights: ["/pane": 320]))
        #expect(!isPartial(pane(grid(16)), heights: ["/pane": 320]))
        let tree = window.filter { !["/list", "/r0", "/r1", "/t0", "/t1"].contains($0.path) } + [
            item("/grid", in: "/pane", 0, role: 66, childCount: 2, .showing), item("/header", in: "/grid", 0, role: 90, .showing),
            item("/list", in: "/grid", 1, role: 31, .showing),
        ]
        #expect(LinuxLists.around("/list", pane: window[3], bus: ":1.5", in: tree).children.count == 1)
    }

    @Test func aWebListThatMakesOnlySomeOfItsItemsIsPartial() {
        let page = CGRect(x: 0, y: 0, width: 500, height: 600)
        let box = node("AXList", height: 200, [node("AXGroup", height: 1200, rows(13))])
        #expect(isPartial(box, page: page))
        #expect(isPartial(node("AXList", -400, height: 1200, path: "/list", rows(13)), page: page))
        #expect(!isPartial(node("AXList", height: 200, [node("AXGroup", height: 1200, rows(60))]), page: page))
        #expect(!isPartial(node("AXList", -400, height: 1200, path: "/list", rows(60, from: -400)), page: page))
        #expect(!isPartial(node("AXWebArea", height: 600, [node("AXList", height: 300, path: "/list", rows(3))])))
        #expect(isPartial(node("AXWebArea", height: 600, [node("AXList", height: 900, path: "/list", rows(3))])))
    }

    @Test func aRowOfHeadersBesideTheListOfRowsIsNoRow() {
        let list = node("AXList", height: 40, rows(2))
        #expect(ATSPITree.withoutHeaderRows([node("AXRow"), list]).map(\.role) == ["AXGroup", "AXList"])
        #expect(ATSPITree.withoutHeaderRows(rows(2)).map(\.role) == ["AXRow", "AXRow"])
    }

    @Test func onlyRowsInTheirPaneAreInView() {
        let list = node("AXList", height: 1200, rows(60))
        let seen = LinuxLists.inView(node("AXWindow", height: 800, [node("AXScrollArea", 0, height: 200, [list])]))
        #expect(seen.children[0].children[0].children.count == 10)
        #expect(TableText.rowsOutOfView(in: seen) == 50)
        #expect(LinuxLists.inView(list, clip: CGRect(x: 0, y: 190, width: 100, height: 20)).children.count == 2)
        #expect(LinuxLists.inView(list).children.count == 60)
        let labels = node("AXScrollArea", height: 200, [node("AXGroup", height: 1200, (0..<60).map { node("AXStaticText", CGFloat($0) * 20) })])
        #expect(TableText.rowsOutOfView(in: LinuxLists.inView(labels)) == 0)
    }
}

struct OutOfViewTests {
    private func read(_ items: [ATSPIItem], from start: String = "/w", limit: Int = 100, outOfView: Bool = true) -> [String] {
        ATSPITree.select(items, from: start, limit: limit, outOfView: outOfView).map(\.path)
    }

    @Test func aWebPagesScrolledAwayItemsAreReadAndItsHiddenOnesAreNot() {
        let items = [
            item("/w", in: "/root", role: 23, childCount: 2, .showing),
            item("/page", in: "/w", 0, role: 95, childCount: 1, .showing, .visible), item("/ul", in: "/page", role: 31, childCount: 3, .showing, .visible),
            item("/l0", in: "/ul", 0, role: 32, .showing, .visible), item("/l1", in: "/ul", 1, role: 32, childCount: 1, .visible),
            item("/l1t", in: "/l1", 0, role: 116, .visible), item("/l2", in: "/ul", 2, role: 32),
            item("/other", in: "/w", 1, role: 95, childCount: 1, .visible), item("/ot", in: "/other", role: 116, .visible),
        ]
        #expect(Set(read(items)) == ["/w", "/page", "/ul", "/l0", "/l1", "/l1t"])
        #expect(Set(read(items, outOfView: false)) == ["/w", "/page", "/ul", "/l0"])
        #expect(Set(read(items, from: "/ul")) == ["/ul", "/l0", "/l1", "/l1t"])
        let seen = ATSPITree.assemble(items, chosen: ATSPITree.select(items, from: "/ul", limit: 100), bus: ":1.5", from: "/ul", extras: [:])
        #expect(seen?.rowsOutOfView == 1 && seen?.unread == 0)
    }

    @Test func whatIsOutOfViewComesAfterWhatShowsAndCountsAsUnreadPastTheLimit() {
        let items = [item("/page", in: "/w", role: 95, childCount: 4, .showing)]
            + (0..<3).map { item("/g\($0)", in: "/page", $0, role: 32, .visible) } + [item("/last", in: "/page", 3, role: 32, .showing)]
        let chosen = ATSPITree.select(items, from: "/page", limit: 3, outOfView: true)
        #expect(chosen.map(\.path) == ["/page", "/last", "/g0"])
        let root = ATSPITree.assemble(items, chosen: chosen, bus: ":1.5", from: "/page", extras: [:], outOfView: true)
        #expect(root?.unread == 2)
        #expect(root?.children.count == 2)
    }

    @Test func aListThatManagesItsRowsKeepsThoseOutOfView() {
        let items = [
            item("/w", in: "/root", role: 23, childCount: 2, .showing), item("/list", in: "/w", 0, role: 31, childCount: 2, .showing, .managesDescendants),
            item("/q0", in: "/list", 0, role: 32, childCount: 1, .showing), item("/q1", in: "/list", 1, role: 32),
            item("/icon", in: "/q0", 0, role: 43), item("/hidden", in: "/w", 1, role: 43),
        ]
        #expect(Set(read(items)) == ["/w", "/list", "/q0", "/q1"])
    }

    @Test func anElementWithoutAPlaceIsLeftOutUnlessItShows() {
        let away = item("/r", in: "/l", role: 32, .visible), hidden = item("/r", in: "/l", role: 32)
        let nowhere = CGRect(x: CGFloat(Int32.min), y: CGFloat(Int32.min), width: 100, height: 20)
        #expect(!ATSPITree.hasPlace(away, frame: nowhere) && !ATSPITree.hasPlace(hidden, frame: nowhere))
        #expect(ATSPITree.hasPlace(item("/r", in: "/l", role: 56, .showing), frame: nowhere))
        #expect(ATSPITree.hasPlace(away, frame: .zero) && !ATSPITree.hasPlace(hidden, frame: .zero))
        #expect(ATSPITree.hasPlace(hidden, frame: CGRect(x: 0, y: 900, width: 100, height: 20)))
        #expect(ATSPITree.hasPlace(away, frame: nil) && !ATSPITree.hasPlace(hidden, frame: nil))
    }
}

struct StaleCacheTests {
    @Test func aListWhoseRowsLeftAndCameIsNotWhole() {
        #expect(ATSPI.incomplete(window.map { $0.path == "/bar" || $0.path.hasPrefix("/r") ? withoutChildren($0) : $0 }).isEmpty)
        var scrolled = window.map { $0.path == "/bar" || $0.path.hasPrefix("/r") ? withoutChildren($0) : $0 }
        scrolled[7].index = 0
        #expect(ATSPI.incomplete(scrolled).map(\.path) == ["/list"])
        scrolled[7].index = 7
        #expect(ATSPI.incomplete(scrolled).map(\.path) == ["/list"])
        scrolled[7].index = -1
        #expect(ATSPI.incomplete(scrolled).map(\.path) == ["/list"])
    }

    @Test func whatAWalkFoundTakesThePlaceOfWhatTheCacheHad() {
        let list = window[4], bar = window[5]
        let walked = [
            [item("/list", in: "", role: 31, childCount: 2, .showing, children: ["/r1", "/r2"]), item("/r1", in: "/list", 0, role: 32, .showing, children: []),
             item("/r2", in: "/list", 1, role: 32, .showing, children: [])],
            [item("/bar", in: "", role: 48, childCount: 1, .showing, children: ["/slider"]), item("/slider", in: "/bar", 0, role: 39, .showing, children: [])],
        ]
        let merged = ATSPI.merged(window, gaps: [list, bar], walked: walked)
        #expect(!merged.contains { ["/r0", "/t0", "/t1"].contains($0.path) })
        let children = ATSPI.children(of: merged)
        #expect(children["/pane"] == ["/list", "/bar"])
        #expect(children["/list"] == ["/r1", "/r2"] && children["/bar"] == ["/slider"])
    }

    @Test func aWalkThatFoundNothingLeavesWhatTheCacheHad() {
        #expect(Set(ATSPI.merged(window, gaps: [window[4]], walked: [[]]).map(\.path)) == Set(window.map(\.path)))
    }

    private func withoutChildren(_ item: ATSPIItem) -> ATSPIItem {
        var item = item
        item.childCount = window.filter { $0.parent == item.path }.count
        return item
    }
}

struct StoppedCollectTests {
    /// A list that stops the agent after a number of scrolls.
    private final class LongList {
        var position: Int
        var scrolls = 0
        let stopsAfter: Int

        init(at position: Int, stopsAfter: Int) {
            self.position = position
            self.stopsAfter = stopsAfter
        }

        func read() -> RawNode {
            RawNode(role: "AXList", children: (position..<(position + 10)).map { RawNode(role: "AXRow", title: "Item \($0)") })
        }

        func move(by rows: Int) {
            scrolls += 1
            position += rows
        }
    }

    private let params = CollectMethod.Params(target: Target(app: "Fixture"), item: ElementSelector(role: "row"))

    @Test func aStopEndsTheWayToTheTop() async throws {
        let list = LongList(at: 10_000, stopsAfter: 3)
        let collector = try await CollectService.collector(params, memory: "stopped going up")
        let error = await #expect(throws: RPCError.self) {
            _ = try await CollectService.start(params, with: collector, read: { list.read() }, up: { _ in
                list.move(by: -5)
                return .asked
            }, aborted: { list.scrolls >= list.stopsAfter })
        }
        #expect(error?.code == RPCErrorCode.stoppedByUser && list.scrolls == 3)
    }

    @Test func aStopEndsTheReadingToTheEnd() async throws {
        let list = LongList(at: 0, stopsAfter: 4)
        var collector = try await CollectService.collector(params, memory: "stopped going down")
        collector.max = .max
        let error = await #expect(throws: RPCError.self) {
            _ = try await collector.run(read: { list.read() }, scroll: { _ in
                list.move(by: 5)
                return true
            }, aborted: { list.scrolls >= list.stopsAfter }, pause: { _ in })
        }
        #expect(error?.code == RPCErrorCode.stoppedByUser && list.scrolls == 4)
    }
}

struct HeldTextTests {
    private let text: Set<String> = ["org.a11y.atspi.Text"]

    @Test func onlyNamelessElementsWithoutChildrenAreAskedForTheTextTheyHold() {
        var named = item("/named", in: "/page", role: 85, interfaces: text)
        named.name = "Total"
        let items = [
            item("/page", in: "/w", role: 95, childCount: 9, interfaces: text), item("/article", in: "/page", role: 109, interfaces: text), named,
            item("/div", in: "/page", role: 85, childCount: 1, interfaces: text), item("/box", in: "/page", role: 85),
            item("/p", in: "/page", role: 73, interfaces: text), item("/entry", in: "/page", role: 79, interfaces: text),
            item("/typed", in: "/page", role: 85, interfaces: text, .editable),
            item("/secret", in: "/page", role: 40, childCount: 1, interfaces: text), item("/inner", in: "/secret", role: 85, interfaces: text),
        ]
        #expect(ATSPITree.holdingText(items, in: items) == ["/article"])
    }

    @Test func whatStandsForOtherElementsIsNoText() {
        #expect(ATSPITree.ownText(" Order 1\u{FFFC} ") == "Order 1")
        #expect(ATSPITree.ownText("\u{FFFC}\n") == nil)
    }

    @Test func heldTextNamesAnElementWithoutAName() {
        let article = item("/article", in: "/page", role: 109, interfaces: text)
        #expect(ATSPITree.makeNode(article, bus: ":1.5", extras: .init(held: "Order 1"))?.title == "Order 1")
        #expect(ReadText.text(of: ATSPITree.makeNode(article, bus: ":1.5", extras: .init(held: "Order 1")) ?? RawNode(role: "AXGroup")) == "Order 1")
        #expect(ATSPITree.makeNode(article, bus: ":1.5", extras: .init(held: "\u{FFFC}"))?.title == nil)
    }
}

struct PointInViewTests {
    @Test func theHolderIsThePaneOrPageAroundIt() {
        #expect(LinuxLists.holder(of: "/t1", in: window) == "/pane" && LinuxLists.holder(of: "/button", in: window) == nil)
    }

    @Test func aMenuInsideAPaneIsNotHeldByIt() {
        let items = window + [
            item("/menu", in: "/r0", role: 33, childCount: 1, .showing), item("/choice", in: "/menu", role: 35, .showing),
        ]
        #expect(LinuxLists.holder(of: "/choice", in: items) == nil)
    }

    @Test func theMouseGoesToThePartThatShows() {
        let view = CGRect(x: 0, y: 100, width: 200, height: 100)
        #expect(LinuxLists.middle(of: CGRect(x: 0, y: 120, width: 200, height: 20), isShowing: true, in: view) == CGPoint(x: 100, y: 130))
        #expect(LinuxLists.middle(of: CGRect(x: 0, y: 180, width: 200, height: 800), isShowing: true, in: view) == CGPoint(x: 100, y: 190))
        #expect(LinuxLists.middle(of: CGRect(x: 0, y: 40, width: 200, height: 20), isShowing: true, in: view) == nil)
        #expect(LinuxLists.middle(of: CGRect(x: 0, y: 120, width: 200, height: 20), isShowing: false, in: view) == nil)
        #expect(LinuxLists.middle(of: CGRect(x: 0, y: 900, width: 20, height: 20), isShowing: true, in: nil) == CGPoint(x: 10, y: 910))
    }

    @Test func whatIsOutOfViewIsReadUnlessSomethingInViewIsNamedSo() {
        func hits(_ label: String) -> [ElementSearch.Hit] {
            let root = RawNode(role: "AXButton", title: label, frame: CGRect(x: 0, y: 0, width: 10, height: 10))
            return ElementSearch.search(root, for: ElementSelector(text: "Attach"), clip: CGRect(x: 0, y: 0, width: 100, height: 100), limit: 5)
        }
        let attach = ElementSelector(text: "Attach")
        #expect(LinuxDesktop.namesOneInView(attach, hits: hits("attach")) && !LinuxDesktop.namesOneInView(attach, hits: hits("Attach a file")))
        #expect(!LinuxDesktop.namesOneInView(attach, hits: []) && !LinuxDesktop.namesOneInView(ElementSelector(identifier: "x"), hits: []))
    }
}
