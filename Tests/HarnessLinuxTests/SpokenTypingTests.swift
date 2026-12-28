import HarnessCore
import Testing
@testable import HarnessLinux

struct SpokenTypingTests {
    private func field(_ states: [ATSPIState] = [.showing, .editable], interfaces: Set<String> = []) -> ATSPIItem {
        ATSPIItem(
            path: "/field", parent: "", index: 0, childCount: 0, interfaces: interfaces, name: "Search", role: 61, description: "",
            states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: nil
        )
    }

    @Test func theUsersTextIsTypedWhereAccessibilityTakesNone() {
        #expect(LinuxDesktop.needsKeyboard(field(), for: CallerIdentity.personKey))
        #expect(!LinuxDesktop.needsKeyboard(field(interfaces: ["org.a11y.atspi.EditableText"]), for: CallerIdentity.personKey))
        #expect(!LinuxDesktop.needsKeyboard(field([.showing]), for: CallerIdentity.personKey))
    }

    @Test func anAgentIsToldToAskForTheKeyboard() {
        #expect(!LinuxDesktop.needsKeyboard(field(), for: "agent"))
        #expect(!LinuxDesktop.needsKeyboard(field(), for: nil))
    }
}
