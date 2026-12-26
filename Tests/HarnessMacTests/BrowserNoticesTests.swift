import ApplicationServices
import Foundation
@testable import HarnessCore
import HarnessProtocol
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

    @Test func theKeysGoBackOnlyFromTheWindowTheyWereTakenFor() {
        #expect(KeyLoan.outcome(takenFor: 2, focused: 2) == .returned)
        #expect(KeyLoan.outcome(takenFor: 2, focused: 1) == .left && KeyLoan.outcome(takenFor: 2, focused: 7) == .left)
        #expect(KeyLoan.outcome(takenFor: 2, focused: nil) == .left)
    }

    @Test func whatIsSaidOfBorrowedKeysIsWhatHappened() {
        let returned = KeyLoan.notices(.returned, from: 1, to: 2, appName: "Notes", userTyped: false)
        #expect(returned.map(\.kind) == ["userInWindow"] && returned[0].message.contains("that window has them back"))
        let left = KeyLoan.notices(.left, from: 1, to: 2, appName: "Notes", userTyped: true)
        #expect(left.map(\.kind) == ["userInWindow", "userTyped"] && !left[0].message.contains("has them back"))
    }

    @Test func waitingForTheUserEndsWhenTheyStopTheAgent() async throws {
        let stopped = ActionContext(owner: "a#1", ownerName: "A") { true }
        await #expect(throws: RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent, so nothing more was done.")) {
            _ = try await RealInput.waitForUserIdle(quiet: .infinity, timeout: 60, context: stopped)
        }
    }
}

struct KeptNoticeTests {
    @Test func aNoticeIsKeptForTheNextRequest() async {
        let app = AppRef(name: "Browser", bundleIdentifier: nil, pid: 0)
        let window = WindowInfo(
            id: 3, app: app, title: "Plan", frame: Rect(x: 0, y: 0, width: 10, height: 10),
            onScreen: true, minimized: false, focused: true, main: true, subrole: nil, hasSheet: false
        )
        let watch = BrowserWatch()
        let handle = ElementKey(AXUIElementCreateApplication(1))
        let notice = Notice(kind: "tabChanged", message: "Another tab.")
        await watch.keep(notice, for: window, owner: "a#1")
        #expect(await RequestCaller.$owner.withValue("b#2") { await watch.due(for: window, handle, of: app) } == nil)
        let failure = FailureSteps()
        await RequestCaller.$owner.withValue("a#1") {
            await RequestCaller.$failure.withValue(failure) { #expect(await watch.due(for: window, handle, of: app) == notice) }
            await RequestCaller.$failure.withValue(failure) { #expect(await watch.due(for: window, handle, of: app) == notice) }
            #expect(await watch.due(for: window, handle, of: app) == nil)
            await failure.run()
            #expect(await watch.due(for: window, handle, of: app) == notice)
        }
    }
}
