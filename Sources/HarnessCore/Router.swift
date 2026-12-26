import Foundation
import HarnessProtocol

/// Per-connection facts every handler can see.
public struct RequestContext: Sendable {
    public var caller: CallerIdentity
    public let connection: ConnectionState
    /// The id of the request being handled; set by `Router.handle`.
    public var request: Int?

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
    private var sink: (@Sendable (Data) -> Void)?
    private var holding = false
    private var held: [Data] = []
    private var running: LiveReply?

    public init() {}

    /// Where notification lines for the connection go; the socket server installs it.
    public func installNotificationSink(_ sink: @escaping @Sendable (Data) -> Void) {
        lines.withLock { self.sink = sink }
    }

    /// Whether notifications can reach the other end of the connection.
    public var takesNotifications: Bool { lines.withLock { sink != nil } }

    /// Sends a notification line, or keeps it until `releaseNotifications` while a request is
    /// being handled, so it never reaches the wire before that request's response.
    public func notify(_ line: Data) {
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

    /// Whether a live action is still running after its reply.
    public var hasLiveAction: Bool { lock.withLock { running != nil } }

    /// Makes `live` the connection's running live action, ending any other at once.
    func adopt(_ live: LiveReply) {
        let previous = lock.withLock {
            let previous = running
            running = live
            return previous
        }
        previous?.cut()
    }

    /// Forgets `live` once it has finished.
    func clear(_ live: LiveReply) {
        lock.withLock {
            if running === live { running = nil }
        }
    }

    /// Ends the running live action and returns once its last line is sent. With `cut` it ends
    /// now: it reads once more and the line says `cut`. Without, it is hurried: it finishes reading
    /// the window as its usual wait would, skips what comes after (the Mac's pixel watch), and the
    /// line comes without `cut`. `forRealInput`, with `cut`, says the request that ends it asks for
    /// the real mouse or keyboard (see `LiveReply.isCutForRealInput`).
    public func endLiveAction(cut: Bool = true, forRealInput: Bool = false) async {
        guard let live = lock.withLock({ running }) else { return }
        if cut { live.cut(forRealInput: forRealInput) } else { live.hurry() }
        await live.ended()
        clear(live)
    }

    /// Returns once the running live action has ended on its own, neither cut nor hurried, and its
    /// last line is sent.
    public func waitOutLiveAction() async {
        guard let live = lock.withLock({ running }) else { return }
        await live.ended()
        clear(live)
    }

    /// Ends the connection: cuts the running live action and drops whatever it sends later.
    public func close() {
        let live = lock.withLock {
            defer { running = nil }
            return running
        }
        lines.withLock {
            sink = nil
            held = []
        }
        live?.cut()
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
}

/// Maps method names to handlers. Register everything before the server starts.
public final class Router: @unchecked Sendable {
    public typealias RawHandler = @Sendable (JSONValue?, RequestContext) async throws -> JSONValue

    private var handlers: [String: (requiresPairing: Bool, letsLiveWaitFinish: Bool, waitsOutLiveWait: Bool, handler: RawHandler)] = [:]
    private let gate: PairingGate
    private let observer: RequestObserver?

    public init(gate: PairingGate, observer: RequestObserver? = nil) {
        self.gate = gate
        self.observer = observer
    }

    public func register<M: RPCMethod>(
        _ method: M.Type,
        _ body: @escaping @Sendable (M.Params, RequestContext) async throws -> M.Result
    ) {
        handlers[M.name] = (M.requiresPairing, M.letsLiveWaitFinish, M.waitsOutLiveWait, { raw, context in
            let params: M.Params
            do {
                params = try (raw ?? .object([:])).decode(as: M.Params.self)
            } catch {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "invalid params for \(M.name): \(error)")
            }
            return try JSONValue(encoding: try await body(params, context))
        })
    }

    /// Whether the method named `method` only reads, so a live action before it may finish its
    /// wait; false for a method nobody registered.
    public func letsLiveWaitFinish(_ method: String) -> Bool {
        handlers[method]?.letsLiveWaitFinish ?? false
    }

    /// Whether the method named `method` waits for all of a live action's wait before it; false
    /// for a method nobody registered.
    public func waitsOutLiveWait(_ method: String) -> Bool {
        handlers[method]?.waitsOutLiveWait ?? false
    }

    public func handle(_ request: RPCRequest, context: RequestContext) async -> RPCResponse {
        let started = Date()
        var context = context
        context.request = request.id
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
