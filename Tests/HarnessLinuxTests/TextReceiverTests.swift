import Testing
@testable import HarnessLinux

struct TextReceiverTests {
    private func item(_ path: String, parent: String, role: UInt32 = 39, states: [ATSPIState] = [.showing]) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: 0, childCount: 0, interfaces: [], name: "", role: role, description: "",
            states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: nil
        )
    }

    private func receiver(_ items: [ATSPIItem], named: String? = nil) -> TextReceiver {
        TextReceiver(items: [item("/w1", parent: ATSPI.root, role: 23, states: [.showing, .active])] + items, bus: ":1.4", window: "/w1", named: named)
    }

    private let focused: [ATSPIState] = [.showing, .focused]

    @Test func theFocusedElementGetsTheText() {
        #expect(receiver([item("/f", parent: "/w1", role: 79, states: focused)]) == .plain)
        #expect(receiver([item("/p", parent: "/w1", role: 40, states: focused)]) == .password)
        #expect(receiver([item("/p", parent: "/w1", role: 40), item("/t", parent: "/p", role: 61, states: focused)]) == .password)
    }

    @Test func aPasswordFieldThatKeptTheFocusCountsOverTheNamedElement() {
        let items = [item("/f", parent: "/w1", role: 79), item("/p", parent: "/w1", role: 40, states: focused)]
        #expect(receiver(items, named: "/f") == .password)
    }

    @Test func withoutAKnownFocusOnlyANamedElementBesideNoPasswordFieldIsPlain() {
        let field = item("/f", parent: "/w1", role: 79), password = item("/p", parent: "/w1", role: 40)
        #expect(receiver([field], named: "/f") == .plain)
        #expect(receiver([field, password], named: "/f") == .unknown)
        #expect(receiver([field, password], named: "/p") == .password)
        #expect(receiver([field]) == .unknown)
        #expect(TextReceiver(items: [], bus: ":1.4", window: "/w1", named: "/f") == .unknown)
    }

    @Test func aFocusInAnotherWindowTellsNothing() {
        let other = item("/w2", parent: ATSPI.root, role: 23)
        #expect(receiver([other, item("/f", parent: "/w2", role: 79, states: focused)]) == .unknown)
    }

    @Test func onlyTextInAPlainFieldIsRepeated() {
        #expect(TextReceiver.plain.performed("typed", "Ada") == "typed “Ada” with the keyboard")
        for receiver in [TextReceiver.password, .unknown] {
            for verb in ["typed", "pasted"] {
                let performed = receiver.performed(verb, "hunter2")
                #expect(performed.hasPrefix(verb) && !performed.contains("hunter2"))
            }
        }
    }
}
