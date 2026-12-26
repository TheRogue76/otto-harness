import Foundation
@testable import HarnessClient
@testable import HarnessCore
import HarnessProtocol
import Synchronization
import Testing

/// The lines a connection sent.
private final class Wire: Sendable {
    private let lines = Mutex<[LaterChanges]>([])

    func append(_ line: LaterChanges) { lines.withLock { $0.append(line) } }

    var later: [LaterChanges] { lines.withLock { $0 } }

    var count: Int { later.count }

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

/// `EarlyReply.run`, with windows of its own for others to wait for.
private func run(
    _ context: RequestContext, in windows: SettlingWindows = SettlingWindows(), _ action: @escaping @Sendable (EarlyReply?) async throws -> ActionResult
) async throws -> ActionResult {
    try await EarlyReply.run(context: context, in: windows, action)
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

private func focus(_ ref: String, selected: String? = nil) -> FocusMove {
    FocusMove(element: UINode(ref: ref, role: "AXTextField", value: "notes.txt"), selectedText: selected)
}

private let early = Notice(kind: "editing", message: "Still editing.")
private let late = Notice(kind: "typedText", message: "Some text is missing.")

@Suite struct EarlyReplyProtocolTests {
    @Test func aClientThatStillAsksForATimingIsUnderstood() throws {
        let act = #"{"target":{"app":"Fixture"},"action":"press","diff":false,"quick":true,"live":true}"#
        #expect(try HarnessJSON.decoder.decode(ActMethod.Params.self, from: Data(act.utf8)).action == .press)
        let menu = #"{"app":"Fixture","path":["File","Save"],"activate":true,"diff":true,"live":true}"#
        #expect(try HarnessJSON.decoder.decode(MenuSelectMethod.Params.self, from: Data(menu.utf8)).path == ["File", "Save"])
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

    @Test func focusRoundTripsAndIsLeftOutWhenAbsent() throws {
        var reply = result()
        #expect(!String(decoding: try HarnessJSON.encoder.encode(reply), as: UTF8.self).contains("focus"))
        reply.focus = focus("e77", selected: "notes")
        #expect(try JSONValue(encoding: reply).decode(as: ActionResult.self).focus == focus("e77", selected: "notes"))
        let old = #"{"app":{"name":"A","pid":1},"performed":"p","via":"AX","changes":[],"moreChanges":0,"settledMilliseconds":0,"notices":[]}"#
        #expect(try HarnessJSON.decoder.decode(ActionResult.self, from: Data(old.utf8)).focus == nil)
        let line = LaterChanges(request: 3, milliseconds: 5, focus: focus("e78"))
        #expect(try JSONValue(encoding: line).decode(as: LaterChanges.self) == line)
        let oldLine = #"{"request":3,"changes":[],"moreChanges":0,"notices":[],"milliseconds":5,"done":false}"#
        #expect(try HarnessJSON.decoder.decode(LaterChanges.self, from: Data(oldLine.utf8)).focus == nil)
        #expect(try JSONValue(encoding: FocusMove(element: UINode(ref: "e1", role: "AXTextField"))).decode(as: FocusMove.self).selectedText == nil)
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

@Suite struct EarlyReplyTests {
    @Test func withoutAConnectionToAnswerOnItWaitsTheActionOut() async throws {
        let wire = Wire()
        for (state, request) in [(ConnectionState(), 7), (connection(wire), nil)] as [(ConnectionState, Int?)] {
            let answer = try await run(context(state, request: request)) { reply in
                #expect(reply == nil)
                return result()
            }
            #expect(answer.following == nil)
            #expect(state.settling == nil)
        }
        #expect(wire.count == 0)
    }

    @Test func anActionThatNeverRepliesEarlyAnswersOnce() async throws {
        let wire = Wire()
        let state = connection(wire)
        let answer = try await run(context(state)) { reply in
            #expect(reply != nil)
            return result(effect: "confirmed")
        }
        #expect(answer.following == nil)
        #expect(answer.effect == "confirmed")
        #expect(state.settling == nil)
        #expect(wire.count == 0)
        await #expect(throws: RPCError.self) {
            _ = try await run(context(state)) { _ in
                throw RPCError(code: RPCErrorCode.failed, message: "nope")
            }
        }
        #expect(wire.count == 0)
    }

    @Test func repliesEarlyThenSendsLinesAndDone() async throws {
        let wire = Wire()
        let state = connection(wire)
        let answer = try await run(context(state)) { reply in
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
        #expect(state.settling == nil)
    }

    @Test func theNextRequestCutsTheWait() async throws {
        let wire = Wire()
        let state = connection(wire)
        let started = ContinuousClock.now
        _ = try await run(context(state)) { reply in
            reply?.reply(result())
            await reply?.wait.sleep(for: .seconds(20))
            reply?.send([change(reply?.wait.isCut == true ? "cut" : "slept")])
            return result(effect: "confirmed")
        }
        #expect(state.settling != nil)
        let wait = try #require(state.settling)
        wait.cut()
        await wait.ended()
        #expect(ContinuousClock.now - started < .seconds(10))
        let lines = wire.later
        #expect(lines.count == 2)
        #expect(lines.first?.changes == [change("cut")])
        #expect(lines.last?.done == true && lines.last?.cut == true)
        #expect(state.settling == nil)
    }

    @Test func aCutEndsTheSleepEarly() async {
        let wait = SettlingWait(owner: "a", in: SettlingWindows())
        let started = ContinuousClock.now
        Task {
            try? await Task.sleep(for: .milliseconds(30))
            wait.cut()
        }
        await wait.sleep(for: .seconds(20))
        #expect(wait.isCut)
        await wait.sleep(for: .seconds(20))
        #expect(ContinuousClock.now - started < .seconds(10))
    }

    @Test func aHurryWakesOnlyASleepThatAsksForIt() async {
        let wait = SettlingWait(owner: "a", in: SettlingWindows())
        let started = ContinuousClock.now
        Task {
            try? await Task.sleep(for: .milliseconds(30))
            wait.hurry()
        }
        await wait.sleep(for: .seconds(20), wakingWhenHurried: true)
        #expect(wait.isHurried)
        #expect(!wait.isCut)
        #expect(ContinuousClock.now - started < .seconds(10))
        let plain = ContinuousClock.now
        await wait.sleep(for: .milliseconds(300))
        #expect(ContinuousClock.now - plain >= .milliseconds(300))
    }

    @Test func theActionCarriesOnWhenItsConnectionCloses() async throws {
        let wire = Wire()
        let state = connection(wire)
        let windows = SettlingWindows()
        let ended = Mutex(false)
        _ = try await run(context(state), in: windows) { reply in
            reply?.wait.begin(in: AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1), window: 7)
            reply?.reply(result())
            await reply?.wait.sleep(for: .milliseconds(200))
            ended.withLock { $0 = reply?.wait.isCut == false }
            return result(effect: "confirmed")
        }
        state.close()
        let wait = try #require(windows.waits.first)
        await wait.ended()
        #expect(ended.withLock { $0 })
        #expect(windows.waits.isEmpty)
        #expect(wire.count == 0)
    }

    @Test func aFocusInTheReplyIsNotRepeatedOnTheLastLine() async throws {
        let wire = Wire()
        let state = connection(wire)
        let answer = try await run(context(state)) { reply in
            var first = result()
            first.focus = focus("e77")
            reply?.reply(first)
            reply?.send([], focus: focus("e77"))
            var final = result()
            final.focus = focus("e77")
            return final
        }
        #expect(answer.focus == focus("e77"))
        #expect(await wire.waitForDone())
        #expect(wire.later.count == 1)
        #expect(wire.later.last?.focus == nil)
    }

    @Test func aFocusThatDiffersIsSent() async throws {
        let wire = Wire()
        let state = connection(wire)
        _ = try await run(context(state)) { reply in
            var first = result()
            first.focus = focus("e77")
            reply?.reply(first)
            reply?.send([], focus: focus("e77", selected: "notes"))
            var final = result()
            final.focus = focus("e78")
            return final
        }
        #expect(await wire.waitForDone())
        let lines = wire.later
        #expect(lines.count == 2)
        #expect(lines[0].focus == focus("e77", selected: "notes") && lines[0].changes.isEmpty && !lines[0].done)
        #expect(lines[1].done && lines[1].focus == focus("e78"))
    }

    @Test func aLaterLineWithOnlyAFocusIsSent() async throws {
        let wire = Wire()
        let state = connection(wire)
        _ = try await run(context(state)) { reply in
            reply?.reply(result())
            reply?.send([])
            reply?.send([], focus: focus("e9"))
            reply?.send([], focus: focus("e9"))
            var final = result()
            final.focus = focus("e9")
            return final
        }
        #expect(await wire.waitForDone())
        let lines = wire.later
        #expect(lines.count == 2)
        #expect(lines[0].focus == focus("e9") && !lines[0].done)
        #expect(lines[1].done && lines[1].focus == nil)
    }

    @Test func anErrorAfterTheReplyEndsInAFailedNotice() async throws {
        let wire = Wire()
        let state = connection(wire)
        let answer = try await run(context(state)) { reply in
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
        state.notify(LaterChanges(request: 1, milliseconds: 1))
        #expect(wire.count == 0)
        state.releaseNotifications()
        #expect(wire.count == 1)
        state.notify(LaterChanges(request: 1, milliseconds: 2))
        #expect(wire.count == 2)
        state.close()
        state.notify(LaterChanges(request: 1, milliseconds: 3))
        #expect(wire.count == 2)
    }
}

private enum EarlyTestMethod: RPCMethod {
    static let name = "test.early"
    static let timing = RequestTiming.acts
    struct Params: Codable, Sendable {
        /// `early` replies early, sends a change at once and another after 50 ms; `wait` replies
        /// early and waits 20 s unless cut; `settle` replies early, reads after 1 s unless cut, then
        /// watches for 20 s unless cut or hurried; `watch` replies early, reads after 300 ms unless
        /// cut, then watches for 1 s unless cut or hurried; `flood` replies early and sends more
        /// than a socket holds.
        var mode: String
    }
    typealias Result = ActionResult
}

private enum PeekMethod: RPCMethod {
    static let name = "test.peek"
    static let requiresPairing = false
    static let timing = RequestTiming.waits
    typealias Params = EmptyParams
    typealias Result = EmptyParams
}

private enum LookMethod: RPCMethod {
    static let name = "test.look"
    static let requiresPairing = false
    static let timing = RequestTiming.waitsForPixels
    typealias Params = EmptyParams
    typealias Result = EmptyParams
}

private enum PingMethod: RPCMethod {
    static let name = "test.ping"
    static let requiresPairing = false
    static let timing = RequestTiming.acts
    typealias Params = EmptyParams
    typealias Result = EmptyParams
}

private struct OpenGate: PairingGate {
    func isPaired(_ caller: CallerIdentity) async -> Bool { true }
    func requestApproval(for caller: CallerIdentity) async -> Bool { true }
}

/// How each action on a test server found its wait ended: whether it was cut for real input.
private final class CutRecorder: Sendable {
    private let cuts = Mutex<[Bool]>([])

    func record(_ forRealInput: Bool) { cuts.withLock { $0.append(forRealInput) } }

    /// Waits up to `seconds` for an action to end, and gives how the first one did.
    func first(within seconds: Double = 10) async -> Bool? {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let first = cuts.withLock({ $0.first }) { return first }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }
}

/// Params that ask for the real mouse, as `pointer` and `act` take them.
private struct RealParams: Codable, Sendable {
    var real: Bool
}

private func startEarlyServer(recording cuts: CutRecorder? = nil) throws -> SocketServer {
    let windows = SettlingWindows()
    let router = Router(gate: OpenGate(), settling: windows)
    router.register(EarlyTestMethod.self) { params, context in
        try await EarlyReply.run(context: context, in: windows) { reply in
            reply?.reply(result())
            defer { cuts?.record(reply?.wait.isCutForRealInput == true) }
            switch params.mode {
            case "wait":
                await reply?.wait.sleep(for: .seconds(20))
                reply?.send([change(reply?.wait.isCut == true ? "cut" : "slept")])
            case "settle", "watch":
                await reply?.wait.sleep(for: params.mode == "watch" ? .milliseconds(300) : .seconds(1))
                if reply?.wait.isCut == true {
                    reply?.send([change("cut")])
                    return result(effect: "confirmed")
                }
                reply?.send([change("read")])
                await reply?.wait.sleep(for: params.mode == "watch" ? .seconds(1) : .seconds(20), wakingWhenHurried: true)
                reply?.send([change(reply?.wait.isHurried == true ? "hurried" : "watched")])
            case "flood":
                reply?.wait.begin(in: AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1), window: 7)
                for number in 0..<40 { reply?.send((0..<40).map { change("\(number).\($0) " + String(repeating: "x", count: 200)) }) }
            default:
                reply?.send([change("1")])
                try await Task.sleep(for: .milliseconds(50))
                reply?.send([change("2")])
            }
            return result(effect: "confirmed")
        }
    }
    router.register(PingMethod.self) { _, _ in EmptyParams() }
    router.register(PeekMethod.self) { _, _ in EmptyParams() }
    router.register(LookMethod.self) { _, _ in EmptyParams() }
    let server = SocketServer(path: "/tmp/mh-early-\(UUID().uuidString.prefix(8)).sock", router: router) { _ in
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

/// Sends a `mode` request and, as soon as its response is in, a request for `method`;
/// gives what came on the wire until that request's response, the labels of the changes sent,
/// and the seconds it all took.
private func settleThenSend(_ method: String, mode: String = "settle") async throws -> ([String], [String], Double) {
    let server = try startEarlyServer()
    defer { server.stop() }
    let path = server.path
    let (lines, seconds) = try await offPool { () -> ([Data], Double) in
        let socket = try LineSocket.connect(path: path)
        socket.setReadTimeout(20)
        let started = Date()
        let first = RPCRequest(id: 1, method: EarlyTestMethod.name, params: try JSONValue(encoding: EarlyTestMethod.Params(mode: mode)))
        try socket.writeLine(try HarnessJSON.encoder.encode(first))
        var lines: [Data] = []
        if let line = try socket.readLine() { lines.append(line) }
        try socket.writeLine(try HarnessJSON.encoder.encode(RPCRequest(id: 2, method: method, params: nil)))
        while let line = try socket.readLine() {
            lines.append(line)
            if describe(line) == "response 2" { break }
        }
        return (lines, Date().timeIntervalSince(started))
    }
    let labels = lines.compactMap { line in
        try? HarnessConnection.notification(in: line)?.params?.decode(as: LaterChanges.self)
    }.flatMap(\.changes).compactMap(\.node.label)
    return (lines.map(describe), labels, seconds)
}

@Suite struct SettlingServerTests {
    @Test func linesFollowTheResponseOnTheWire() async throws {
        let server = try startEarlyServer()
        defer { server.stop() }
        let path = server.path
        let order = try await offPool { () -> [String] in
            let socket = try LineSocket.connect(path: path)
            socket.setReadTimeout(20)
            let request = RPCRequest(id: 1, method: EarlyTestMethod.name, params: try JSONValue(encoding: EarlyTestMethod.Params(mode: "early")))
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

    @Test func aClientThatDoesNotReadHoldsNobodyElseUp() async throws {
        let server = try startEarlyServer()
        defer { server.stop() }
        let path = server.path
        let seconds = try await offPool { () -> Double in
            let idle = try LineSocket.connect(path: path)
            let flood = RPCRequest(id: 1, method: EarlyTestMethod.name, params: try JSONValue(encoding: EarlyTestMethod.Params(mode: "flood")))
            try idle.writeLine(try HarnessJSON.encoder.encode(flood))
            Thread.sleep(forTimeInterval: 0.3)
            let other = try HarnessConnection.connect(socketPath: path)
            let started = Date()
            _ = try other.call(PeekMethod.self, EmptyParams(), timeout: 20)
            let waited = Date().timeIntervalSince(started)
            withExtendedLifetime(idle) {}
            return waited
        }
        #expect(seconds < 3)
    }

    @Test func theNextRequestEndsTheWaitBeforeItsResponse() async throws {
        let server = try startEarlyServer()
        defer { server.stop() }
        let path = server.path
        let (order, seconds) = try await offPool { () -> ([String], Double) in
            let socket = try LineSocket.connect(path: path)
            socket.setReadTimeout(20)
            let started = Date()
            let first = RPCRequest(id: 1, method: EarlyTestMethod.name, params: try JSONValue(encoding: EarlyTestMethod.Params(mode: "wait")))
            try socket.writeLine(try HarnessJSON.encoder.encode(first))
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

    @Test func whatEachMethodDoesAboutASettlingWindow() {
        let acting: [any RPCMethod.Type] = [ActMethod.self, MenuSelectMethod.self, PointerMethod.self]
        let waiting: [any RPCMethod.Type] = [
            SnapshotMethod.self, FindMethod.self, ReadMethod.self, CollectMethod.self, MenuMethod.self, TabsMethod.self, WindowsMethod.self,
            WaitMethod.self, ClipboardMethod.self, WindowActionMethod.self, LaunchMethod.self, QuitMethod.self,
        ]
        let picturing: [any RPCMethod.Type] = [ScreenshotMethod.self, RecordStopMethod.self]
        let apart: [any RPCMethod.Type] = [
            HelloMethod.self, DoctorMethod.self, AppsMethod.self, StopMethod.self, RestrictMethod.self, PermissionsMethod.self,
            RecordStartMethod.self, SimulatorMethod.self, AndroidMethod.self,
        ]
        #expect(acting.allSatisfy { $0.timing == .acts })
        #expect(waiting.allSatisfy { $0.timing == .waits })
        #expect(picturing.allSatisfy { $0.timing == .waitsForPixels })
        #expect(apart.allSatisfy { $0.timing == .apart })
    }

    @Test func aPictureWaitsForAllOfTheWaitBeforeItsResponse() async throws {
        let (order, labels, seconds) = try await settleThenSend(LookMethod.name, mode: "watch")
        #expect(order == ["response 1", "changes 1", "changes 1", "done 1", "response 2"])
        #expect(labels == ["read", "watched"])
        #expect(seconds >= 1.3)
        #expect(seconds < 10)
    }

    @Test func aReadStillHurriesTheWatch() async throws {
        let (order, labels, seconds) = try await settleThenSend(PeekMethod.name, mode: "watch")
        #expect(order == ["response 1", "changes 1", "changes 1", "done 1", "response 2"])
        #expect(labels == ["read", "hurried"])
        #expect(seconds >= 0.3)
        #expect(seconds < 10)
    }

    @Test func anActionAfterAWatchStillCutsIt() async throws {
        let (order, labels, seconds) = try await settleThenSend(PingMethod.name, mode: "watch")
        #expect(order == ["response 1", "changes 1", "done 1 cut", "response 2"])
        #expect(labels == ["cut"])
        #expect(seconds < 10)
    }

    @Test func aReadLetsTheWaitFinishReadingBeforeItsResponse() async throws {
        let (order, labels, seconds) = try await settleThenSend(PeekMethod.name)
        #expect(order == ["response 1", "changes 1", "changes 1", "done 1", "response 2"])
        #expect(labels == ["read", "hurried"])
        #expect(seconds >= 1)
        #expect(seconds < 10)
    }

    @Test func anActionAfterASettleStillCutsIt() async throws {
        let (order, labels, seconds) = try await settleThenSend(PingMethod.name)
        #expect(order == ["response 1", "changes 1", "done 1 cut", "response 2"])
        #expect(labels == ["cut"])
        #expect(seconds < 10)
    }

    /// Starts a `mode` action, sends `next` as soon as its response is in and gives whether the action found its wait cut for real input.
    private func cutForRealInput(mode: String = "wait", then next: RPCRequest) async throws -> Bool? {
        let cuts = CutRecorder()
        let server = try startEarlyServer(recording: cuts)
        defer { server.stop() }
        let path = server.path
        try await offPool { () -> Void in
            let socket = try LineSocket.connect(path: path)
            socket.setReadTimeout(20)
            let first = RPCRequest(id: 1, method: EarlyTestMethod.name, params: try JSONValue(encoding: EarlyTestMethod.Params(mode: mode)))
            try socket.writeLine(try HarnessJSON.encoder.encode(first))
            _ = try socket.readLine()
            try socket.writeLine(try HarnessJSON.encoder.encode(next))
            while let line = try socket.readLine() {
                if describe(line) == "response 2" { break }
            }
        }
        return await cuts.first()
    }

    @Test func aRequestForTheRealMouseCutsTheWaitForRealInput() async throws {
        let next = RPCRequest(id: 2, method: PingMethod.name, params: try JSONValue(encoding: RealParams(real: true)))
        #expect(try await cutForRealInput(then: next) == true)
    }

    @Test func otherRequestsDontCutForRealInput() async throws {
        let plain = RPCRequest(id: 2, method: PingMethod.name, params: try JSONValue(encoding: RealParams(real: false)))
        #expect(try await cutForRealInput(then: plain) == false)
        #expect(try await cutForRealInput(then: RPCRequest(id: 2, method: PingMethod.name, params: nil)) == false)
        let read = RPCRequest(id: 2, method: PeekMethod.name, params: try JSONValue(encoding: RealParams(real: true)))
        #expect(try await cutForRealInput(mode: "settle", then: read) == false)
    }

    @Test func aCutForRealInputIsACut() {
        let wait = SettlingWait(owner: "a", in: SettlingWindows())
        #expect(!wait.isCutForRealInput)
        wait.cut(forRealInput: true)
        wait.cut()
        #expect(wait.isCut)
        #expect(wait.isCutForRealInput)
        let plain = SettlingWait(owner: "a", in: SettlingWindows())
        plain.cut()
        #expect(plain.isCut)
        #expect(!plain.isCutForRealInput)
    }

    @Test func aClientThatDoesNotKeepLinesDropsThem() async throws {
        let server = try startEarlyServer()
        defer { server.stop() }
        let path = server.path
        let kept = try await offPool { () -> Int in
            let connection = try HarnessConnection.connect(socketPath: path)
            _ = try connection.call(EarlyTestMethod.self, .init(mode: "wait"), timeout: 20)
            _ = try connection.call(PingMethod.self, EmptyParams(), timeout: 20)
            return connection.takeQueuedNotifications().count
        }
        #expect(kept == 0)
    }

    @Test func theClientQueuesLinesThatComeBeforeAResponse() async throws {
        let server = try startEarlyServer()
        defer { server.stop() }
        let path = server.path
        let (reply, lines, none) = try await offPool { () -> (ActionResult, [LaterChanges], Bool) in
            let connection = try HarnessConnection.connect(socketPath: path)
            connection.keepsNotifications = true
            let reply = try connection.call(EarlyTestMethod.self, .init(mode: "wait"), timeout: 20)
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
        let server = try startEarlyServer()
        defer { server.stop() }
        let path = server.path
        let lines = try await offPool { () -> [LaterChanges] in
            let connection = try HarnessConnection.connect(socketPath: path)
            _ = try connection.call(EarlyTestMethod.self, .init(mode: "early"), timeout: 20)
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
