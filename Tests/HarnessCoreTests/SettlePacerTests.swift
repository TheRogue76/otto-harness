import HarnessCore
import Synchronization
import Testing

/// A clock the tests move by hand, on which an app reports changes at set times.
private final class Timeline: Sendable {
    private struct State {
        var elapsed = Duration.zero
        var pending: [Duration]
        var reads: [Duration] = []
    }

    let counter = ChangeCounter()
    private let base = ContinuousClock.now
    private let state: Mutex<State>

    /// `changes` are the times, in milliseconds from the start, at which the app reports a change.
    init(changes: [Int] = []) {
        state = Mutex(State(pending: changes.sorted().map { .milliseconds($0) }))
    }

    var now: ContinuousClock.Instant { base + state.withLock(\.elapsed) }

    /// When each read began, in milliseconds from the start.
    var reads: [Int] { state.withLock { $0.reads.map { Int($0 / .milliseconds(1)) } } }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.elapsed += duration
            let due = state.pending.filter { $0 <= state.elapsed }
            state.pending.removeFirst(due.count)
            return due
        }
        for time in due { counter.note(at: base + time) }
    }

    /// Reads the UI, which takes `milliseconds`.
    func read(taking milliseconds: Int = 20) {
        state.withLock { $0.reads.append($0.elapsed) }
        advance(by: .milliseconds(milliseconds))
    }

    func pacer(silent: Int = 300) -> SettlePacer {
        SettlePacer(silent: .milliseconds(silent), now: { self.now }, sleep: { self.advance(by: $0) })
    }
}

@Suite struct SettlePacerTests {
    @Test func readsOnceTheChangesPause() async {
        let timeline = Timeline(changes: [5, 30])
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read() }
        #expect(outcome.pause == .quiet)
        #expect(outcome.reads == 1)
        #expect(outcome.changes == 2)
        #expect(timeline.reads == [110])
    }

    @Test func readsAfterTheOldFixedWaitWhenTheAppReportsNothing() async {
        let timeline = Timeline()
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read() }
        #expect(outcome.pause == .silent)
        #expect(outcome.reads == 1)
        #expect(outcome.changes == 0)
        #expect(timeline.reads == [300])
    }

    @Test func stopsWaitingForAnAppThatNeverGoesQuiet() async {
        let timeline = Timeline(changes: Array(stride(from: 10, through: 3000, by: 20)))
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read() }
        #expect(outcome.pause == .busy)
        #expect(outcome.reads == 1)
        #expect(timeline.reads == [310])
    }

    @Test func readsAgainWhenAChangeArrivesDuringARead() async {
        let timeline = Timeline(changes: [5, 95])
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read() }
        #expect(outcome.pause == .quiet)
        #expect(outcome.reads == 2)
        #expect(outcome.changes == 2)
        #expect(timeline.reads == [90, 180])
    }

    @Test func changesFromBeforeTheWaitStillLeaveTimeForTheEffect() async {
        let timeline = Timeline(changes: [10])
        let watch = ChangeWatch(timeline.counter)
        timeline.advance(by: .milliseconds(200))
        let outcome = await timeline.pacer().settle(watch) { timeline.read() }
        #expect(outcome.pause == .quiet)
        #expect(timeline.reads == [280])
    }

    @Test func aLateBurstGetsItsOwnTimeToFinish() async {
        let timeline = Timeline(changes: Array(stride(from: 250, through: 3000, by: 20)))
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read() }
        #expect(outcome.pause == .busy)
        #expect(timeline.reads == [550])
    }

    @Test func changesFromBeforeTheWatchDontCount() async {
        let timeline = Timeline(changes: [10])
        timeline.advance(by: .milliseconds(50))
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read() }
        #expect(outcome.pause == .silent)
        #expect(outcome.changes == 0)
    }

    @Test func readsAtMostTwiceWhileChangesKeepArriving() async {
        let timeline = Timeline(changes: Array(stride(from: 5, through: 5000, by: 90)))
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read() }
        #expect(outcome.pause == .quiet)
        #expect(outcome.reads == 2)
        #expect(timeline.reads == [90, 180])
    }

    @Test func readsAgainAtOnceWhenAChangeDuringASlowReadHasAlreadyGoneQuiet() async {
        let timeline = Timeline(changes: [5, 400])
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter)) { timeline.read(taking: 700) }
        #expect(outcome.reads == 2)
        #expect(timeline.reads == [90, 790])
    }

    @Test func readsAgainAtTheOldFixedWaitWhenAQuietReadShowsNoChange() async {
        let timeline = Timeline(changes: [5])
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter), read: { timeline.read() }, changed: { _ in false })
        #expect(outcome.pause == .quiet)
        #expect(outcome.reads == 2)
        #expect(outcome.changes == 1)
        #expect(timeline.reads == [90, 300])
    }

    @Test func trustsAQuietReadThatShowsAChange() async {
        let timeline = Timeline(changes: [5])
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter), read: { timeline.read() }, changed: { _ in true })
        #expect(outcome.pause == .quiet)
        #expect(outcome.reads == 1)
        #expect(timeline.reads == [90])
    }

    @Test func readsOnceAfterASilentWaitEvenWithoutAChange() async {
        let timeline = Timeline()
        let outcome = await timeline.pacer().settle(ChangeWatch(timeline.counter), read: { timeline.read() }, changed: { _ in false })
        #expect(outcome.pause == .silent)
        #expect(outcome.reads == 1)
        #expect(timeline.reads == [300])
    }
}
