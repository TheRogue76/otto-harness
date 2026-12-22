import Foundation
import Synchronization
import Testing
@testable import HarnessLinux

/// A clock that moves only when told to or when something sleeps on it, and the sleeps taken.
private final class TestClock: Sendable {
    private let state = Mutex<(now: ContinuousClock.Instant, slept: [Duration])>((.now, []))

    var now: ContinuousClock.Instant { state.withLock { $0.now } }
    var slept: [Duration] { state.withLock { $0.slept } }

    func advance(_ duration: Duration) { state.withLock { $0.now += duration } }

    func sleep(_ duration: Duration) {
        state.withLock {
            $0.now += duration
            $0.slept.append(duration)
        }
    }

    func pacer() -> PressPacer {
        PressPacer(now: { self.now }, sleep: { self.sleep($0) })
    }
}

struct PressPacerTests {
    @Test func aSecondPressOfTheSameElementWaitsOutTheWindow() async throws {
        let clock = TestClock()
        let pacer = clock.pacer()
        try await pacer.press(":1.5 /a") {}
        clock.advance(.milliseconds(80))
        try await pacer.press(":1.5 /a") {}
        #expect(clock.slept == [.milliseconds(190)])
    }

    @Test func anotherElementDoesntWait() async throws {
        let clock = TestClock()
        let pacer = clock.pacer()
        try await pacer.press(":1.5 /a") {}
        clock.advance(.milliseconds(80))
        try await pacer.press(":1.5 /b") {}
        try await pacer.press(":1.6 /a") {}
        #expect(clock.slept.isEmpty)
    }

    @Test func theSameElementAfterTheWindowDoesntWait() async throws {
        let clock = TestClock()
        let pacer = clock.pacer()
        try await pacer.press(":1.5 /a") {}
        clock.advance(.milliseconds(300))
        try await pacer.press(":1.5 /a") {}
        #expect(clock.slept.isEmpty)
    }

    @Test func theWindowCountsFromWhenThePressReturned() async throws {
        let clock = TestClock()
        let pacer = clock.pacer()
        try await pacer.press(":1.5 /a") { clock.advance(.milliseconds(100)) }
        clock.advance(.milliseconds(200))
        try await pacer.press(":1.5 /a") {}
        #expect(clock.slept == [.milliseconds(70)])
    }

    @Test func aFailedPressIsntRecorded() async throws {
        let clock = TestClock()
        let pacer = clock.pacer()
        await #expect(throws: CancellationError.self) { try await pacer.press(":1.5 /a") { throw CancellationError() } }
        try await pacer.press(":1.5 /a") {}
        #expect(clock.slept.isEmpty)
    }

    @Test func oldEntriesAreDropped() async throws {
        let clock = TestClock()
        let pacer = clock.pacer()
        try await pacer.press(":1.5 /a") {}
        try await pacer.press(":1.5 /b") {}
        #expect(pacer.recorded == 2)
        clock.advance(.milliseconds(300))
        try await pacer.press(":1.5 /c") {}
        #expect(pacer.recorded == 1)
        clock.advance(.milliseconds(300))
        #expect(pacer.delay(for: ":1.5 /c") == nil)
        #expect(pacer.recorded == 0)
    }
}
