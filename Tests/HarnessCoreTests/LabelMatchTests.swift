#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

struct LabelMatchTests {
    private static let window = CGRect(x: 0, y: 0, width: 400, height: 300)

    private func node(_ role: String, title: String? = nil, value: String? = nil, actions: [String] = [], y: Double) -> RawNode {
        RawNode(role: role, title: title, value: value, actions: actions, frame: CGRect(x: 10, y: y, width: 40, height: 20))
    }

    private func hits(_ text: String, in children: [RawNode]) -> (ElementSelector, [ElementSearch.Hit]) {
        let selector = ElementSelector(text: text)
        let root = RawNode(role: "AXWindow", frame: Self.window, children: children)
        return (selector, ElementSearch.search(root, for: selector, clip: Self.window, limit: 10))
    }

    @Test func aLabelComesBeforeAValue() throws {
        let (selector, found) = hits("0", in: [
            node("AXCheckBox", title: "Scientific", value: "0", actions: ["AXPress"], y: 10),
            node("AXButton", title: "0", actions: ["AXPress"], y: 40),
        ])
        #expect(found.count == 2)
        let chosen = try ElementSearch.single(found, selector: selector) { _ in "" }
        #expect(chosen.raw.role == "AXButton")
    }

    @Test func actingPrefersWhatCanBeActedOnAndReadingTheExactMatch() throws {
        let (selector, found) = hits("Count", in: [
            node("AXMenuItem", title: "Reset Count", actions: ["AXPress"], y: 10),
            node("AXStaticText", value: "Count", y: 40),
        ])
        #expect(found.count == 2)
        #expect(try ElementSearch.single(found, selector: selector) { _ in "" }.raw.title == "Reset Count")
        #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.title == "Reset Count")
        #expect(try ElementSearch.single(found, selector: selector, purpose: .reading) { _ in "" }.raw.value == "Count")
    }

    @Test func aSingleMatchIsTakenEitherWay() throws {
        let (selector, found) = hits("Total", in: [node("AXStaticText", value: "Total due", y: 10)])
        for purpose in [ElementSearch.Purpose.acting, .reading] {
            #expect(try ElementSearch.single(found, selector: selector, purpose: purpose) { _ in "" }.raw.value == "Total due")
        }
    }

    @Test func twoEqualMatchesStayAmbiguous() {
        let (selector, found) = hits("OK", in: [
            node("AXButton", title: "OK", actions: ["AXPress"], y: 10),
            node("AXButton", title: "OK", actions: ["AXPress"], y: 40),
        ])
        for purpose in [ElementSearch.Purpose.acting, .reading] {
            #expect(throws: RPCError(code: RPCErrorCode.ambiguous, message: "2 elements match “OK”: e1; e2. \(SelectorAdvice.severalMatch)")) {
                var refs = ["e1", "e2"].makeIterator()
                return try ElementSearch.single(found, selector: selector, purpose: purpose) { _ in refs.next() ?? "" }
            }
        }
        #expect(throws: RPCError(code: RPCErrorCode.notFound, message: "Nothing matches “OK”. \(SelectorAdvice.nothingMatches)")) {
            try ElementSearch.single([], selector: selector, purpose: .reading) { _ in "" }
        }
    }
}
