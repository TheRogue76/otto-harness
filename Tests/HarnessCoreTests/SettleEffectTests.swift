import HarnessProtocol
import Testing
@testable import HarnessCore

struct SettleEffectTests {
    private func nodes(count: String = "0", focused: String = "k3", sheet: Bool = false, button: Bool = true) -> [(ref: String, node: UINode)] {
        var list = [
            UINode(ref: "k1", role: "AXWindow", label: "Fixture"),
            UINode(ref: "k2", role: "AXStaticText", value: count, identifier: "count-value"),
            UINode(ref: "k4", role: "AXTextField", label: "Name", focused: focused == "k4"),
        ]
        if button { list.append(UINode(ref: "k3", role: "AXButton", label: "Increment", focused: focused == "k3")) }
        if sheet { list.append(UINode(ref: "k6", role: "AXSheet", label: "A sheet")) }
        return list.map { ($0.ref, $0) }
    }

    @Test func noDifferenceShowsNothing() {
        #expect(!Settle.showsEffect(before: nodes(), after: nodes()))
    }

    @Test func focusMovingAloneShowsNothing() {
        #expect(!Settle.showsEffect(before: nodes(), after: nodes(focused: "k4")))
    }

    @Test func aValueChangeShowsAnEffect() {
        #expect(Settle.showsEffect(before: nodes(), after: nodes(count: "1")))
    }

    @Test func aValueChangeWithFocusMovingShowsAnEffect() {
        #expect(Settle.showsEffect(before: nodes(), after: nodes(count: "1", focused: "k4")))
    }

    @Test func anAddedElementShowsAnEffect() {
        #expect(Settle.showsEffect(before: nodes(), after: nodes(sheet: true)))
    }

    @Test func aRemovedElementShowsAnEffect() {
        #expect(Settle.showsEffect(before: nodes(), after: nodes(button: false)))
    }
}
