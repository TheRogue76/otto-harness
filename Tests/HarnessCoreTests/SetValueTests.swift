import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

struct SetValueTests {
    @Test func whatWasAskedMatchesHoweverItIsWritten() {
        #expect(SetValue.matches("Ada", "Ada"))
        #expect(SetValue.matches(" Ada\n", "Ada"))
        #expect(SetValue.matches("one\ntwo", "one\r\ntwo"))
        #expect(SetValue.matches("0.8", "0.80"))
        #expect(SetValue.matches("0.30000001192092896", "0.3"))
        #expect(SetValue.matches("8", "8.0"))
        #expect(SetValue.matches("-.5", "-0.5"))
        #expect(SetValue.matches("e\u{301}", "\u{e9}"))
    }

    @Test func differentValuesDoNotMatch() {
        #expect(!SetValue.matches("ada", "Ada"))
        #expect(!SetValue.matches("0.8", "0.81"))
        #expect(!SetValue.matches("12", "0012"))
        #expect(!SetValue.matches("", "0"))
        #expect(!SetValue.matches("inf", "infinity"))
        #expect(!SetValue.matches("16", "0x10"))
        #expect(!SetValue.matches("1,000", "1000"))
    }

    @Test func aValueThatStayedOrWasEmptiedWasRefused() {
        #expect(SetValue.outcome(asked: "9", before: "7", now: "7") == .refused("7"))
        #expect(SetValue.outcome(asked: "abc", before: "1", now: "") == .refused(""))
        #expect(SetValue.outcome(asked: "Ada", before: "", now: "") == .refused(""))
    }

    @Test func aValueThatIsThereTookEvenWhenItWasAlready() {
        #expect(SetValue.outcome(asked: "7", before: "7", now: "7") == .took)
        #expect(SetValue.outcome(asked: "0.80", before: "1", now: "0.8") == .took)
        #expect(SetValue.outcome(asked: "", before: "Ada", now: "") == .took)
    }

    @Test func theSameContentWrittenAnotherWayWasReformatted() {
        let pairs = [
            ("12345", "123-45"), ("1234.5", "1,234.50"), ("ada", "Ada"), ("1234.5", "$1,234.50"), ("0.8", "0,8"), ("1234", "1,234"),
            ("1234", "1 234"), ("1234", "12:34"), ("1,234.50", "1234.5"), ("-5", "\u{2212}5.00"), ("one two", "one-two"),
        ]
        for (asked, now) in pairs {
            #expect(SetValue.outcome(asked: asked, before: "x", now: now) == .reformatted(now), "\(asked) → \(now)")
        }
        #expect(SetValue.outcome(asked: "12345", before: "123-45", now: "123-45") == .reformatted("123-45"))
        #expect(SetValue.outcome(asked: "ada", before: "Ada", now: "Ada") == .refused("Ada"))
    }

    @Test func aValueThatCannotBeRelatedToWhatWasAskedChanged() {
        let pairs = [
            ("0.80", "0"), ("150", "100"), ("2026-12-26", "26 December 2026"), ("1234", "12,34"), ("1234", "12.34"), ("1.5", "15"),
            ("-5", "5"), ("007", "7"), ("12.345", "12,345"), ("5", "5 kg"), ("0.80", "0:80"), ("---", "***"),
        ]
        for (asked, now) in pairs {
            #expect(SetValue.outcome(asked: asked, before: "x", now: now) == .changed(now), "\(asked) → \(now)")
        }
    }

    @Test func performedSaysWhatTheElementHoldsButNeverAPassword() {
        #expect(SetValue.performed(name: "x", value: "ada", isSecure: false, outcome: .took) == "set x to “ada”")
        #expect(SetValue.performed(name: "x", value: "ada", isSecure: false, outcome: .reformatted("Ada")) == "set x to “ada”; it now holds “Ada”")
        #expect(SetValue.performed(name: "x", value: "0.80", isSecure: false, outcome: .changed("0")) == "set x to “0.80”; it now holds “0”")
        #expect(SetValue.performed(name: "x", value: "hunter2", isSecure: true) == "set x")
        #expect(TypedText.performed("hunter2", into: "x", isSecure: true) == "typed into x")
        #expect(TypedText.performed("hunter2", pasted: true, into: "x", isSecure: true) == "pasted into x")
        #expect(TypedText.performed("hello", into: "x", isSecure: false) == "typed “hello” into x")
    }

    @Test func aValueThatCannotBeReadIsUnread() {
        #expect(SetValue.outcome(asked: "x", before: nil, now: nil) == .unread)
        #expect(SetValue.outcome(asked: "x", before: "y", now: nil) == .unread)
    }

    @Test func theFailureSaysWhatIsHeldAndWhatToTry() {
        let popup = SetValue.failure(name: "popupbutton “Size” (k3)", role: "AXPopUpButton", held: "Small")
        #expect(popup.code == RPCErrorCode.failed)
        #expect(popup.message == "popupbutton “Size” (k3) didn't take the value. `select` it with the option to choose, or `press` it and then the item in its menu. It now holds “Small”.")
        #expect(SetValue.failure(name: "x", role: "AXCheckBox", held: "0").message.hasSuffix("It now holds “off”."))
        #expect(SetValue.failure(name: "x", role: "AXCheckBox", held: "0").message.contains("`press` or `click` it to change it."))
        #expect(SetValue.failure(name: "x", role: "AXTextField", held: "").message.hasSuffix("It now holds nothing."))
        #expect(SetValue.failure(name: "x", role: "AXTextField", held: String(repeating: "a", count: 90)).message.contains("a…”"))
    }

    @Test func theJournalLeavesOutWhatTheElementHolds() {
        let request = RPCRequest(id: 1, method: ActMethod.name, params: .object(["action": .string("set-value"), "value": .string("secret")]))
        let response = RPCResponse(id: 1, error: SetValue.failure(name: "textfield “Code” (k3)", role: "AXTextField", held: "private”. more"))
        let caller = CallerIdentity(displayName: "Test", key: "test", chain: [])
        let entry = Journal.entry(for: request, response: response, caller: caller, session: "s", milliseconds: 1, at: Date())
        #expect(entry.error?.message == "textfield “Code” (k3) didn't take the value. `focus` it and `type` instead.")
        #expect(entry.redactedLength == 6)
    }
}

struct VerifiedEffectTests {
    private let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 9)

    private func window(_ frame: Rect = Rect(x: 10, y: 20, width: 300, height: 200), minimized: Bool = false) -> WindowInfo {
        WindowInfo(
            id: 1, app: app, title: "W", frame: frame, onScreen: true, minimized: minimized, focused: true, main: true, subrole: nil, hasSheet: false
        )
    }

    private func effect(_ params: WindowActionMethod.Params, now: WindowInfo?, fullScreen: Bool? = nil) -> String {
        ActionEffect.window(params, before: window(), now: now, fullScreen: fullScreen).effect
    }

    private func params(_ action: WindowActionMethod.Action, x: Double? = nil, width: Double? = nil) -> WindowActionMethod.Params {
        .init(target: Target(app: "Fixture"), action: action, x: x, y: x, width: width, height: width)
    }

    @Test func aResultReadBackIsConfirmedWithoutAChangeInTheWindow() {
        var result = ActionResult(app: app, window: nil, element: nil, performed: "set", via: "AX")
        ActionEffect.judge(&result, step: .element(.setValue), checked: true)
        #expect(result.effect == "noChange")
        for outcome in [SetValue.Outcome.took, .reformatted("1")] {
            for checked in [true, false] {
                ActionEffect.judge(&result, step: .element(.setValue), checked: checked, outcome: outcome)
                #expect(result.effect == "confirmed" && result.suggestion == nil)
            }
        }
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .unread)
        #expect(result.effect == "noChange")
    }

    @Test func aChangedValueIsNeverConfirmed() {
        var result = ActionResult(app: app, window: nil, element: nil, performed: "set", via: "AX")
        result.changes = [UIChange(kind: "changed", node: UINode(ref: "k1", role: "AXTextField", value: "0"))]
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .changed("0"))
        #expect(result.effect == "unverifiable")
        #expect(result.suggestion?.contains("what was meant") == true)
    }

    @Test func aFieldThatEmptiesWhileTheWindowChangesIsUnverifiable() {
        let field = UINode(ref: "k1", role: "AXTextField", value: "")
        var result = ActionResult(app: app, window: nil, element: field, performed: "set", via: "AX", notices: [SetValue.reverted(to: "", role: "AXTextField")])
        result.changes = [UIChange(kind: "changed", node: field)]
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .refused(""))
        #expect(result.effect == "noChange")
        let page = UINode(ref: "k0", role: "AXWebArea", label: "Tags")
        var focusedPage = page
        focusedPage.focused = true
        result.changes.append(UIChange(kind: "changed", node: page, before: focusedPage))
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .refused(""))
        #expect(result.effect == "noChange")
        result.changes.append(UIChange(kind: "added", node: UINode(ref: "k2", role: "AXButton", label: "milk")))
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .refused(""))
        #expect(result.effect == "unverifiable")
        #expect(result.suggestion?.contains("another way") == true)
    }

    @Test func aValueTheAppPutBackIsNoChange() {
        var result = ActionResult(app: app, window: nil, element: nil, performed: "set", via: "AX", notices: [SetValue.reverted(to: "7", role: "AXIncrementor")])
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .refused("7"))
        #expect(result.effect == "noChange")
        #expect(result.suggestion?.hasPrefix("The app put its own value back.") == true)
        #expect(result.notices[0].message == "The element took the value, then held “7” again. " + SetValue.advice(for: "AXIncrementor"))
        #expect(SetValue.reverted(to: "", role: "AXTextField").message == "The element took the value, then was empty again. `focus` it and `type` instead.")
    }

    @Test func windowActionsAreJudgedByTheWindowAfterwards() {
        let moved = window(Rect(x: 50, y: 50, width: 300, height: 200))
        #expect(effect(params(.move, x: 50), now: moved) == "confirmed")
        #expect(effect(params(.move, x: 90), now: moved) == "confirmed")
        #expect(effect(params(.move, x: 90), now: window()) == "noChange")
        #expect(effect(params(.resize, width: 900), now: window()) == "noChange")
        #expect(effect(params(.minimize), now: window(minimized: true)) == "confirmed")
        #expect(effect(params(.minimize), now: window()) == "noChange")
        #expect(effect(params(.restore), now: window()) == "confirmed")
        #expect(effect(params(.close), now: nil) == "confirmed")
        #expect(effect(params(.close), now: window()) == "noChange")
        #expect(effect(params(.fullscreen), now: window(), fullScreen: true) == "confirmed")
        #expect(effect(params(.fullscreen), now: window()) == "unverifiable")
        #expect(effect(params(.move, x: 90), now: nil) == "unverifiable")
    }
}
