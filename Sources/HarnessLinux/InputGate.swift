import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization

/// Holds agents' real mouse and keyboard back while a window of Otto's is to have the user's keys.
/// Everything a step sends goes through it, whatever the compositor.
public final class InputGate: Sendable {
    /// What keeps the gate closed: a process, until it's gone, or a time.
    private enum Hold {
        case process(Int32, startedAt: String)
        case until(ContinuousClock.Instant)
    }

    private struct State {
        var hold: Hold?
        /// How many parts of steps are being sent.
        var underWay = 0
        var lastSent: ContinuousClock.Instant?
        var lastKeys: ContinuousClock.Instant?
        var waiting: [CheckedContinuation<Void, Never>] = []
        /// What makes each step that has the devices let go of them.
        var steps: [ObjectIdentifier: @Sendable () async -> Void] = [:]
    }

    private let state = Mutex(State())
    private let limit: Duration
    private let grace: Duration
    private let processes: LinuxProcesses

    /// `limit` is how long it stays closed when closed for no process, and `grace` how long the
    /// compositor gets to hand the last thing sent to its window.
    init(limit: Duration = .seconds(60), grace: Duration = .milliseconds(50), processes: LinuxProcesses = LinuxProcesses()) {
        self.limit = limit
        self.grace = grace
        self.processes = processes
    }

    /// Stops all real input of agents, and returns once none is on its way and nothing is held down.
    /// It stays closed until `open`, but no longer than `process` runs, or without one than a minute
    /// after the last call.
    public func close(for process: Int32? = nil) async {
        state.withLock { state in
            state.hold = if let process {
                processes.startTime(of: process).map { .process(process, startedAt: $0) }
            } else {
                .until(.now + limit)
            }
        }
        await finished()
        for letGo in state.withLock({ Array($0.steps.values) }) { await letGo() }
        await finished()
        if let rest = state.withLock({ $0.lastSent }).map({ $0 + grace - .now }), rest > .zero { try? await Task.sleep(for: rest) }
    }

    /// Lets agents use the real mouse and keyboard again.
    public func open() {
        state.withLock { $0.hold = nil }
    }

    /// Whether real input is held back now.
    public var isClosed: Bool {
        state.withLock { isHeld($0.hold) }
    }

    /// Notes that an agent sends keys now.
    func noteKeys() { state.withLock { $0.lastKeys = .now } }

    /// Whether an agent sent keys at most `time` ago, which may have been a shortcut's.
    public func hasTyped(within time: Duration) -> Bool { state.withLock { $0.lastKeys.map { .now - $0 <= time } ?? false } }

    /// Runs `part`, which sends one part of a step, or throws `refusal` when the gate is closed.
    func pass(orThrow refusal: @autoclosure () -> RPCError = InputGate.nothingDone, _ part: () async throws -> Void) async throws {
        let isOpen = state.withLock { state in
            guard !isHeld(state.hold) else { return false }
            state.underWay += 1
            return true
        }
        guard isOpen else { throw refusal() }
        defer { end() }
        try await part()
    }

    /// Runs `part`, which lets go of something, even while the gate is closed.
    func letGo(_ part: () async throws -> Void) async rethrows {
        state.withLock { $0.underWay += 1 }
        defer { end() }
        try await part()
    }

    /// Has `letGo` called when the gate closes, until the step leaves.
    func enter(_ step: ObjectIdentifier, letGo: @escaping @Sendable () async -> Void) {
        state.withLock { $0.steps[step] = letGo }
    }

    func leave(_ step: ObjectIdentifier) {
        state.withLock { _ = $0.steps.removeValue(forKey: step) }
    }

    static let nothingDone = RPCError(
        code: RPCErrorCode.failed,
        message: "The user has \(HarnessProduct.displayName)'s bar open, so nothing was done. Try again once it's closed."
    )

    private func isHeld(_ hold: Hold?) -> Bool {
        switch hold {
        case nil: false
        case .process(let pid, let startedAt): processes.startTime(of: pid) == startedAt
        case .until(let end): ContinuousClock.now < end
        }
    }

    private func end() {
        let waiting = state.withLock { state in
            state.underWay -= 1
            state.lastSent = .now
            guard state.underWay == 0 else { return [CheckedContinuation<Void, Never>]() }
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }

    /// Waits until nothing is being sent.
    private func finished() async {
        await withCheckedContinuation { continuation in
            let isIdle = state.withLock { state in
                guard state.underWay > 0 else { return true }
                state.waiting.append(continuation)
                return false
            }
            if isIdle { continuation.resume() }
        }
    }
}
