import Foundation
import Testing
@testable import HarnessCore

struct MenuAgeTests {
    private let age = MenuAge()
    private let start = ContinuousClock.now
    private let menu = MenuAge.Place(app: 7, path: ["format", "font"])
    private let bold = MenuAge.Place(app: 7, path: ["format", "font", "bold"])
    private let off = MenuAge.ItemState(isEnabled: true, mark: nil)
    private let on = MenuAge.ItemState(isEnabled: true, mark: "✓")

    private func at(_ milliseconds: Int) -> ContinuousClock.Instant { start + .milliseconds(milliseconds) }

    /// Reads the font menu from `began` to `ended`; whether it was sure to be new, and until when it holds.
    @discardableResult
    private func read(_ began: Int, _ ended: Int) -> (isNew: Bool, until: ContinuousClock.Instant) {
        let reading = age.began(menu, now: at(began))
        return (reading.isNew, age.ended(reading, now: at(ended)))
    }

    @Test func anItemChosenSinceTheLastLookIsWaitedForUntilTheNext() {
        #expect(age.behind(in: menu, now: at(0)).isEmpty)
        read(0, 10)
        #expect(age.behind(in: menu, now: at(15)).isEmpty)
        age.chose(bold, in: off, now: at(20))
        #expect(age.behind(in: menu, now: at(150)) == [.init(item: bold, state: off, until: at(1040))])
        #expect(age.behind(in: MenuAge.Place(app: 8, path: menu.path), now: at(150)).isEmpty)
        #expect(age.behind(in: MenuAge.Place(app: 7, path: ["edit"]), now: at(150)).isEmpty)
        #expect(age.behind(in: menu, now: at(1040)).isEmpty)
    }

    @Test func aLookWhileTheItemStillShowedAsBeforeChangesNothing() {
        read(0, 10)
        age.chose(bold, in: off, now: at(20))
        #expect(read(200, 210).isNew == false)
        age.found(bold, in: off)
        #expect(age.behind(in: menu, now: at(220)).map(\.until) == [at(1040)])
    }

    @Test func aMenuSeenToHaveChangedIsAsItIsNow() {
        read(0, 10)
        age.chose(bold, in: off, now: at(20))
        age.refreshed(menu, now: at(400))
        #expect(age.behind(in: menu, now: at(401)).isEmpty)
    }

    @Test func anItemThatChoosingLeavesAsItWasIsNotWaitedForAgain() {
        read(0, 10)
        age.chose(bold, in: off, now: at(20))
        #expect(read(1040, 1050).isNew)
        age.found(bold, in: off)
        age.chose(bold, in: off, now: at(1060))
        #expect(age.behind(in: menu, now: at(1100)).isEmpty)
        #expect(read(2090, 2095).isNew)
        age.found(bold, in: on)
        age.chose(bold, in: on, now: at(2100))
        #expect(age.behind(in: menu, now: at(2110)).count == 1)
    }

    @Test func aReadTheAppWasSlowToAnswerHoldsFromItsEnd() {
        #expect(read(0, 300).until == at(1330))
        #expect(read(500, 510).isNew == false)
        let doubtful = read(1100, 1110)
        #expect(!doubtful.isNew && doubtful.until == at(2140))
        age.chose(bold, in: off, now: at(1120))
        #expect(age.behind(in: menu, now: at(1500)).map(\.until) == [at(2140)])
        #expect(read(2140, 2150).isNew)
    }
}
