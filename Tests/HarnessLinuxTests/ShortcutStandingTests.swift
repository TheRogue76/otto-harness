import Testing
@testable import HarnessLinux

struct ShortcutStandingTests {
    /// Shortcuts that are bound, on a desktop where all they need runs.
    private func kept() -> ShortcutStanding {
        var standing = ShortcutStanding()
        _ = standing.heard("portal", isThere: true)
        _ = standing.heard("desktop", isThere: true)
        standing.bound()
        return standing
    }

    @Test func bindsAtTheStart() {
        var standing = ShortcutStanding()
        #expect(standing.needsBinding)
        standing.bound()
        #expect(!standing.needsBinding)
    }

    @Test func aProgramThatIsToldOfLateTakesNothingAway() {
        var standing = ShortcutStanding()
        standing.bound()
        let isGone = standing.heard("portal", isThere: true) || standing.heard("desktop", isThere: true)
        #expect(!isGone)
        #expect(standing.state == .kept)
    }

    @Test(arguments: ["portal", "desktop"]) func eitherProgramTakesTheShortcutsWithIt(_ name: String) {
        var standing = kept()
        let isGone = standing.heard(name, isThere: false)
        #expect(isGone)
        #expect(standing.state == .lost)
        #expect(standing.needsBinding)
        let isGoneAgain = standing.heard(name, isThere: true)
        #expect(!isGoneAgain)
        standing.bound()
        #expect(standing.state == .kept)
    }

    @Test func aProgramThatWasReplacedTakesThemToo() {
        var standing = kept()
        let isGone = standing.heard("portal", isThere: true)
        #expect(isGone)
        #expect(standing.isThere("portal"))
    }

    @Test func triesAFewTimesAndAgainWhenSomethingArrives() {
        var standing = kept()
        _ = standing.heard("desktop", isThere: false)
        for wait in ShortcutStanding.waits {
            let next = standing.failed()
            #expect(next == wait)
            #expect(standing.needsBinding)
        }
        let last = standing.failed()
        #expect(last == nil)
        #expect(!standing.needsBinding)
        #expect(standing.state == .lost)
        _ = standing.heard("desktop", isThere: true)
        #expect(standing.needsBinding)
        for _ in 0...ShortcutStanding.waits.count { _ = standing.failed() }
        standing.tryAgain()
        #expect(standing.needsBinding)
    }

    @Test func doesNotAskAgainAfterARefusal() {
        var standing = kept()
        _ = standing.heard("portal", isThere: false)
        standing.refused()
        _ = standing.heard("portal", isThere: true)
        standing.tryAgain()
        #expect(!standing.needsBinding)
    }

    @Test func aSessionThatEndsIsLostOnce() {
        var standing = kept()
        let first = standing.lost(), second = standing.lost()
        #expect(first && !second)
    }
}
