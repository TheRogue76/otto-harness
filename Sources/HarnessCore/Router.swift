import Foundation
import HarnessProtocol

/// Per-connection facts every handler can see.
public struct RequestContext: Sendable {
    public var caller: CallerIdentity
    public let connection: ConnectionState
    /// The id of the request being handled; set by `Router.handle`.
    public var request: Int?
    /// The app the request names, as it names it; set by `Router.handle`.
    var query: String?
    /// The action before this one in the window this request acts in, when that window may still
    /// be changing because of it: what the request looks for may still be on its way.
    public var unsettled: Unsettled?
    /// When the helper took the request, and how long it then waited for a window to settle
    /// before handling it.
    public var taken: Date?
    public var waited: Duration = .zero
    /// Called with what an action's last line said, or would have, once it has answered early.
    var concluded: (@Sendable (LaterChanges) -> Void)?

    public init(caller: CallerIdentity, connection: ConnectionState = ConnectionState(), request: Int? = nil) {
        self.caller = caller
        self.connection = connection
        self.request = request
    }
}

/// What a connection has set up for itself, kept until it closes.
public final class ConnectionState: @unchecked Sendable {
    private let lock = NSLock()
    private var current = PolicyRestrictions()
    private let lines = NSLock()
    private var sink: (@Sendable (LaterChanges) -> Void)?
    private var holding = false
    private var held: [LaterChanges] = []
    private var running: SettlingWait?
    private var isTrusted = false

    public init() {}

    /// Whether the person at the computer is behind the connection.
    public var isPersons: Bool { lock.withLock { isTrusted } }

    /// Makes what is asked over the connection from now on the person's.
    public func becomePersons() { lock.withLock { isTrusted = true } }

    /// Where `changes` lines for the connection go; the socket server installs it. It must not
    /// wait for the client.
    public func installNotificationSink(_ sink: @escaping @Sendable (LaterChanges) -> Void) {
        lines.withLock { self.sink = sink }
    }

    /// Whether notifications can reach the other end of the connection.
    public var takesNotifications: Bool { lines.withLock { sink != nil } }

    /// Sends a `changes` line, or keeps it until `releaseNotifications` while a request is
    /// being handled, so it never reaches the wire before that request's response.
    public func notify(_ line: LaterChanges) {
        lines.withLock {
            guard let sink else { return }
            if holding { held.append(line) } else { sink(line) }
        }
    }

    /// Keeps notification lines back until `releaseNotifications`.
    public func holdNotifications() {
        lines.withLock { holding = true }
    }

    /// Sends the lines kept back since `holdNotifications`, and sends later ones at once.
    public func releaseNotifications() {
        lines.withLock {
            holding = false
            let pending = held
            held = []
            if let sink { pending.forEach(sink) }
        }
    }

    /// The wait of the connection's last action, while its window is still settling.
    var settling: SettlingWait? { lock.withLock { running } }

    /// Makes `wait` the connection's, ending any other at once.
    func adopt(_ wait: SettlingWait) {
        let previous = lock.withLock {
            defer { running = wait }
            return running
        }
        previous?.cut()
    }

    /// Forgets `wait` once it has finished.
    func clear(_ wait: SettlingWait) {
        lock.withLock {
            if running === wait { running = nil }
        }
    }

    /// Ends the connection: whatever its last action still sends is dropped. The action itself
    /// carries on until its window has settled.
    public func close() {
        lock.withLock { running = nil }
        lines.withLock {
            sink = nil
            held = []
        }
    }

    /// Restrictions the connection added to the user's policy.
    public var restrictions: PolicyRestrictions { lock.withLock { current } }

    /// Adds restrictions; there's no way to remove them.
    @discardableResult
    public func restrict(_ more: PolicyRestrictions) -> PolicyRestrictions {
        lock.withLock {
            current = current.adding(more)
            return current
        }
    }
}

/// Decides whether a caller may use pairing-gated methods, asking the user if needed.
public protocol PairingGate: Sendable {
    func isPaired(_ caller: CallerIdentity) async -> Bool
    func requestApproval(for caller: CallerIdentity) async -> Bool
}

/// Sees every request: may refuse gated ones (a stopped agent) and records what happened.
public protocol RequestObserver: Sendable {
    /// Called for pairing-gated methods after pairing passes; an error refuses the request.
    func refusal(for request: RPCRequest, context: RequestContext) async -> RPCError?
    /// Called once the response is ready; `started` is when the helper took the request.
    func didHandle(_ request: RPCRequest, context: RequestContext, response: RPCResponse, started: Date, milliseconds: Int) async
    /// Called with the last line of an action that answered before its window had settled.
    func didConclude(_ request: RPCRequest, context: RequestContext, line: LaterChanges) async
}

extension RequestObserver {
    public func didConclude(_ request: RPCRequest, context: RequestContext, line: LaterChanges) async {}
}

/// Maps method names to handlers. Register everything before the server starts.
public final class Router: @unchecked Sendable {
    public typealias RawHandler = @Sendable (JSONValue?, RequestContext) async throws -> JSONValue

    private var handlers: [String: (requiresPairing: Bool, timing: RequestTiming, handler: RawHandler)] = [:]
    private let gate: PairingGate
    private let observer: RequestObserver?
    private let settling: SettlingWindows
    private let resolve: @Sendable (String) async -> Int32?

    /// `settling` holds the windows that requests on any connection wait for, and `resolve` gives
    /// the process of the running app a request names, nil when it can't tell.
    public init(
        gate: PairingGate, observer: RequestObserver? = nil, settling: SettlingWindows = .shared,
        resolve: @escaping @Sendable (String) async -> Int32? = { _ in nil }
    ) {
        self.gate = gate
        self.observer = observer
        self.settling = settling
        self.resolve = resolve
    }

    public func register<M: RPCMethod>(
        _ method: M.Type,
        _ body: @escaping @Sendable (M.Params, RequestContext) async throws -> M.Result
    ) {
        handlers[M.name] = (M.requiresPairing, M.timing, { raw, context in
            let params: M.Params
            do {
                params = try (raw ?? .object([:])).decode(as: M.Params.self)
            } catch {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "invalid params for \(M.name): \(error)")
            }
            let failure = FailureSteps()
            do {
                let result = try await RequestCaller.$owner.withValue(context.caller.instanceKey) {
                    try await RequestCaller.$failure.withValue(failure) { try await body(params, context) }
                }
                return try JSONValue(encoding: result)
            } catch {
                await failure.run()
                throw error
            }
        })
    }

    /// What `request` does about windows that are still settling: its method's timing, `apart` for a
    /// method nobody registered. A wait that names nothing to wait for is for the whole of it.
    func timing(of request: RPCRequest) -> RequestTiming {
        guard let timing = handlers[request.method]?.timing else { return .apart }
        guard request.method == WaitMethod.name,
              let element = request.params?["element"].flatMap({ try? $0.decode(as: ElementSelector.self) }), element.isEmpty else { return timing }
        return .waitsForPixels
    }

    /// The apps and windows `request` names: its target and where a drag of its ends. An app that one
    /// of `waits` was in under the same name is not looked up again, which takes longer than the
    /// rest of this.
    private func asked(by request: RPCRequest, knownFrom waits: [SettlingWait]) async -> [SettlingWindows.Asked] {
        var asked: [SettlingWindows.Asked] = []
        guard let params = request.params else { return asked }
        var targets: [JSONValue] = []
        if let target = params["target"] { targets.append(target) }
        if let drop = params["toTarget"] { targets.append(drop) }
        if targets.isEmpty { targets = [params] }
        for target in targets {
            guard let app = target["app"]?.stringValue else { continue }
            let window = target["window"]?.numberValue.map { UInt32(windowID: $0) }
            var pid = waits.lazy.compactMap { $0.pid(for: app) }.first
            if pid == nil { pid = await resolve(app) }
            asked.append(SettlingWindows.Asked(query: app, pid: pid, window: window))
        }
        return asked
    }

    /// Deals with the windows that are still settling before `request` is handled. One that acts
    /// ends the wait of the action before it on its connection, those of the same agent's in what
    /// it acts on, and with real input those that used it. One that reads waits until what it
    /// reads has settled, whoever acted there, or, when it names no app, until the agent's own
    /// have; only real input waits for the front and the like to be given back too. Returns the
    /// action whose effect may still be on its way where the request acts.
    func makeWay(for request: RPCRequest, context: RequestContext) async -> Unsettled? {
        let timing = timing(of: request)
        let (own, all) = (context.connection.settling, settling.waits)
        let recent = timing == .acts ? settling.ended : []
        guard timing != .apart, own != nil || !all.isEmpty || !recent.isEmpty else { return nil }
        let asked = await asked(by: request, knownFrom: [own].compactMap(\.self) + all + recent.reversed())
        let owner = context.caller.instanceKey
        func isAsked(_ wait: SettlingWait) -> Bool {
            asked.isEmpty ? wait.owner == owner : asked.contains(where: wait.isIn)
        }
        if timing == .acts {
            let forRealInput = Self.asksForRealInput(request)
            var ending: [SettlingWait] = []
            if let own { ending.append(own) }
            for wait in all where wait.owner == owner && wait !== own {
                if isAsked(wait) || (forRealInput && wait.usesRealInput) { ending.append(wait) }
            }
            ending.forEach { $0.cut(forRealInput: forRealInput) }
            for wait in ending {
                if forRealInput { await wait.ended() } else { await wait.readable() }
            }
            let there = ending.filter { isAsked($0) || !$0.hasPlace } + recent.filter { $0.owner == owner && isAsked($0) }
            return Unsettled.last(of: there.compactMap(\.unsettled))
        }
        var waits = all.filter(isAsked)
        if let own, !own.hasPlace, !waits.contains(where: { $0 === own }) { waits.append(own) }
        if timing == .waits { waits.forEach { $0.hurry() } }
        for wait in waits { await wait.readable() }
        return nil
    }

    public func handle(_ request: RPCRequest, context: RequestContext) async -> RPCResponse {
        let started = context.taken ?? Date()
        var context = context
        context.request = request.id
        context.query = PolicyEnforcer.targetApp(of: request)
        let handled = context
        context.concluded = { [observer] line in
            guard let observer else { return }
            Task { await observer.didConclude(request, context: handled, line: line) }
        }
        let response = await respond(to: request, context: context)
        let milliseconds = Int(Date().timeIntervalSince(started) * 1000)
        await observer?.didHandle(request, context: context, response: response, started: started, milliseconds: milliseconds)
        return response
    }

    /// Where the user approves an agent they missed.
    static var approvalHint: String {
        #if os(Linux)
        "Try again, and ask them to choose Allow in the notification."
        #else
        "Ask them to approve it from the \(HarnessProduct.displayName) menu bar icon."
        #endif
    }

    /// Whether a request asks for the real mouse or keyboard: params with `real: true`.
    static func asksForRealInput(_ request: RPCRequest) -> Bool {
        request.params?["real"]?.boolValue == true
    }

    private func respond(to request: RPCRequest, context: RequestContext) async -> RPCResponse {
        guard let entry = handlers[request.method] else {
            return RPCResponse(id: request.id, error: RPCError(
                code: RPCErrorCode.methodNotFound, message: "unknown method \(request.method)"
            ))
        }
        if entry.requiresPairing, !(await gate.isPaired(context.caller)) {
            guard await gate.requestApproval(for: context.caller) else {
                return RPCResponse(id: request.id, error: RPCError(
                    code: RPCErrorCode.pairingDenied,
                    message: "\(context.caller.displayName) isn't allowed to use \(HarnessProduct.displayName): the user declined, or didn't answer the prompt within 2 minutes. \(Self.approvalHint)"
                ))
            }
        }
        if entry.requiresPairing, let refusal = await observer?.refusal(for: request, context: context) {
            return RPCResponse(id: request.id, error: refusal)
        }
        do {
            return RPCResponse(id: request.id, result: try await entry.handler(request.params, context))
        } catch let error as RPCError {
            return RPCResponse(id: request.id, error: error)
        } catch {
            return RPCResponse(id: request.id, error: RPCError(
                code: RPCErrorCode.internalError, message: String(describing: error)
            ))
        }
    }
}
