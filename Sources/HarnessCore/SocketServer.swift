#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation
import HarnessProtocol
import Synchronization

/// Serves newline-delimited JSON-RPC on a user-only Unix socket, handling each connection's
/// requests in order.
public final class SocketServer: Sendable {
    public enum StartError: Error, CustomStringConvertible {
        case alreadyRunning(String)

        public var description: String {
            switch self {
            case .alreadyRunning(let path): "another helper is already listening on \(path)"
            }
        }
    }

    public let path: String
    private let router: Router
    private let identify: @Sendable (Int32) -> CallerIdentity
    private let listenFD = Mutex<Int32>(-1)
    /// Whether the socket file belongs to whoever handed over the listening socket (systemd), so
    /// stopping leaves it alone.
    private let adopted = Mutex(false)
    private let log = HelperLog(category: "server")

    /// `identify` maps a connected socket to its caller, usually a platform's
    /// `ProcessIntrospection.identifyPeer`.
    public init(path: String, router: Router, identify: @escaping @Sendable (Int32) -> CallerIdentity) {
        self.path = path
        self.router = router
        self.identify = identify
    }

    public func start() throws {
        let directory = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        if FileManager.default.fileExists(atPath: path) {
            if (try? LineSocket.connect(path: path)) != nil {
                throw StartError.alreadyRunning(path)
            }
            try? FileManager.default.removeItem(atPath: path)
        }

        let fd = socket(AF_UNIX, POSIX.streamSocket, 0)
        guard fd >= 0 else { throw SocketError.system("socket", errno) }
        guard POSIX.bind(fd, to: try LineSocket.makeAddress(path)) == 0 else {
            close(fd)
            throw SocketError.system("bind", errno)
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        guard listen(fd, 16) == 0 else {
            close(fd)
            throw SocketError.system("listen", errno)
        }
        beginAccepting(on: fd)
    }

    /// Serves on a socket that's already listening, such as one systemd hands over through socket
    /// activation; the socket file stays when the server stops.
    public func start(adopting fd: Int32) {
        adopted.withLock { $0 = true }
        beginAccepting(on: fd)
    }

    private func beginAccepting(on fd: Int32) {
        listenFD.withLock { $0 = fd }
        Thread { [self] in
            Thread.current.name = "otto.accept"
            acceptLoop()
        }.start()
        log.info("listening on \(path)")
    }

    /// The listening socket systemd handed to this process through socket activation
    /// (`LISTEN_PID` and `LISTEN_FDS`), or nil when it didn't.
    public static func activatedSocket(environment: [String: String] = ProcessInfo.processInfo.environment) -> Int32? {
        guard let pid = environment["LISTEN_PID"].flatMap(Int32.init), pid == getpid(),
              let count = environment["LISTEN_FDS"].flatMap(Int.init), count >= 1 else { return nil }
        return 3
    }

    public func stop() {
        listenFD.withLock { fd in
            if fd >= 0 {
                close(fd)
                fd = -1
            }
        }
        if !adopted.withLock({ $0 }) {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private func acceptLoop() {
        while true {
            let fd = listenFD.withLock { $0 }
            guard fd >= 0 else { return }
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            Thread { [self] in
                Thread.current.name = "otto.connection"
                serve(LineSocket(fd: client))
            }.start()
        }
    }

    private func serve(_ connection: LineSocket) {
        let context = RequestContext(caller: identify(connection.fd))
        let state = context.connection
        state.installNotificationSink { line in try? connection.writeLine(line) }
        defer { state.close() }
        log.info("connection from \(context.caller.displayName)")
        while let line = try? connection.readLine() {
            let decoded = Result { try HarnessJSON.decoder.decode(RPCRequest.self, from: line) }
            if state.hasLiveAction {
                let request = try? decoded.get()
                if let request, router.waitsOutLiveWait(request.method) {
                    block { await state.waitOutLiveAction() }
                } else {
                    let cut = request.map { !router.letsLiveWaitFinish($0.method) } ?? true
                    let forRealInput = cut && request.map(Router.asksForRealInput) == true
                    block { await state.endLiveAction(cut: cut, forRealInput: forRealInput) }
                }
            }
            state.holdNotifications()
            let response: RPCResponse
            switch decoded {
            case .success(let request):
                response = waitFor { await self.router.handle(request, context: context) }
            case .failure(let error):
                response = RPCResponse(id: nil, error: RPCError(
                    code: RPCErrorCode.parseError, message: "could not parse request: \(error)"
                ))
            }
            guard let data = Self.encoded(response),
                  (try? connection.writeLine(data)) != nil else { return }
            state.releaseNotifications()
        }
    }

    /// The response as JSON, or an error for the same request when it holds something JSON can't
    /// carry, such as an infinite number; nil when that can't be encoded either.
    static func encoded(_ response: RPCResponse) -> Data? {
        do {
            return try HarnessJSON.encoder.encode(response)
        } catch {
            var reason = String(describing: error)
            if case EncodingError.invalidValue(_, let context) = error { reason = context.debugDescription }
            while reason.hasSuffix(".") { reason.removeLast() }
            return try? HarnessJSON.encoder.encode(RPCResponse(id: response.id, error: RPCError(
                code: RPCErrorCode.internalError, message: "Couldn't encode the result: \(reason)."
            )))
        }
    }

    /// Blocks the calling thread until `work` finishes.
    private func block(_ work: @escaping @Sendable () async -> Void) {
        let done = DispatchSemaphore(value: 0)
        Task {
            await work()
            done.signal()
        }
        done.wait()
    }

    /// Blocks the calling thread until `work` finishes.
    private func waitFor(_ work: @escaping @Sendable () async -> RPCResponse) -> RPCResponse {
        let box = ResultBox()
        let done = DispatchSemaphore(value: 0)
        Task {
            box.set(await work())
            done.signal()
        }
        done.wait()
        return box.value!
    }
}

/// The response a request's task hands to the connection thread waiting for it.
private final class ResultBox: Sendable {
    private let storage = Mutex<RPCResponse?>(nil)

    var value: RPCResponse? { storage.withLock { $0 } }

    func set(_ response: RPCResponse) {
        storage.withLock { $0 = response }
    }
}
