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

struct ListTopTests {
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
