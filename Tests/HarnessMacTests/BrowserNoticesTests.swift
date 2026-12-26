import ApplicationServices
import Foundation
@testable import HarnessCore
import Testing
@testable import HarnessMac

struct BrowserWatchTests {
    @Test func anotherTabIsAnotherElementWithAnotherTitle() {
        let (first, second) = (ElementKey(AXUIElementCreateApplication(1)), ElementKey(AXUIElementCreateApplication(2)))
        let inbox = BrowserWatch.Tab(element: first, title: "Inbox")
        #expect(BrowserWatch.isAnother(BrowserWatch.Tab(element: second, title: "News"), than: inbox))
        #expect(!BrowserWatch.isAnother(BrowserWatch.Tab(element: first, title: "Drafts"), than: inbox))
        #expect(!BrowserWatch.isAnother(BrowserWatch.Tab(element: second, title: "Inbox"), than: inbox))
    }
}

struct KeyLoanTests {
    @Test func theUserWorksInTheWindowWithTheKeysOfTheAppInFront() {
        #expect(KeyLoan.isInUse(focused: 1, wanted: 2, isInFront: true, sinceInput: 3))
        #expect(!KeyLoan.isInUse(focused: 1, wanted: 2, isInFront: false, sinceInput: 3))
        #expect(!KeyLoan.isInUse(focused: 1, wanted: 2, isInFront: true, sinceInput: .infinity))
        #expect(!KeyLoan.isInUse(focused: 2, wanted: 2, isInFront: true, sinceInput: 0))
        #expect(!KeyLoan.isInUse(focused: nil, wanted: 2, isInFront: true, sinceInput: 0))
    }
}
