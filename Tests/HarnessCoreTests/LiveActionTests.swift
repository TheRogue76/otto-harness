import Foundation
@testable import HarnessClient
@testable import HarnessCore
import HarnessProtocol
import Synchronization
import Testing

/// The lines a connection sent, decoded.
private final class Wire: Sendable {
    private let lines = Mutex<[Data]>([])

    func append(_ line: Data) { lines.withLock { $0.append(line) } }

    var later: [LaterChanges] {
        lines.withLock { $0 }.compactMap { line in
            try? HarnessJSON.decoder.decode(RPCNotification.self, from: line).params?.decode(as: LaterChanges.self)
        }
    }

    var count: Int { lines.withLock { $0.count } }

    /// Waits up to `seconds` for a `done` line.
    func waitForDone(seconds: Double = 20) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if later.contains(where: \.done) { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }
}

private func connection(_ wire: Wire) -> ConnectionState {
    let state = ConnectionState()
    state.installNotificationSink { wire.append($0) }
    return state
}

private func context(_ state: ConnectionState, request: Int? = 7) -> RequestContext {
    RequestContext(caller: CallerIdentity(displayName: "Test", key: "test", chain: []), connection: state, request: request)
}

private func result(_ performed: String = "pressed button", notices: [Notice] = [], effect: String? = nil) -> ActionResult {
    ActionResult(
        app: AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1), window: nil, element: nil, performed: performed, via: "test",
        notices: notices, effect: effect
    )
}

private func change(_ label: String) -> UIChange {
    UIChange(kind: "changed", node: UINode(ref: "k1", role: "AXStaticText", label: label), before: UINode(ref: "k1", role: "AXStaticText", label: "0"))
}

private let early = Notice(kind: "editing", message: "Still editing.")
private let late = Notice(kind: "typedText", message: "Some text is missing.")

@Suite struct LiveProtocolTests {
    @Test func actParamsCarryLive() throws {
        let params = ActMethod.Params(target: Target(app: "Fixture"), element: nil, action: .press, live: true)
        let decoded = try JSONValue(encoding: params).decode(as: ActMethod.Params.self)
        #expect(decoded.live == true)
        let old = try HarnessJSON.decoder.decode(ActMethod.Params.self, from: Data(#"{"target":{"app":"Fixture"},"action":"press"}"#.utf8))
        #expect(old.live == nil)
        #expect(old.quick == nil)
    }

    @Test func resultsCarryFollowingOnlyWhenSet() throws {
        var reply = result()
        let plain = String(decoding: try HarnessJSON.encoder.encode(reply), as: UTF8.self)
        #expect(!plain.contains("following"))
        reply.following = true
        #expect(try JSONValue(encoding: reply).decode(as: ActionResult.self).following == true)
        let old = #"{"app":{"name":"A","pid":1},"performed":"p","via":"AX","changes":[],"moreChanges":0,"settledMilliseconds":0,"notices":[]}"#
        #expect(try HarnessJSON.decoder.decode(ActionResult.self, from: Data(old.utf8)).following == nil)
    }

    @Test func laterChangesRoundTripAsANotification() throws {
        let line = LaterChanges(
            request: 3, changes: [change("1")], moreChanges: 2, notices: [late], milliseconds: 310, done: true, cut: true,
            effect: "confirmed", suggestion: nil
        )
        let notification = RPCNotification(method: LaterChanges.method, params: try JSONValue(encoding: line))
        let data = try HarnessJSON.encoder.encode(notification)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("\"id\""))
        #expect(HarnessConnection.notification(in: data) == notification)
        #expect(try notification.params?.decode(as: LaterChanges.self) == line)
        let response = try HarnessJSON.encoder.encode(RPCResponse(id: 1, result: .object([:])))
        #expect(HarnessConnection.notification(in: response) == nil)
    }
}

@Suite struct LiveActionTests {
    @Test func withoutLiveOrASinkItIsAPlainCall() async throws {
        let wire = Wire()
        for (live, state, request) in [(nil, connection(wire), 7), (true, ConnectionState(), 7), (true, connection(wire), nil)] as [(Bool?, ConnectionState, Int?)] {
            let answer = try await LiveAction.run(live: live, context: context(state, request: request)) { reply in
                #expect(reply == nil)
                return result()
            }
            #expect(answer.following == nil)
            #expect(!state.hasLiveAction)
        }
        #expect(wire.count == 0)
    }

    @Test func anActionThatNeverRepliesEarlyAnswersOnce() async throws {
        let wire = Wire()
        let state = connection(wire)
        let answer = try await LiveAction.run(live: true, context: context(state)) { reply in
            #expect(reply != nil)
            return result(effect: "confirmed")
        }
        #expect(answer.following == nil)
        #expect(answer.effect == "confirmed")
        #expect(!state.hasLiveAction)
        #expect(wire.count == 0)
        await #expect(throws: RPCError.self) {
            _ = try await LiveAction.run(live: true, context: context(state)) { _ in
                throw RPCError(code: RPCErrorCode.failed, message: "nope")
            }
        }
        #expect(wire.count == 0)
    }

    @Test func repliesEarlyThenSendsLinesAndDone() async throws {
        let wire = Wire()
        let state = connection(wire)
        let answer = try await LiveAction.run(live: true, context: context(state)) { reply in
            var first = result(notices: [early])
            first.changes = [change("1")]
            reply?.reply(first)
            reply?.reply(result("ignored"))
            reply?.send([])
            reply?.send([change("2")])
            try await Task.sleep(for: .milliseconds(50))
            reply?.send((0..<45).map { change(String($0)) })
            return result(notices: [early, late], effect: "noChange")
        }
        #expect(answer.following == true)
        #expect(answer.changes == [change("1")])
        #expect(await wire.waitForDone())
        let lines = wire.later
        #expect(lines.count == 3)
        #expect(lines.allSatisfy { $0.request == 7 })
        #expect(lines[0].changes == [change("2")] && !lines[0].done)
        #expect(lines[1].changes.count == 40 && lines[1].moreChanges == 5)
        #expect(lines[2].done && lines[2].notices == [late] && lines[2].effect == "noChange" && lines[2].cut == nil)
        #expect(lines[2].milliseconds >= 50)
        #expect(!state.hasLiveAction)
    }

    @Test func theNextRequestCutsTheWait() async throws {
        let wire = Wire()
        let state = connection(wire)
        let started = ContinuousClock.now
        _ = try await LiveAction.run(live: true, context: context(state)) { reply in
            reply?.reply(result())
            await reply?.sleep(for: .seconds(20))
            reply?.send([change(reply?.isCut == true ? "cut" : "slept")])
            return result(effect: "confirmed")
        }
        #expect(state.hasLiveAction)
        await state.endLiveAction()
        #expect(ContinuousClock.now - started < .seconds(10))
        let lines = wire.later
        #expect(lines.count == 2)
        #expect(lines.first?.changes == [change("cut")])
        #expect(lines.last?.done == true && lines.last?.cut == true)
        #expect(!state.hasLiveAction)
    }

    @Test func aCutEndsTheSleepEarly() async {
        let state = connection(Wire())
        let reply = LiveReply(request: 1, connection: state)
        let started = ContinuousClock.now
        Task {
            try? await Task.sleep(for: .milliseconds(30))
            reply.cut()
        }
        await reply.sleep(for: .seconds(20))
        #expect(reply.isCut)
        #expect(ContinuousClock.now - started < .seconds(10))
        let again = ContinuousClock.now
        await reply.sleep(for: .seconds(20))
        #expect(ContinuousClock.now - again < .seconds(10))
    }

    @Test func anUncutSleepLastsItsDuration() async {
        let reply = LiveReply(request: 1, connection: connection(Wire()))
        let started = ContinuousClock.now
        await reply.sleep(for: .milliseconds(100))
        #expect(ContinuousClock.now - started >= .milliseconds(100))
        #expect(!reply.isCut)
    }

    @Test func anErrorAfterTheReplyEndsInAFailedNotice() async throws {
        let wire = Wire()
        let state = connection(wire)
        let answer = try await LiveAction.run(live: true, context: context(state)) { reply in
            reply?.reply(result())
            throw RPCError(code: RPCErrorCode.failed, message: "The window went away.")
        }
        #expect(answer.following == true)
        #expect(await wire.waitForDone())
        let done = try #require(wire.later.last)
        #expect(done.notices == [Notice(kind: "failed", message: "The window went away.")])
    }

    @Test func heldLinesWaitForTheResponse() {
        let wire = Wire()
        let state = connection(wire)
        state.holdNotifications()
        state.notify(Data("one".utf8))
        #expect(wire.count == 0)
        state.releaseNotifications()
        #expect(wire.count == 1)
        state.notify(Data("two".utf8))
        #expect(wire.count == 2)
        state.close()
        state.notify(Data("three".utf8))
        #expect(wire.count == 2)
    }
}

private enum LiveTestMethod: RPCMethod {
    static let name = "test.live"
    struct Params: Codable, Sendable {
        /// `early` replies early, sends a change at once and another after 50 ms; `wait` replies
        /// early and waits 5 s unless cut.
        var mode: String
    }
    typealias Result = ActionResult
}

private enum PingMethod: RPCMethod {
    static let name = "test.ping"
    static let requiresPairing = false
    typealias Params = EmptyParams
    typealias Result = EmptyParams
}

private struct OpenGate: PairingGate {
    func isPaired(_ caller: CallerIdentity) async -> Bool { true }
    func requestApproval(for caller: CallerIdentity) async -> Bool { true }
}

private func startLiveServer() throws -> SocketServer {
    let router = Router(gate: OpenGate())
    router.register(LiveTestMethod.self) { params, context in
        try await LiveAction.run(live: true, context: context) { reply in
            reply?.reply(result())
            if params.mode == "wait" {
                await reply?.sleep(for: .seconds(20))
                reply?.send([change(reply?.isCut == true ? "cut" : "slept")])
            } else {
                reply?.send([change("1")])
                try await Task.sleep(for: .milliseconds(50))
                reply?.send([change("2")])
            }
            return result(effect: "confirmed")
        }
    }
    router.register(PingMethod.self) { _, _ in EmptyParams() }
    let server = SocketServer(path: "/tmp/mh-live-\(UUID().uuidString.prefix(8)).sock", router: router) { _ in
        CallerIdentity(displayName: "Test Agent", key: "test|unsigned|test", chain: [])
    }
    try server.start()
    return server
}

private func offPool<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        Thread { continuation.resume(with: Result { try work() }) }.start()
    }
}

/// What a raw line on the wire is: `response <id>`, `changes <request>` or `done <request>`, with
/// `cut` when the line says so.
private func describe(_ line: Data) -> String {
    if let notification = HarnessConnection.notification(in: line), let later = try? notification.params?.decode(as: LaterChanges.self) {
        return "\(later.done ? "done" : "changes") \(later.request)" + (later.cut == true ? " cut" : "")
    }
    let response = try? HarnessJSON.decoder.decode(RPCResponse.self, from: line)
    return "response \(response?.id ?? -1)"
}

@Suite struct LiveServerTests {
    @Test func linesFollowTheResponseOnTheWire() async throws {
        let server = try startLiveServer()
        defer { server.stop() }
        let path = server.path
        let order = try await offPool { () -> [String] in
            let socket = try LineSocket.connect(path: path)
            socket.setReadTimeout(20)
            let request = RPCRequest(id: 1, method: LiveTestMethod.name, params: try JSONValue(encoding: LiveTestMethod.Params(mode: "early")))
            try socket.writeLine(try HarnessJSON.encoder.encode(request))
            var order: [String] = []
            while let line = try socket.readLine() {
                order.append(describe(line))
                if order.last?.hasPrefix("done") == true { break }
            }
            return order
        }
        #expect(order == ["response 1", "changes 1", "changes 1", "done 1"])
    }

    @Test func theNextRequestEndsTheWaitBeforeItsResponse() async throws {
        let server = try startLiveServer()
        defer { server.stop() }
        let path = server.path
        let (order, seconds) = try await offPool { () -> ([String], Double) in
            let socket = try LineSocket.connect(path: path)
            socket.setReadTimeout(20)
            let started = Date()
            let live = RPCRequest(id: 1, method: LiveTestMethod.name, params: try JSONValue(encoding: LiveTestMethod.Params(mode: "wait")))
            try socket.writeLine(try HarnessJSON.encoder.encode(live))
            var order: [String] = []
            if let line = try socket.readLine() { order.append(describe(line)) }
            try socket.writeLine(try HarnessJSON.encoder.encode(RPCRequest(id: 2, method: PingMethod.name, params: nil)))
            while let line = try socket.readLine() {
                order.append(describe(line))
                if order.last == "response 2" { break }
            }
            return (order, Date().timeIntervalSince(started))
        }
        #expect(order == ["response 1", "changes 1", "done 1 cut", "response 2"])
        #expect(seconds < 10)
    }

    @Test func theClientQueuesLinesThatComeBeforeAResponse() async throws {
        let server = try startLiveServer()
        defer { server.stop() }
        let path = server.path
        let (reply, lines, none) = try await offPool { () -> (ActionResult, [LaterChanges], Bool) in
            let connection = try HarnessConnection.connect(socketPath: path)
            let reply = try connection.call(LiveTestMethod.self, .init(mode: "wait"), timeout: 20)
            _ = try connection.call(PingMethod.self, EmptyParams(), timeout: 20)
            var lines: [LaterChanges] = []
            while let notification = try connection.nextNotification(timeout: 0.2) {
                if let line = try notification.params?.decode(as: LaterChanges.self) { lines.append(line) }
            }
            return (reply, lines, try connection.nextNotification(timeout: 0.05) == nil)
        }
        #expect(reply.following == true)
        #expect(lines.map(\.request) == [1, 1])
        #expect(lines.first?.changes == [change("cut")])
        #expect(lines.last?.done == true && lines.last?.cut == true)
        #expect(none)
    }

    @Test func theClientReadsLinesAfterTheReply() async throws {
        let server = try startLiveServer()
        defer { server.stop() }
        let path = server.path
        let lines = try await offPool { () -> [LaterChanges] in
            let connection = try HarnessConnection.connect(socketPath: path)
            _ = try connection.call(LiveTestMethod.self, .init(mode: "early"), timeout: 20)
            var lines: [LaterChanges] = []
            while let notification = try connection.nextNotification(timeout: 20),
                  let line = try notification.params?.decode(as: LaterChanges.self) {
                lines.append(line)
                if line.done { break }
            }
            return lines
        }
        #expect(lines.map(\.changes) == [[change("1")], [change("2")], []])
        #expect(lines.last?.effect == "confirmed")
    }
}
