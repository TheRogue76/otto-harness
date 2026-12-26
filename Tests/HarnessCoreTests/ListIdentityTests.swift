#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

/// A list of texts that shows `height` of them at a time and moves `step` further on each scroll.
private final class TextList {
    /// How the elements of the list are told apart.
    enum Keys {
        /// Every item keeps its element.
        case own
        /// An element is made anew on every read.
        case fresh
        /// The elements that leave at the top are used again at the bottom.
        case recycled
        /// Elements have nothing to tell them apart.
        case none
    }

    var texts: [String]
    let height: Int
    let step: Int
    let keys: Keys
    var position = 0
    var reads = 0

    init(_ texts: [String], height: Int = 4, step: Int = 3, keys: Keys) {
        self.texts = texts
        self.height = height
        self.step = step
        self.keys = keys
    }

    func read() -> RawNode {
        reads += 1
        let shown = position..<min(texts.count, position + height)
        return RawNode(role: "AXList", children: shown.map { index in
            let key: String? = switch keys {
            case .own: "item \(index)"
            case .fresh: "read \(reads) item \(index)"
            case .recycled: "cell \(index % height)"
            case .none: nil
            }
            return RawNode(key: key.map { AnyHashable($0) }, role: "AXGroup", children: [RawNode(role: "AXStaticText", value: texts[index])])
        })
    }

    func scroll() -> Bool {
        position = max(0, min(texts.count - height, position + step))
        return true
    }
}

struct ListIdentityTests {
    private func collector(max: Int = 500) -> Collector {
        Collector(selector: ElementSelector(role: "group"), key: nil, max: max, until: nil, deadline: .distantFuture, seen: .init())
    }

    private func texts(_ list: TextList, with collector: inout Collector) async throws -> [String] {
        try await collector.run(read: { list.read() }, scroll: { _ in list.scroll() }, pause: { _ in }).items.map(\.text)
    }

    @Test(arguments: [TextList.Keys.own, .fresh, .recycled, .none])
    fileprivate func identicalRowsAreEachGivenAndNoneTwice(keys: TextList.Keys) async throws {
        let expected = ["Milk", "Bread", "Milk", "Eggs", "Milk", "Milk", "Tea", "Bread", "Rice", "Milk", "Salt", "Oats", "Oats"]
        var collector = collector()
        #expect(try await texts(TextList(expected, keys: keys), with: &collector) == expected)
    }

    @Test func aTextWhoseLinesBreakElsewhereLaterIsTheSameItem() async throws {
        let list = TextList((1...9).map { "User \($0)\nPost \($0) says hello" }, keys: .fresh)
        var collector = collector()
        let items = try await collector.run(read: {
            let root = list.read()
            if list.reads > 1 { list.texts = list.texts.map { $0.replacingOccurrences(of: "\n", with: " ") } }
            return root
        }, scroll: { _ in list.scroll() }, pause: { _ in }).items
        #expect(items.count == 9)
    }

    @Test func rowsThatAreAllTheSameAreCountedByTheirElements() async throws {
        let expected = Array(repeating: "Milk", count: 11)
        for keys in [TextList.Keys.own, .recycled] {
            var collector = collector()
            #expect(try await texts(TextList(expected, keys: keys), with: &collector) == expected)
        }
    }

    @Test func carryingOnGivesTheRestWithoutRepeats() async throws {
        let expected = ["Milk", "Bread", "Milk", "Eggs", "Milk", "Milk", "Tea", "Bread", "Rice", "Milk", "Salt", "Oats", "Oats"]
        let list = TextList(expected, keys: .own)
        var first = collector(max: 5)
        var all = try await texts(list, with: &first)
        #expect(all == Array(expected.prefix(5)))
        var second = collector()
        second.seen = first.seen
        all += try await texts(list, with: &second)
        #expect(all == expected)
    }

    private func texts(_ reads: [[(String, Int)]]) async throws -> [String] {
        var next = 0
        var collector = collector()
        let page: () -> RawNode = {
            let items = reads[min(next, reads.count - 1)]
            next += 1
            return RawNode(role: "AXList", children: items.map { text, key in
                RawNode(key: key, role: "AXGroup", children: [RawNode(role: "AXStaticText", value: text)])
            })
        }
        return try await collector.run(read: page, scroll: { _ in true }, pause: { _ in }).items.map(\.text)
    }

    @Test func aListPutInAnotherOrderGivesNothingTwice() async throws {
        let (a, b, c, d) = (("A", 1), ("B", 2), ("C", 3), ("D", 4))
        #expect(try await texts([[a, b, c, d], [d, a, b, c]]) == ["A", "B", "C", "D"])
        #expect(try await texts([[a, b, c, d], [d, c, b, a, ("E", 5)]]) == ["A", "B", "C", "D", "E"])
        #expect(try await texts([[a, b, c, d], [("E", 5), d, a, b, c], [c, ("E", 5), b, ("F", 6), a, d]]) == ["A", "B", "C", "D", "E", "F"])
        #expect(try await texts([[a, ("M", 7), b, ("M", 8)], [b, ("M", 8), ("M", 7), a, ("M", 9)]]) == ["A", "M", "B", "M", "M"])
    }

    @Test func elementsUsedAgainForOtherItemsAreNotAnotherOrder() async throws {
        let before = [("Ad", 0), ("Post 1", 1), ("Post 2", 2), ("Post 3", 3)]
        #expect(try await texts([before, [("Post 3", 3), ("Ad", 0), ("Post 4", 1), ("Post 5", 2)]])
            == ["Ad", "Post 1", "Post 2", "Post 3", "Ad", "Post 4", "Post 5"])
    }

    @Test func rowsOfTwoTablesWithTheSamePositionsAreAllGiven() async throws {
        func table(_ name: String) -> RawNode {
            RawNode(key: name, role: "AXTable", children: (0..<2).map { (index: Int) in
                RawNode(key: "\(name) \(index)", role: "AXRow", children: [
                    RawNode(role: "AXCell", children: [RawNode(role: "AXStaticText", value: "\(name) \(index)")]),
                ], index: index)
            })
        }
        let page = RawNode(role: "AXWebArea", children: [table("Fruit"), table("Bread")])
        var collector = Collector(selector: ElementSelector(role: "row"), key: nil, max: 500, until: nil, deadline: .distantFuture, seen: .init())
        let outcome = try await collector.run(read: { page }, scroll: { _ in true }, pause: { _ in })
        #expect(outcome.items.map(\.text) == ["Fruit 0", "Fruit 1", "Bread 0", "Bread 1"])
    }
}

struct FiniteFrameTests {
    private let window = CGRect(x: 100, y: 100, width: 400, height: 300)

    @Test func anElementOutsideTheWindowHasNoFrameAndCanBeEncoded() throws {
        let rows = RawNode(role: "AXScrollArea", identifier: "rows", frame: CGRect(x: 120, y: 900, width: 300, height: 90), children: [
            RawNode(role: "AXStaticText", value: "Row 1", frame: CGRect(x: 120, y: 900, width: 60, height: 16)),
        ])
        let shaper = TreeShaper(window: window, maxNodes: 50, maxDepth: 10) { _ in "k1" }
        let shaped = shaper.shape(rows)
        #expect(shaped.root.frame == nil && shaped.root.hit == nil)
        #expect(shaped.offscreen == 1)
        #expect(throws: Never.self) { try JSONEncoder().encode(shaped.root) }
    }

    @Test func aFrameThatIsNotFiniteIsLeftOutWhereverANodeIsMade() throws {
        let shaper = TreeShaper(window: window, maxNodes: 50, maxDepth: 10) { _ in "k1" }
        for frame in [CGRect.null, .infinite, CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)] {
            let node = shaper.makeNode(RawNode(role: "AXButton", title: "Save"), visible: frame)
            #expect(node.frame == nil && node.hit == nil)
            #expect(throws: Never.self) { try JSONEncoder().encode(node) }
        }
    }
}

/// A page of `height` lines with a list below `above` lines of something else, showing only the
/// items in view, as a phone's screen does.
private final class FormWithList {
    let above: Int
    let items: Int
    let height: Int
    var position: Int
    /// Reads that give nothing, as one taken while the screen still moves can.
    var blanks = 0

    init(above: Int, items: Int, height: Int = 8, position: Int) {
        self.above = above
        self.items = items
        self.height = height
        self.position = position
    }

    func read() -> RawNode {
        if blanks > 0 {
            blanks -= 1
            return RawNode(role: "AXGroup")
        }
        let shown = (position..<position + height).filter { $0 >= above && $0 < above + items }.map { $0 - above + 1 }
        return RawNode(role: "AXList", children: shown.map { RawNode(role: "AXGroup", children: [RawNode(role: "AXStaticText", value: "Item \($0)")]) })
    }

    func page(_ direction: Int) -> Bool {
        position = max(0, min(above + items - height, position + direction * (height - 2)))
        return true
    }
}

struct ListTopTests {
    private func collectForm(_ form: FormWithList) async throws -> (start: CollectService.Start, items: [String]) {
        var collector = Collector(
            selector: ElementSelector(role: "group"), key: nil, max: 500, until: nil, deadline: Date().addingTimeInterval(20), seen: .init()
        )
        collector.patience = 0.05
        collector.keepsElements = false
        let params = CollectMethod.Params(target: Target(app: "Fixture"), item: ElementSelector(role: "group"))
        let start = try await CollectService.start(params, with: collector, read: { form.read() }, up: { _ in
            guard form.position > 0 else { return .atTop }
            _ = form.page(-1)
            return .asked
        }, down: { _ in form.page(1) }, aborted: { false })
        let outcome = try await collector.run(read: { form.read() }, scroll: { _ in form.page(1) }, pause: { _ in })
        return (start, outcome.items.map(\.text))
    }

    @Test(arguments: [0, 1, 3, 7, 8, 13, 30, 57], [30, 33, 36, 40, 52, 62])
    func theTopIsThatOfTheItemsAndNotOfWhatIsAboveThem(above: Int, position: Int) async throws {
        let form = FormWithList(above: above, items: 40, position: min(position, above + 32))
        let shown = form.read().children.count
        guard shown > 0 else { return }
        let collected = try await collectForm(form)
        #expect(collected.start == .top)
        #expect(collected.items == (1...40).map { "Item \($0)" })
    }

    @Test func aScreenThatIsBlankForAMomentIsNotPastTheItems() async throws {
        let form = FormWithList(above: 20, items: 40, position: 40)
        form.blanks = 1
        #expect(try await collectForm(form).items.count == 40)
    }

    @Test func aScrollStraightPastTheItemsComesBackToTheFirst() async throws {
        let form = FormWithList(above: 60, items: 20, position: 70)
        var collector = collector()
        collector.patience = 0
        let isTop = try await collector.goToTop(read: { form.read() }, up: { _ in
            form.position = 0
            return .atTop
        }, down: { _ in form.page(1) })
        #expect(isTop && form.read().children.first.map { Collector.describe($0).text } == "Item 1")
        form.position = 70
        #expect(try await !collector.goToTop(read: { form.read() }, up: { _ in
            form.position = 0
            return .asked
        }))
    }

    @Test func whereNothingMatchesItIsStillAnError() async throws {
        await #expect(throws: RPCError.self) { try await collectForm(FormWithList(above: 60, items: 20, position: 0)) }
    }

    private func collector() -> Collector {
        Collector(selector: ElementSelector(role: "group"), key: nil, max: 5, until: nil, deadline: .distantFuture, seen: .init())
    }

    @Test func readingStartsAtTheTop() async throws {
        let list = TextList((1...30).map { "Item \($0)" }, keys: .recycled)
        list.position = 20
        var collector = collector()
        let isTop = try await collector.goToTop(read: { list.read() }, up: { _ in
            list.position = max(0, list.position - 3)
            return .asked
        })
        #expect(isTop && list.position == 0)
        let items = try await collector.run(read: { list.read() }, scroll: { _ in list.scroll() }, pause: { _ in }).items
        #expect(items.map(\.text) == (1...5).map { "Item \($0)" })
    }

    @Test func aListThatCannotBeScrolledUpSaysWhereItStarted() async throws {
        let list = TextList((1...30).map { "Item \($0)" }, keys: .own)
        list.position = 7
        #expect(try await !collector().goToTop(read: { list.read() }, up: { _ in .cannot }))
        #expect(try await collector().goToTop(read: { list.read() }, up: { _ in .atTop }))
        let params = CollectMethod.Params(target: Target(app: "Fixture"), item: ElementSelector(role: "group"), continue: true)
        let start = try await CollectService.start(params, with: collector(), read: { list.read() }, up: { _ in
            Issue.record("a call that carries on must not scroll up")
            return .asked
        }, aborted: { false })
        #expect(start == .continued)
        let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 9)
        let window = WindowInfo(
            id: 1, app: app, title: "W", frame: Rect(x: 0, y: 0, width: 1, height: 1), onScreen: true, minimized: false, focused: true, main: true,
            subrole: nil, hasSheet: false
        )
        let found = (items: [Collector.describe(list.read().children[0])], stop: Collector.Stop.end)
        let stood = CollectService.result(found, app: app, window: window, ref: { _ in "k1" }, start: .stood, notices: [])
        #expect(stood.started == "stood" && stood.notices.map(\.kind) == ["notFromTop"] && stood.notices[0].message.contains("“Item 8”"))
        #expect(CollectService.result(found, app: app, window: window, ref: { _ in "k1" }, start: .top, notices: []).notices.isEmpty)
        #expect(CollectService.result(found, app: app, window: window, ref: { _ in "k1" }, notices: []).started == nil)
    }
}

struct RowOfAMatchTests {
    private func cell(_ text: String) -> RawNode {
        RawNode(role: "AXCell", children: [RawNode(role: "AXStaticText", value: text)])
    }

    @Test func aMatchInsideARowCarriesWhatTheRowSays() {
        let table = RawNode(role: "AXTable", children: [
            RawNode(role: "AXRow", children: [cell("Apple"), cell("12")]),
            RawNode(role: "AXRow", children: [cell("Apple")]),
            RawNode(role: "AXRow", children: [cell("Apple"), cell(String(repeating: "x", count: 500))]),
        ])
        let root = RawNode(role: "AXWindow", children: [table, RawNode(role: "AXStaticText", value: "Apple")])
        let hits = ElementSearch.search(root, for: ElementSelector(text: "Apple"), clip: .infinite, limit: 10)
        #expect(hits.map { $0.row?.count } == [10, nil, ElementSearch.rowLimit + 1, nil])
        #expect(hits[0].row == "Apple | 12")
    }
}
