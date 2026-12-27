import Testing
@testable import HarnessLinux

struct WindowLabelsTests {
    private func item(_ name: String, role: UInt32 = 43, states: [ATSPIState] = [.showing]) -> ATSPIItem {
        ATSPIItem(
            path: "/\(name)", parent: "", index: 0, childCount: 0, interfaces: [], name: name, role: role, description: "",
            states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: nil
        )
    }

    @Test func onlyWhatShowsAndCanBePressedIsNamed() {
        let items = [
            item("Export"), item("Hidden", states: []), item("typed by the user", role: 61, states: [.showing, .editable]), item("Export"), item("secret", role: 40),
            item("Heron Pass", role: 32), item("x"), item("a label with far too many words"),
        ]
        #expect(WindowLabels.picked(from: items, most: 10) == ["Export", "Heron Pass"])
        #expect(WindowLabels.picked(from: items, most: 1) == ["Export"])
    }
}
