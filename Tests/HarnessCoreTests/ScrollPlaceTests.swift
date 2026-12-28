#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
@testable import HarnessCore
import Testing

@Suite struct ScrollPlaceTests {
    private func node(_ role: String, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ children: [RawNode] = []) -> RawNode {
        var node = RawNode(role: role)
        node.frame = CGRect(x: x, y: y, width: width, height: height)
        node.children = children
        return node
    }

    /// A chat: a narrow list of chats beside a page of messages with a long box of code in its middle.
    private var chat: RawNode {
        node("AXWindow", 0, 0, 1000, 800, [
            node("AXWebArea", 0, 0, 1000, 800, [
                node("AXGroup", 0, 0, 200, 800, [node("AXGroup", 0, 0, 200, 4000)]),
                node("AXGroup", 200, 0, 800, 800, [
                    node("AXGroup", 200, -3000, 800, 3100),
                    node("AXGroup", 300, 200, 600, 400, [node("AXGroup", 300, 200, 600, 1500)]),
                ]),
            ]),
        ])
    }

    @Test func aChatScrollsBesideItsBoxes() throws {
        let point = try #require(ScrollPlace(chat, isUpright: true).point)
        #expect(point.x > 200)
        #expect(!CGRect(x: 300, y: 200, width: 600, height: 400).contains(point))
    }

    @Test func aPageAroundAPaneGivesWayToIt() throws {
        let page = node("AXWindow", 0, 0, 1000, 800, [
            node("AXWebArea", 0, 0, 1000, 800, [node("AXGroup", 0, 0, 1000, 810), node("AXGroup", 0, 100, 1000, 690, [node("AXGroup", 0, 100, 1000, 5000)])]),
        ])
        #expect(ScrollPlace(page, isUpright: true).main?.visible == CGRect(x: 0, y: 100, width: 1000, height: 690))
    }

    /// The same chat as a browser on the Mac gives it: what is out of view is one point high at the edge.
    @Test func whatIsSqueezedFlatTellsToo() throws {
        var code = node("AXStaticText", 300, 200, 600, 400)
        code.value = Array(repeating: "line", count: 90).joined(separator: "\n")
        let window = node("AXWindow", 0, 0, 1000, 800, [
            node("AXWebArea", 0, 0, 1000, 800, [
                node("AXGroup", 200, 0, 800, 800, [node("AXGroup", 200, 0, 800, 1), node("AXGroup", 300, 200, 600, 400, [code]), node("AXGroup", 200, 799, 800, 1)]),
            ]),
        ])
        let place = ScrollPlace(window, isUpright: true)
        #expect(place.areas.map(\.visible) == [CGRect(x: 200, y: 0, width: 800, height: 800), CGRect(x: 300, y: 200, width: 600, height: 400)])
        #expect(try !CGRect(x: 300, y: 200, width: 600, height: 400).contains(#require(place.point)))
    }

    @Test func whatDoesNotTellHasNoPoint() {
        #expect(ScrollPlace(node("AXWindow", 0, 0, 1000, 800, [node("AXGroup", 0, 0, 500, 500)]), isUpright: true).point == nil)
        #expect(ScrollPlace(chat, isUpright: false).point == nil)
    }
}
