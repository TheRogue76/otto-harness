import Foundation
import Testing
@testable import HarnessMac

struct LaunchWindowTests {
    private func window(_ id: UInt32, next: Bool = false, own: Bool = false, taken: Bool = false) -> LaunchWindow.Candidate {
        LaunchWindow.Candidate(id: id, isNext: next, isOwn: own, isTaken: taken)
    }

    @Test func aTabGoesWhereTheBrowserPutsItUnlessAnotherSessionWorksThere() {
        #expect(LaunchWindow.choose(among: [window(1), window(2, next: true)]) == 2)
        #expect(LaunchWindow.choose(among: [window(1), window(2, next: true, taken: true)]) == 1)
        #expect(LaunchWindow.choose(among: [window(1, taken: true), window(2, next: true, taken: true)]) == 2)
        #expect(LaunchWindow.choose(among: []) == nil)
    }

    @Test func theSessionsOwnWindowComesFirst() {
        #expect(LaunchWindow.choose(among: [window(1, next: true), window(2, own: true)]) == 2)
        #expect(LaunchWindow.choose(among: [window(1, own: true), window(2, next: true, own: true)]) == 2)
    }

    @Test func theFrontGoesBackOnlyWhenTheAppTookIt() {
        #expect(FrontKeeper.takesBack(previous: 5, frontmost: 9, launched: 9, clicked: false))
        #expect(!FrontKeeper.takesBack(previous: 5, frontmost: 9, launched: 9, clicked: true))
        #expect(!FrontKeeper.takesBack(previous: 5, frontmost: 5, launched: 9, clicked: false))
        #expect(!FrontKeeper.takesBack(previous: 5, frontmost: 7, launched: 9, clicked: false))
        #expect(!FrontKeeper.takesBack(previous: 9, frontmost: 9, launched: 9, clicked: false))
        #expect(!FrontKeeper.takesBack(previous: nil, frontmost: 9, launched: 9, clicked: false))
    }
}

struct DeparturesTests {
    @Test func anAppAskedToQuitCountsAsClosingForAWhile() {
        let departures = Departures()
        let now = Date()
        departures.note(77, at: now)
        #expect(departures.isAsked(77, now: now.addingTimeInterval(1)) && !departures.isAsked(78, now: now))
        #expect(!departures.isAsked(77, now: now.addingTimeInterval(Departures.memory + 1)))
    }

    @Test func anAppThatEndedHasLeftAndOneThatRunsHasNot() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        #expect(Departures.isGone(process.processIdentifier) && !Departures.isGone(getpid()))
        #expect(await Departures().hasLeft(process.processIdentifier))
        #expect(await !Departures().hasLeft(getpid()))
        let asked = Departures()
        asked.note(getpid())
        #expect(await !asked.hasLeft(getpid(), patience: 0.1))
    }
}
