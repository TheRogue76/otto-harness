import Foundation
@testable import HarnessCore
import HarnessProtocol
import Synchronization
import Testing

/// A gate that records what it was asked, in order; pairing and live mode each start approved or
/// not and are answered as the test decides.
private final class RecordingGate: PairingGate {
    private let state: Mutex<(paired: Bool, live: Bool, asks: [String])>
    let allowsPairing: Bool
    let allowsLive: Bool

    init(paired: Bool = true, live: Bool = false, allowsPairing: Bool = true, allowsLive: Bool = true) {
        state = Mutex((paired, live, []))
        self.allowsPairing = allowsPairing
        self.allowsLive = allowsLive
    }

    var asks: [String] { state.withLock { $0.asks } }

    func isPaired(_ caller: CallerIdentity) async -> Bool { state.withLock { $0.paired } }

    func requestApproval(for caller: CallerIdentity) async -> Bool {
        state.withLock {
            $0.asks.append("pairing")
            if allowsPairing { $0.paired = true }
        }
        return allowsPairing
    }

    func isLiveApproved(_ caller: CallerIdentity) async -> Bool { state.withLock { $0.live } }

    func requestLiveApproval(for caller: CallerIdentity) async -> Bool {
        state.withLock {
            $0.asks.append("live")
            if allowsLive { $0.live = true }
        }
        return allowsLive
    }
}

/// An observer that records the live sessions it hears of.
private final class LiveObserver: RequestObserver {
    private let heard = Mutex<[String]>([])

    var events: [String] { heard.withLock { $0 } }

    func refusal(for request: RPCRequest, context: RequestContext) async -> RPCError? { nil }

    func didHandle(_ request: RPCRequest, context: RequestContext, response: RPCResponse, started: Date, milliseconds: Int) async {}

    func liveSession(started: Bool, asked: Bool, context: RequestContext) async {
        heard.withLock { $0.append(started ? "started\(asked ? " asked" : "")" : "ended") }
    }
}

private enum LiveEchoMethod: RPCMethod {
    static let name = "test.liveEcho"
    struct Params: Codable, Sendable { var live: Bool? }
    struct Result: Codable, Sendable { var ok: Bool }
}

private let agent = CallerIdentity(displayName: "Test Agent", key: "test|unsigned|test", chain: [])

private func router(_ gate: RecordingGate, observer: LiveObserver? = nil) -> Router {
    let router = Router(gate: gate, observer: observer)
    router.register(LiveStartMethod.self) { _, context in LiveStartMethod.Result(asked: context.askedForLive) }
    router.register(LiveEchoMethod.self) { _, _ in LiveEchoMethod.Result(ok: true) }
    return router
}

private func request(_ method: String, live: Bool? = nil, id: Int = 1) -> RPCRequest {
    RPCRequest(id: id, method: method, params: live.map { .object(["live": .bool($0)]) } ?? .object([:]))
}

private func eventually(_ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
}

@Suite struct LiveGateTests {
    @Test func liveStartAsksAndSaysSo() async throws {
        let gate = RecordingGate()
        let response = await router(gate).handle(request(LiveStartMethod.name), context: RequestContext(caller: agent))
        #expect(try response.result?.decode(as: LiveStartMethod.Result.self).asked == true)
        #expect(gate.asks == ["live"])
    }

    @Test func aRequestWithLiveAsks() async {
        let gate = RecordingGate()
        let response = await router(gate).handle(request(LiveEchoMethod.name, live: true), context: RequestContext(caller: agent))
        #expect(response.error == nil)
        #expect(gate.asks == ["live"])
    }

    @Test func aRequestWithoutLiveNeverAsks() async {
        let gate = RecordingGate()
        let routed = router(gate)
        _ = await routed.handle(request(LiveEchoMethod.name), context: RequestContext(caller: agent))
        _ = await routed.handle(request(LiveEchoMethod.name, live: false), context: RequestContext(caller: agent))
        #expect(gate.asks.isEmpty)
    }

    @Test func aRefusalNamesLiveMode() async {
        let gate = RecordingGate(allowsLive: false)
        let connection = ConnectionState()
        let response = await router(gate).handle(request(LiveStartMethod.name), context: RequestContext(caller: agent, connection: connection))
        #expect(response.error?.code == RPCErrorCode.pairingDenied)
        #expect(response.error?.message == "Test Agent isn't allowed to use live mode: the user declined, or didn't answer the prompt within 2 minutes. Starting a live session again asks again.")
        #expect(connection.isLive == false)
    }

    @Test func onceAllowedItIsNotAskedAgain() async throws {
        let gate = RecordingGate()
        let routed = router(gate)
        _ = await routed.handle(request(LiveStartMethod.name), context: RequestContext(caller: agent))
        let later = await routed.handle(request(LiveStartMethod.name), context: RequestContext(caller: agent))
        _ = await routed.handle(request(LiveEchoMethod.name, live: true), context: RequestContext(caller: agent))
        #expect(try later.result?.decode(as: LiveStartMethod.Result.self).asked == false)
        #expect(gate.asks == ["live"])
    }

    @Test func anUnpairedAgentIsAskedToPairFirst() async {
        let gate = RecordingGate(paired: false)
        let response = await router(gate).handle(request(LiveStartMethod.name), context: RequestContext(caller: agent))
        #expect(response.error == nil)
        #expect(gate.asks == ["pairing", "live"])
    }

    @Test func aDeniedPairingNeverAsksAboutLiveMode() async {
        let gate = RecordingGate(paired: false, allowsPairing: false)
        let response = await router(gate).handle(request(LiveStartMethod.name), context: RequestContext(caller: agent))
        #expect(response.error?.code == RPCErrorCode.pairingDenied)
        #expect(response.error?.message.contains("live mode") == false)
        #expect(gate.asks == ["pairing"])
    }

    @Test func theObserverHearsLiveSessionsStartAndEnd() async {
        let gate = RecordingGate()
        let observer = LiveObserver()
        let routed = router(gate, observer: observer)
        let first = ConnectionState()
        _ = await routed.handle(request(LiveStartMethod.name), context: RequestContext(caller: agent, connection: first))
        _ = await routed.handle(request(LiveEchoMethod.name, live: true, id: 2), context: RequestContext(caller: agent, connection: first))
        #expect(observer.events == ["started asked"])
        #expect(first.isLive)
        first.close()
        await eventually { observer.events.count == 2 }
        let second = ConnectionState()
        _ = await routed.handle(request(LiveStartMethod.name), context: RequestContext(caller: agent, connection: second))
        second.close()
        await eventually { observer.events.count == 4 }
        #expect(observer.events == ["started asked", "ended", "started", "ended"])
    }

    @Test func aConnectionRunsWhatItWasGivenForItsCloseOnce() {
        let connection = ConnectionState()
        let runs = Mutex(0)
        connection.whenClosed { runs.withLock { $0 += 1 } }
        connection.close()
        connection.close()
        #expect(runs.withLock { $0 } == 1)
        connection.whenClosed { runs.withLock { $0 += 1 } }
        #expect(runs.withLock { $0 } == 2)
    }

    @Test func becomingLiveHappensOnce() {
        let connection = ConnectionState()
        #expect(connection.becomeLive())
        #expect(connection.becomeLive() == false)
        #expect(connection.isLive)
    }

    @Test func liveStartIsInTheActivityAndTheJournal() {
        let start = request(LiveStartMethod.name)
        let response = RPCResponse(id: 1, result: .object(["asked": .bool(true)]))
        let entry = ActivityDescriber.entry(for: start, response: response, agentKey: agent.instanceKey, agentName: agent.displayName)
        #expect(entry?.summary == "started a live session")
        #expect(entry?.isAction == false)
        #expect(!Journal.skipped.contains(LiveStartMethod.name))
        let journaled = Journal.entry(for: start, response: response, caller: agent, session: "s", milliseconds: 3, at: Date())
        #expect(journaled.method == LiveStartMethod.name)
        #expect(journaled.error == nil)
    }
}
