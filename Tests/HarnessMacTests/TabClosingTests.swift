import HarnessProtocol
import Testing
@testable import HarnessMac

struct TabClosingTests {
    @Test func theActionIsKnownByWhatItCallsInAnyLanguage() {
        let german = "Name:Tab schließen\nTarget:0x74cbdf9f80\nSelector:_closeButtonClicked:"
        #expect(TabClosing.action(among: ["AXPress", german]) == german)
        #expect(TabClosing.action(among: ["AXPress", "Name:close tab\nTarget:0x0\nSelector:(null)"]) == nil)
    }

    @Test func aTabIsClosedOnlyWhenThatOneIsGone() {
        #expect(TabClosing.outcome(of: 1, before: [1, 2, 3], now: [1, 2, 3]) == .stillOpen)
        #expect(TabClosing.outcome(of: 1, before: [1, 2, 3], now: [1, 2]) == .stillOpen)
        #expect(TabClosing.outcome(of: 1, before: [1, 2, 3], now: [2, 3]) == .closed(others: 0))
        #expect(TabClosing.outcome(of: 1, before: [1, 2, 3], now: [3, 4]) == .closed(others: 1))
    }

    @Test func aWindowLeftWithOneTabShowsNone() {
        #expect(TabClosing.outcome(of: 1, before: [1, 2], now: []) == .closed(others: 0))
        #expect(TabClosing.outcome(of: 1, before: [1, 2, 3], now: []) == .stillOpen)
    }
}
