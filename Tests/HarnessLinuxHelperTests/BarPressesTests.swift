import Testing
@testable import HarnessLinuxHelper

struct BarPressesTests {
    @Test func aPressLastsUntilTheKeysComeUp() {
        var presses = BarPresses()
        let first = presses.press(at: 1_000)
        #expect(presses.held(first, at: 1_200) == 200)
        #expect(presses.release(at: 1_300) == first)
        #expect(presses.held(first, at: 1_400) == nil)
        #expect(presses.release(at: 1_500) == nil)
        #expect(presses.press(at: 2_000) == first + 1)
    }

    @Test func aReleaseThatArrivesFirstEndsThePressItBelongsTo() {
        var presses = BarPresses()
        #expect(presses.release(at: 1_100) == nil)
        let late = presses.press(at: 1_000)
        #expect(presses.held(late, at: 1_200) == nil)
        let next = presses.press(at: 1_300)
        #expect(presses.held(next, at: 1_350) == 50)
    }

    @Test func anOldReleaseDoesntEndANewPress() {
        var presses = BarPresses()
        let press = presses.press(at: 2_000)
        #expect(presses.release(at: 1_900) == nil)
        #expect(presses.held(press, at: 2_100) == 100)
    }
}
