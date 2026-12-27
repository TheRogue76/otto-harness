import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

struct InputGateTests {
    /// Writes down what it's sent; each part of a text takes `pace`, and `during` runs in the middle
    /// of the part it's for.
    private final class Recorder: RealInput {
        private let log = Mutex<[String]>([])
        let pace: Duration
        let during: @Sendable (String) async -> Void

        init(pace: Duration = .zero, during: @escaping @Sendable (String) async -> Void = { _ in }) {
            self.pace = pace
            self.during = during
        }

        var sent: [String] { log.withLock { $0 } }

        private func note(_ event: String) async {
            await during(event)
            if pace > .zero { try? await Task.sleep(for: pace) }
            log.withLock { $0.append(event) }
        }

        func move(to point: CGPoint) async throws { await note("move") }
        func button(_ button: UInt32, pressed: Bool) async throws { await note(pressed ? "press" : "release") }
        func scroll(dx: Double, dy: Double, send: Send) async throws { try await send(0) { await note("scroll") } }
        func hold(_ modifiers: UInt32) async throws { await note("hold \(modifiers)") }
        func type(_ text: String, send: Send) async throws {
            for character in text { try await send(1) { await note(String(character)) } }
        }
        func tap(_ key: String, modifiers: UInt32, send: Send) async throws { try await send(0) { await note("tap \(key)") } }
        func flush() async throws { await note("flush") }
        func release() async { await note("done") }
    }

    private func input(_ devices: Recorder, _ gate: InputGate) -> AgentInput {
        AgentInput(devices: devices, own: OwnUI.Build(variant: .release, helper: "/opt/otto/otto-helper"), gate: gate) { Scene(windows: [], screens: []) }
    }

    private func message(_ body: () async throws -> Void) async -> String? {
        do {
            try await body()
            return nil
        } catch {
            return (error as? RPCError)?.message
        }
    }

    @Test func nothingIsSentWhileClosed() async throws {
        let gate = InputGate(), devices = Recorder(), input = input(devices, gate)
        await gate.close()
        await gate.close()
        #expect(gate.isClosed)
        let steps: [() async throws -> Void] = [
            { try await input.move(to: .zero) }, { try await input.button(0x110, pressed: true) }, { try await input.scroll(dx: 0, dy: 5) },
            { try await input.hold(4) }, { try await input.type("hello") }, { try await input.tap("Return", modifiers: 0) },
        ]
        for step in steps { #expect(await message(step) == InputGate.nothingDone.message) }
        #expect(devices.sent.isEmpty)
        gate.open()
        gate.open()
        #expect(!gate.isClosed)
        try await input.type("ok")
        #expect(devices.sent == ["o", "k"])
    }

    @Test func keysAreToldFromThePointer() async throws {
        let gate = InputGate(), input = input(Recorder(), gate)
        try await input.move(to: .zero)
        #expect(!gate.hasTyped(within: .seconds(60)))
        try await input.tap("space", modifiers: 12)
        #expect(gate.hasTyped(within: .seconds(60)))
        try await Task.sleep(for: .milliseconds(5))
        #expect(!gate.hasTyped(within: .milliseconds(1)))
    }

    @Test func aLongTextStopsAndSaysHowFarItCame() async throws {
        let gate = InputGate(grace: .zero), typed = Mutex(0)
        let devices = Recorder(pace: .milliseconds(5)) { _ in typed.withLock { $0 += 1 } }
        let input = input(devices, gate)
        let step = Task { await message { try await input.type(String(repeating: "a", count: 200)) } }
        while typed.withLock({ $0 }) < 10 { await Task.yield() }
        await gate.close()
        let count = devices.sent.filter { $0 == "a" }.count
        #expect((10..<200).contains(count))
        #expect(await step.value == AgentInput.cutShort(after: count, of: 200).message)
        try await Task.sleep(for: .milliseconds(30))
        #expect(devices.sent.filter { $0 == "a" }.count == count)
    }

    @Test func closingWaitsForWhatIsOnItsWay() async throws {
        let gate = InputGate(grace: .zero), started = Mutex(false)
        let devices = Recorder(pace: .milliseconds(60)) { _ in started.withLock { $0 = true } }
        let input = input(devices, gate)
        let step = Task { try await input.tap("Return", modifiers: 0) }
        while !started.withLock({ $0 }) { await Task.yield() }
        #expect(devices.sent.isEmpty)
        await gate.close()
        #expect(devices.sent == ["tap Return", "flush"])
        try await step.value
    }

    @Test func theLastThingSentGetsAMomentToArrive() async throws {
        let gate = InputGate(grace: .milliseconds(80))
        try await gate.pass {}
        let started = ContinuousClock.now
        await gate.close()
        #expect(ContinuousClock.now - started > .milliseconds(60))
        gate.open()
        let again = ContinuousClock.now
        await gate.close()
        #expect(ContinuousClock.now - again < .milliseconds(60))
    }

    @Test func whatAStepHoldsIsLetGoBeforeClosingReturns() async throws {
        let gate = InputGate(), devices = Recorder(), input = input(devices, gate)
        try await input.hold(4)
        try await input.move(to: .zero)
        try await input.button(0x110, pressed: true)
        await gate.close()
        #expect(devices.sent == ["hold 4", "move", "press", "release", "hold 0", "flush"])
        #expect(await message { try await input.button(0x110, pressed: false) } == AgentInput.stoppedPartway.message)
        #expect(await message { try await input.move(to: .zero) } == AgentInput.stoppedPartway.message)
        try await input.hold(0)
        #expect(devices.sent.count == 6)
    }

    @Test func aStepThatIsOverIsLeftAlone() async throws {
        let gate = InputGate(), devices = Recorder(), input = input(devices, gate)
        try await input.type("a")
        try await input.flush()
        await input.release()
        await gate.close()
        #expect(devices.sent == ["a", "flush", "done"])
    }

    @Test func itOpensWhenTheProcessItWasClosedForEnds() async throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try sleeper.run()
        let gate = InputGate(limit: .zero)
        await gate.close(for: sleeper.processIdentifier)
        #expect(gate.isClosed)
        kill(sleeper.processIdentifier, SIGKILL)
        sleeper.waitUntilExit()
        #expect(!gate.isClosed)
        try await gate.pass {}
        await gate.close(for: sleeper.processIdentifier)
        #expect(!gate.isClosed)
    }

    @Test func closedForNoProcessItOpensAfterItsLimit() async throws {
        let gate = InputGate(limit: .milliseconds(80))
        await gate.close()
        #expect(gate.isClosed)
        try await Task.sleep(for: .milliseconds(120))
        #expect(!gate.isClosed)
        await gate.close()
        #expect(gate.isClosed)
    }

    @Test func aProcessIsToldFromALaterOneAndFromOneThatHasEnded() {
        let fields = (0..<30).map(String.init).joined(separator: " ")
        #expect(LinuxProcesses.startTime(fromStat: "7 (odd (name) S \(fields)") == "18")
        #expect(LinuxProcesses.startTime(fromStat: "7 (odd (name) Z \(fields)") == nil)
        #expect(LinuxProcesses.startTime(fromStat: "nonsense") == nil)
        #expect(LinuxProcesses().startTime(of: getpid()) != nil)
    }
}
