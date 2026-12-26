#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

struct LabelMatchTests {
    private static let window = CGRect(x: 0, y: 0, width: 400, height: 300)

    private func node(
        _ role: String, title: String? = nil, value: String? = nil, identifier: String? = nil, actions: [String] = [], y: Double
    ) -> RawNode {
        RawNode(role: role, title: title, value: value, identifier: identifier, actions: actions, frame: CGRect(x: 10, y: y, width: 40, height: 20))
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

    @Test func anExactTextBeatsAMenuItemWhoseTitleIsLonger() throws {
        let (selector, found) = hits("Count", in: [
            node("AXMenuItem", title: "Reset Count", actions: ["AXPress"], y: 10),
            node("AXStaticText", value: "Count", y: 40),
        ])
        #expect(found.count == 2)
        for purpose in [ElementSearch.Purpose.acting, .reading] {
            #expect(try ElementSearch.single(found, selector: selector, purpose: purpose) { _ in "" }.raw.value == "Count")
        }
    }

    @Test func aFieldWhoseLabelHoldsTheTextBesideItIsStillTheOneToActOn() throws {
        let (selector, found) = hits("Email", in: [node("AXStaticText", value: "Email", y: 10), node("AXTextField", title: "Email address", y: 40)])
        #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.role == "AXTextField")
        #expect(try ElementSearch.single(found, selector: selector, purpose: .reading) { _ in "" }.raw.role == "AXStaticText")
    }

    @Test func anExactButtonOutOfViewBeatsOneInViewWhoseLabelIsLonger() throws {
        let (selector, found) = hits("Delete", in: [
            node("AXButton", title: "Delete All", actions: ["AXPress"], y: 10), node("AXTextField", title: "Delete after", y: 40),
            node("AXButton", title: "Delete", actions: ["AXPress"], y: 900),
        ])
        #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.title == "Delete")
    }

    @Test func anExactMatchIsFoundBehindAsManyOthersAsASearchGives() {
        let root = RawNode(role: "AXWindow", frame: Self.window, children: (0..<100).map { node("AXButton", title: "Delete \($0)", y: Double($0)) } + [
            node("AXButton", title: "Delete", y: 900),
        ])
        let selector = ElementSelector(text: "Delete")
        #expect(ElementSearch.search(root, for: selector, clip: Self.window, limit: 60).count == 60)
        let candidates = ElementSearch.candidates(root, for: selector, clip: Self.window)
        #expect(candidates.count == 61 && candidates.last?.raw.title == "Delete")
    }

    @Test func aControlIsNamedByTheTextBesideIt() throws {
        for (text, role, identifier, actions) in [("Name", "AXTextField", "name-field", []), ("Enabled", "AXCheckBox", "enabled-toggle", ["AXPress"])] {
            let (selector, found) = hits(text, in: [
                node("AXStaticText", value: text, y: 10),
                node(role, identifier: identifier, actions: actions, y: 40),
            ])
            #expect(found.count == 2)
            #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.identifier == identifier)
            #expect(try ElementSearch.single(found, selector: selector, purpose: .reading) { _ in "" }.raw.role == "AXStaticText")
        }
    }

    @Test func anExactTextInViewBeatsAButtonOutOfViewThatContainsIt() throws {
        let (selector, found) = hits("Save", in: [
            node("AXStaticText", value: "Save", y: 10),
            node("AXButton", title: "Save All", actions: ["AXPress"], y: 900),
        ])
        #expect(found.count == 2)
        #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.value == "Save")
    }

    @Test func anExactTextOutOfViewBeatsAButtonInViewWhoseLabelIsLonger() throws {
        let (selector, found) = hits("Save", in: [
            node("AXButton", title: "Save All", actions: ["AXPress"], y: 10),
            node("AXStaticText", value: "Save", y: 900),
        ])
        #expect(found.count == 2)
        #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.value == "Save")
    }

    @Test func amongExactMatchesActingPrefersWhatCanBeActedOn() throws {
        let (selector, found) = hits("Save", in: [
            node("AXStaticText", value: "Save", y: 10),
            node("AXButton", title: "Save", actions: ["AXPress"], y: 40),
        ])
        #expect(found.count == 2)
        #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.role == "AXButton")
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

    @Test func anExactLabelOutOfViewBeatsLabelsInViewThatContainIt() throws {
        let (selector, found) = hits("Row 1", in: [node("AXStaticText", title: "Row 1", y: -200)] + (14...17).map {
            node("AXStaticText", title: "Row \($0)", y: Double($0 - 14) * 30 + 10)
        })
        #expect(found.count == 5)
        #expect(found.filter { $0.visible == nil }.map(\.raw.title) == ["Row 1"])
        for purpose in [ElementSearch.Purpose.acting, .reading] {
            #expect(try ElementSearch.single(found, selector: selector, purpose: purpose) { _ in "" }.raw.title == "Row 1")
        }
    }

    @Test func anUnlabelledValueOutOfViewBeatsValuesInViewThatContainIt() throws {
        let (selector, found) = hits("Row 1", in: [node("AXStaticText", value: "Row 1", y: -200)] + (14...17).map {
            node("AXStaticText", value: "Row \($0)", y: Double($0 - 14) * 30 + 10)
        })
        #expect(found.count == 5)
        #expect(found.filter { $0.visible == nil }.map(\.raw.value) == ["Row 1"])
        for purpose in [ElementSearch.Purpose.acting, .reading] {
            #expect(try ElementSearch.single(found, selector: selector, purpose: purpose) { _ in "" }.raw.value == "Row 1")
        }
    }

    @Test func aLabelledElementsValueIsntAnExactMatch() throws {
        let (selector, found) = hits("0", in: [
            node("AXCheckBox", title: "Secondary Functions", value: "0", actions: ["AXPress"], y: 10),
            node("AXButton", title: "0", actions: ["AXPress"], y: 40),
            node("AXStaticText", value: "0", y: 70),
        ])
        #expect(found.count == 3)
        #expect(try ElementSearch.single(found, selector: selector, purpose: .acting) { _ in "" }.raw.role == "AXButton")
        #expect(try ElementSearch.single(found, selector: selector, purpose: .reading) { _ in "" }.raw.role == "AXButton")
    }

    @Test func ofTwoExactLabelsTheOneInViewWins() throws {
        let (selector, found) = hits("Row 1", in: [
            node("AXStaticText", title: "Row 1", value: "hidden", y: -200),
            node("AXStaticText", title: "Row 1", value: "shown", y: 40),
            node("AXStaticText", title: "Row 14", y: 70),
        ])
        #expect(found.count == 3)
        for purpose in [ElementSearch.Purpose.acting, .reading] {
            #expect(try ElementSearch.single(found, selector: selector, purpose: purpose) { _ in "" }.raw.value == "shown")
        }
    }

    @Test func withoutAnExactLabelWhatIsInViewStillComesFirst() throws {
        let (selector, found) = hits("Row", in: [
            node("AXStaticText", title: "Row 1", y: -200),
            node("AXStaticText", title: "Row 14", y: 10),
        ])
        #expect(found.count == 2)
        #expect(try ElementSearch.single(found, selector: selector) { _ in "" }.raw.title == "Row 14")
        let (several, inView) = hits("Row 1", in: [
            node("AXStaticText", title: "Row 10", y: -200),
            node("AXStaticText", title: "Row 14", y: 10),
            node("AXStaticText", title: "Row 15", y: 40),
        ])
        #expect(inView.count == 3)
        #expect(throws: RPCError(code: RPCErrorCode.ambiguous, message: "2 elements match “Row 1”: e14; e15. \(SelectorAdvice.severalMatch)")) {
            var refs = ["e14", "e15"].makeIterator()
            return try ElementSearch.single(inView, selector: several) { _ in refs.next() ?? "" }
        }
    }
}

struct IdentifierTextTests {
    @Test func aTextIsNoIdentifierOfAnElementCalledSomethingElse() {
        let cubed = RawNode(role: "AXButton", title: "X Cubed", identifier: "Cube")
        #expect(!ElementSearch.matches(cubed, ElementSelector(text: "Cube", exact: true)))
        #expect(ElementSearch.matches(cubed, ElementSelector(text: "Cube")))
        #expect(!ElementSearch.matches(RawNode(role: "AXButton", title: "Square", identifier: "Root"), ElementSelector(text: "Root")))
        #expect(ElementSearch.matches(cubed, ElementSelector(identifier: "Cube")))
        #expect(ElementSearch.matches(RawNode(role: "AXButton", identifier: "zoom-in"), ElementSelector(text: "zoom")))
        #expect(ElementSearch.matches(RawNode(role: "AXTextField", value: "Ada", identifier: "name-field"), ElementSelector(text: "Name")))
        #expect(!ElementSearch.matches(RawNode(role: "AXStaticText", value: "2", identifier: "count-value"), ElementSelector(text: "count")))
    }
}
