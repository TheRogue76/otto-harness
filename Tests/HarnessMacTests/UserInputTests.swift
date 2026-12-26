import Foundation
import Testing
@testable import HarnessMac

struct InputLogTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test func aKeyAwayFromOttosOwnIsTheUsers() {
        var log = InputLog()
        log.posted(keyboard: true, at: at(0.1))
        log.saw(.key, at: at(0.4))
        #expect(log.last([.key]) == at(0.4))
    }

    @Test func ottosOwnKeysAreNot() {
        var log = InputLog()
        log.posted(keyboard: true, at: at(0.3))
        log.saw(.key, at: at(0.32))
        log.saw(.key, at: at(0.5))
        #expect(log.last() == nil)
    }

    @Test func whatTheUserDidIsKnownStillAfterOttosEvents() {
        var log = InputLog()
        log.saw(.key, at: at(1))
        log.saw(.motion, at: at(2))
        for step in 0..<50 { log.posted(keyboard: true, at: at(5 + Double(step) * 0.02)) }
        log.saw(.key, at: at(5.98))
        log.posted(keyboard: false, at: at(7))
        log.saw(.motion, at: at(7.01))
        #expect(log.last([.key]) == at(1) && log.last() == at(2))
        log.saw(.key, at: at(8))
        #expect(log.last([.key]) == at(8))
    }

    @Test func ottosKeysSayNothingOfTheMouse() {
        var log = InputLog()
        log.posted(keyboard: true, at: at(1))
        log.saw(.click, at: at(1.05))
        log.saw(.modifier, at: at(1.05))
        #expect(log.last([.click]) == at(1.05) && log.last([.modifier]) == nil)
    }

    @Test func anEventInTheMiddleOfALongRunOfOttosIsOttos() {
        var log = InputLog()
        for step in 0...100 { log.posted(keyboard: false, at: at(Double(step) * 0.1)) }
        #expect(log.isOwn(.motion, at: at(3)) && log.isOwn(.click, at: at(-0.2)) && !log.isOwn(.motion, at: at(10.6)))
    }
}
