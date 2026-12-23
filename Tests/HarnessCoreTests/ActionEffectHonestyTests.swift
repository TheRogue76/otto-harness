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
