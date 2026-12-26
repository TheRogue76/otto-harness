import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessMac

struct BackgroundFocusTests {
    private func isInPage(_ above: [String]) -> Bool {
        BackgroundFocus.isInPage(0, role: { above[$0 - 1] }, parent: { $0 < above.count ? $0 + 1 : nil })
    }

    @Test func onlyWhatAPageHoldsIsPartOfOne() {
        #expect(isInPage(["AXGroup", "AXWebArea", "AXScrollArea", "AXWindow"]))
        #expect(!isInPage(["AXGroup", "AXToolbar", "AXWindow", "AXApplication"]))
        #expect(!isInPage([]))
    }

    private func node(_ role: String, _ label: String? = nil, focused: Bool = false, children: [RawNode] = []) -> RawNode {
        RawNode(role: role, title: label, focused: focused, children: children)
    }

    @Test func theElementThatSaysItHasTheFocusIsTheInnermostOfThePage() {
        let field = node("AXTextField", "Note", focused: true)
        let page = node("AXWebArea", focused: true, children: [node("AXGroup", children: [field]), node("AXTextField", "City")])
        let bar = node("AXToolbar", children: [node("AXTextField", "address", focused: true)])
        let area = node("AXScrollArea", focused: true, children: [page])
        let unfocused = node("AXWebArea", focused: true, children: [node("AXTextField", "City")])
        #expect(BackgroundFocus.holder(in: node("AXWindow", children: [area, bar]))?.title == "Note")
        #expect(BackgroundFocus.holder(in: node("AXWindow", children: [unfocused, bar])) == nil)
        #expect(BackgroundFocus.holder(in: node("AXWindow", children: [bar])) == nil)
    }
}
