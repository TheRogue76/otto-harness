import HarnessProtocol
import Testing
@testable import HarnessCore

struct ActionEffectFocusTests {
    private let app = AppRef(name: "Finder", bundleIdentifier: nil, pid: 9)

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

struct AddressBarEffectTests {
    @Test func aTextThatStandsInTheAddressBarIsNeverDone() {
        let field = UINode(ref: "e5", role: "AXTextField", label: "Address and search bar", value: "https://example.com")
        var result = ActionResult(
            app: AppRef(name: "Browser", bundleIdentifier: nil, pid: 9), window: nil, element: field, performed: "set it", via: "AX",
            notices: [Notice(kind: ActionEffect.addressKind, message: "It wasn't loaded.")]
        )
        result.changes = [UIChange(kind: "changed", node: field, before: UINode(ref: "e5", role: "AXTextField", value: "old"))]
        for outcome in [SetValue.Outcome.took, .changed("example.com"), nil] {
            ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: outcome)
            #expect(result.effect == "unverifiable" && result.suggestion == nil)
        }
        result.notices = []
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .took)
        #expect(result.effect == "confirmed")
    }
}
