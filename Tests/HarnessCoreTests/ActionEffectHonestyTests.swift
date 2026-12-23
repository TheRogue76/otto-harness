import HarnessProtocol
import Testing
@testable import HarnessCore

struct ActionEffectHonestyTests {
    private let app = AppRef(name: "Finder", bundleIdentifier: nil, pid: 9)

    @Test func aValueSetInAFieldThatIsntBeingEditedIsUnverifiable() {
        let assessed = ActionEffect.assess(step: .element(.setValue), via: "AX", changed: true, notices: ["notEditing"], checked: true)
        #expect(assessed.effect == "unverifiable")
        #expect(assessed.suggestion == "The app shows the new text but may not have taken it; edit the field in place to be sure.")
    }

    @Test func aValueSetInAFieldBeingEditedIsConfirmedByTheTree() {
        let assessed = ActionEffect.assess(step: .element(.setValue), via: "AX", changed: true, notices: ["editing"], checked: true)
        #expect(assessed.effect == "confirmed")
    }

    @Test func aFocusThatMovedCountsAsAChange() {
        var result = ActionResult(app: app, window: nil, element: nil, performed: "sent return to Finder", via: "background keys")
        ActionEffect.judge(&result, step: .element(.key), checked: true)
        #expect(result.effect == "unverifiable")

        result.focus = FocusMove(element: UINode(ref: "e77", role: "AXTextField", value: "notes.txt"), selectedText: "notes")
        ActionEffect.judge(&result, step: .element(.key), checked: true)
        #expect(result.effect == "confirmed")
        #expect(result.suggestion == nil)
    }
}
