import HarnessCore
import Synchronization
import Testing
@testable import HarnessLinux

/// A clock the tests move by hand, on which an app reports changes at set times.
private final class Timeline: Sendable {
    private struct State {
        var elapsed = Duration.zero
        var pending: [Duration]
    }

    let counter = ChangeCounter()
    private let base = ContinuousClock.now
    private let state: Mutex<State>

    /// `changes` are the times, in milliseconds from the start, at which the app reports a change.
    init(changes: [Int] = []) {
        state = Mutex(State(pending: changes.sorted().map { .milliseconds($0) }))
    }

    var now: ContinuousClock.Instant { base + state.withLock(\.elapsed) }

    /// Milliseconds since the start.
    var elapsed: Int { state.withLock { Int($0.elapsed / .milliseconds(1)) } }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.elapsed += duration
            let due = state.pending.filter { $0 <= state.elapsed }
            state.pending.removeFirst(due.count)
            return due
        }
        for time in due { counter.note(at: base + time) }
    }

    /// `pacer` running on this timeline.
    func driving(_ pacer: SettlePacer) -> SettlePacer {
        var pacer = pacer
        pacer.now = { self.now }
        pacer.sleep = { self.advance(by: $0) }
        return pacer
    }
}

/// When the early read happened, in milliseconds after the action, for a patient or a hurried
/// pacer, with or without a watch on the app's changes.
private func earlyReadTime(patient: Bool, changes: [Int] = [], watched: Bool = true) async -> Int {
    let timeline = Timeline(changes: changes)
    let pacer = timeline.driving(patient ? LinuxDesktop.patientPacer : LinuxDesktop.earlyPacer)
    return await LinuxDesktop.earlyRead(watched ? ChangeWatch(timeline.counter) : nil, pacer: pacer) { timeline.elapsed }
}

struct EarlyReadTests {
    @Test func aPatientReadWaitsForAPressThatLandsLate() async {
        let read = await earlyReadTime(patient: true, changes: [250])
        #expect(read >= 295 && read <= 320)
    }

    @Test func aPatientReadWithNoChangeComesWhenTheUsualWaitWould() async {
        #expect(await earlyReadTime(patient: true) == 300)
        #expect(await earlyReadTime(patient: true, watched: false) == 300)
    }

    @Test func aPatientReadOfAnAppThatActsAtOnceStaysEarly() async {
        let read = await earlyReadTime(patient: true, changes: [5])
        #expect(read >= 50 && read <= 70)
    }

    @Test func otherActionsReadAfter50MillisecondsWithNoChange() async {
        #expect(await earlyReadTime(patient: false) == 50)
        #expect(await earlyReadTime(patient: false, watched: false) == 50)
    }
}
