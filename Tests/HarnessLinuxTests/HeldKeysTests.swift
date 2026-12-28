import Foundation
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

struct HeldKeysTests {
    private final class Keys: Sendable {
        private let until: Mutex<ContinuousClock.Instant?>
        let told = Mutex<[Bool]>([])

        init(heldFor duration: Duration?) { until = Mutex(duration.map { .now + $0 }) }

        var isHeld: Bool { until.withLock { $0.map { $0 > .now } ?? true } }
    }

    private func held(agents: Duration = .milliseconds(80), moment: Duration = .milliseconds(30)) -> HeldKeys {
        HeldKeys(times: .init(agents: agents, persons: .seconds(5), interval: .milliseconds(5), moment: moment))
    }

    @Test func nothingWaitsWhereNothingIsHeld() async throws {
        let keys = Keys(heldFor: .zero)
        #expect(try await held().untilUp(isPersons: false) { keys.isHeld } == false)
    }

    @Test func whatTheUserAskedForGoesOnOnceTheKeysAreUp() async throws {
        let (held, keys) = (held(), Keys(heldFor: .milliseconds(150)))
        await held.start { isWaiting in keys.told.withLock { $0.append(isWaiting) } }
        #expect(try await held.untilUp(isPersons: true) { keys.isHeld })
        #expect(keys.told.withLock { $0 } == [true, false])
    }

    @Test func aShortWaitIsntTold() async throws {
        let (held, keys) = (held(moment: .seconds(2)), Keys(heldFor: .milliseconds(20)))
        await held.start { isWaiting in keys.told.withLock { $0.append(isWaiting) } }
        #expect(try await held.untilUp(isPersons: true) { keys.isHeld })
        #expect(keys.told.withLock { $0 }.isEmpty)
    }

    @Test func anAgentsStepIsRefusedAfterAMoment() async throws {
        let (held, keys) = (held(), Keys(heldFor: nil))
        await held.start { isWaiting in keys.told.withLock { $0.append(isWaiting) } }
        let error = await #expect(throws: RPCError.self) { try await held.untilUp(isPersons: false) { keys.isHeld } }
        #expect(error?.code == RPCErrorCode.inputBusy)
        #expect(error?.message.contains("nothing was done") == true)
        #expect(keys.told.withLock { $0 }.isEmpty)
    }

    @Test func whatWaitsIsDroppedWhenTheUserStopsIt() async throws {
        let (held, keys) = (held(), Keys(heldFor: nil))
        await held.start { isWaiting in keys.told.withLock { $0.append(isWaiting) } }
        let waiting = Task { try await held.untilUp(isPersons: true) { keys.isHeld } }
        while keys.told.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(5)) }
        await held.drop()
        let error = await #expect(throws: RPCError.self) { try await waiting.value }
        #expect(error?.code == RPCErrorCode.stoppedByUser)
        #expect(keys.told.withLock { $0 } == [true, false])
    }

    @Test func aStoppedAgentWaitsNoLonger() async throws {
        let error = await #expect(throws: RPCError.self) {
            try await held(agents: .seconds(5)).untilUp(isPersons: false, isStopped: { true }) { true }
        }
        #expect(error?.code == RPCErrorCode.stoppedByUser)
    }
}
