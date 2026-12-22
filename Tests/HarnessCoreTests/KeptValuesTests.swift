import HarnessCore
import Synchronization
import Testing

/// A clock the tests move by hand.
private final class HandClock: Sendable {
    private let base = ContinuousClock.now
    private let elapsed = Mutex(Duration.zero)

    var now: ContinuousClock.Instant { base + elapsed.withLock { $0 } }

    func advance(by duration: Duration) {
        elapsed.withLock { $0 += duration }
    }
}

struct KeptValuesTests {
    @Test func aValueComesBackUnderTheSameBasis() {
        let kept = KeptValues<Int, String, String>(capacity: 4)
        #expect(kept.value(for: 1, basis: "a") == nil)
        kept.keep("one", for: 1, basis: "a")
        #expect(kept.value(for: 1, basis: "a") == "one")
        #expect(kept.value(for: 1, basis: "a") == "one")
        #expect(kept.value(for: 2, basis: "a") == nil)
    }

    @Test func aValueUnderAnotherBasisIsDropped() {
        let kept = KeptValues<Int, String, String>(capacity: 4)
        kept.keep("one", for: 1, basis: "a")
        #expect(kept.value(for: 1, basis: "b") == nil)
        #expect(kept.value(for: 1, basis: "a") == nil)
        #expect(kept.count == 0)
    }

    @Test func aValueOutlivesItsLifetimeAndIsDropped() {
        let clock = HandClock()
        let kept = KeptValues<Int, String, String>(capacity: 4, lifetime: .seconds(2), now: { clock.now })
        kept.keep("one", for: 1, basis: "a")
        clock.advance(by: .milliseconds(1999))
        #expect(kept.value(for: 1, basis: "a") == "one")
        clock.advance(by: .milliseconds(1))
        #expect(kept.value(for: 1, basis: "a") == nil)
        #expect(kept.count == 0)
    }

    @Test func keepingAgainRenewsTheLifetime() {
        let clock = HandClock()
        let kept = KeptValues<Int, String, String>(capacity: 4, lifetime: .seconds(2), now: { clock.now })
        kept.keep("one", for: 1, basis: "a")
        clock.advance(by: .milliseconds(1500))
        kept.keep("uno", for: 1, basis: "b")
        clock.advance(by: .milliseconds(1500))
        #expect(kept.value(for: 1, basis: "b") == "uno")
    }

    @Test func usingAValueDoesNotRenewItsLifetime() {
        let clock = HandClock()
        let kept = KeptValues<Int, String, String>(capacity: 4, lifetime: .seconds(2), now: { clock.now })
        kept.keep("one", for: 1, basis: "a")
        clock.advance(by: .milliseconds(1500))
        #expect(kept.value(for: 1, basis: "a") == "one")
        clock.advance(by: .milliseconds(500))
        #expect(kept.value(for: 1, basis: "a") == nil)
    }

    @Test func theLeastRecentlyUsedGoesFirstPastCapacity() {
        let kept = KeptValues<Int, String, String>(capacity: 2)
        kept.keep("one", for: 1, basis: "a")
        kept.keep("two", for: 2, basis: "a")
        #expect(kept.value(for: 1, basis: "a") == "one")
        kept.keep("three", for: 3, basis: "a")
        #expect(kept.count == 2)
        #expect(kept.value(for: 2, basis: "a") == nil)
        #expect(kept.value(for: 1, basis: "a") == "one")
        #expect(kept.value(for: 3, basis: "a") == "three")
    }

    @Test func forgettingDropsOneKey() {
        let kept = KeptValues<Int, String, String>(capacity: 4)
        kept.keep("one", for: 1, basis: "a")
        kept.keep("two", for: 2, basis: "a")
        kept.forget(1)
        #expect(kept.value(for: 1, basis: "a") == nil)
        #expect(kept.value(for: 2, basis: "a") == "two")
    }

    @Test func valuesThatHoldWhateverTheFactsNeedNoBasis() {
        let kept = KeptValues<String, Bool, [String]>(capacity: 8)
        kept.keep(["Hello, Otto"], for: "digest")
        #expect(kept.value(for: "digest") == ["Hello, Otto"])
        #expect(kept.value(for: "other") == nil)
    }
}
