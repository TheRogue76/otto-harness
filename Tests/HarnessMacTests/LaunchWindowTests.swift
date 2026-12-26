import Foundation
import HarnessCore
import HarnessProtocol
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
}

struct FrontKeeperTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)
    private typealias Watch = FrontKeeper.Watch

    @Test func theFrontGoesToTheAppThatHadItLast() {
        var watch = Watch(last: 5, launched: 9)
        #expect(watch.look(front: 5, at: start, userActed: false, isTaken: false) == .wait)
        #expect(watch.look(front: 7, at: start, userActed: false, isTaken: false) == .wait)
        #expect(watch.look(front: 9, at: start, userActed: false, isTaken: false) == .giveBack(7))
    }

    @Test func anAppThatComesForwardTwiceIsGivenBackTwiceAndThenLeft() {
        var watch = Watch(last: 5, launched: 9)
        #expect(watch.look(front: 9, at: start, userActed: false, isTaken: false) == .giveBack(5))
        #expect(watch.look(front: 5, at: start.addingTimeInterval(0.1), userActed: false, isTaken: false) == .wait)
        #expect(watch.look(front: 9, at: start.addingTimeInterval(0.2), userActed: false, isTaken: false) == .giveBack(5))
        #expect(watch.look(front: 9, at: start.addingTimeInterval(1.2), userActed: false, isTaken: false) == .stop)
    }

    @Test func aUserWhoDoesSomethingIsLeftAlone() {
        var watch = Watch(last: 5, launched: 9)
        #expect(watch.look(front: 9, at: start, userActed: true, isTaken: false) == .stop)
    }

    @Test func anotherSessionsRealInputKeepsTheFront() {
        var watch = Watch(last: 5, launched: 9)
        #expect(watch.look(front: 9, at: start, userActed: false, isTaken: true) == .wait)
        #expect(watch.look(front: 9, at: start.addingTimeInterval(3), userActed: false, isTaken: false) == .giveBack(5))
    }

    @Test func anAppThatWasInFrontAlreadyStaysThere() {
        var watch = Watch(last: 9, launched: 9)
        #expect(watch.look(front: 9, at: start, userActed: false, isTaken: false) == .stop)
    }
}

struct LaunchTargetTests {
    @Test func aPathMeansTheAppThatRunsFromIt() {
        let bundle = URL(fileURLWithPath: "/Applications/Plan.app")
        #expect(LaunchTarget.isPath("/Applications/Plan.app", of: bundle) && LaunchTarget.isPath("/Applications/Plan.app/", of: bundle))
        #expect(!LaunchTarget.isPath("Plan", of: bundle) && !LaunchTarget.isPath("/Applications/Other.app", of: bundle) && !LaunchTarget.isPath("/x", of: nil))
        let home = URL(fileURLWithPath: ("~/Applications/Plan.app" as NSString).expandingTildeInPath)
        #expect(LaunchTarget.isPath("~/Applications/Plan.app", of: home))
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
        #expect(try await Departures().hasLeft(process.processIdentifier, context: .unattended))
        #expect(try await !Departures().hasLeft(getpid(), context: .unattended))
        let asked = Departures()
        asked.note(getpid())
        #expect(try await !asked.hasLeft(getpid(), patience: 0.1, context: .unattended))
        let stopped = ActionContext(owner: "a#1", ownerName: "A") { true }
        await #expect(throws: RPCError.self) { try await asked.hasLeft(getpid(), context: stopped) }
    }
}
