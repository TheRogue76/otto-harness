import Foundation
import HarnessProtocol
import Synchronization

public enum HarnessClientError: Error, CustomStringConvertible {
    case helperNotFound
    case launchFailed(String)
    case helperUnreachable(path: String, underlying: String)
    case protocolError(String)
    case noDryRun

    public var description: String {
        switch self {
        case .helperNotFound:
            #if os(Linux)
            "Couldn't find \(HarnessProduct.helperName) next to the CLI. Install it, or set \(HarnessProduct.environmentVariable("APP")) to its path."
            #else
            "Couldn't find the \(HarnessProduct.displayName) app. Install it, or set \(HarnessProduct.environmentVariable("APP")) to its path."
            #endif
        case .launchFailed(let detail):
            "Couldn't start the \(HarnessProduct.displayName) helper: \(detail)"
        case .helperUnreachable(let path, let underlying):
            "Couldn't reach the helper at \(path) (\(underlying)). If your agent runs commands in a sandbox, allow this socket path or run outside the sandbox."
        case .noDryRun:
            "The \(HarnessProduct.displayName) helper that is running can't do a dry run, so nothing was started. It needs the Mac, and a helper as new as this command."
        case .protocolError(let detail):
            "Unexpected reply from the helper: \(detail)"
        }
    }
}

/// A blocking connection to the helper. One request at a time.
public final class HarnessConnection {
    public let location: HelperLocation
    private let socket: LineSocket
    private var nextID = 1
    /// Requests that timed out here; the helper still answers them, late, before the next reply.
    private var abandoned: Set<Int> = []
    /// Notifications that arrived while a response was awaited, oldest first.
    private var queued: [RPCNotification] = []
    /// How long `call` waits when it isn't told, in seconds; nil waits forever.
    var patience: TimeInterval?
    /// Whether notifications that arrive while a response is awaited are kept for
    /// `nextNotification` and `takeQueuedNotifications`; otherwise they are dropped.
    public var keepsNotifications = false
    /// The id of the request sent last.
    public private(set) var lastRequestID: Int?
    /// The helper's version and its protocol's, once it has said hello.
    private var helperVersion: String?
    private var helperProtocol: Int?

    init(location: HelperLocation, socket: LineSocket) {
        self.location = location
        self.socket = socket
    }

    /// The environment variable that makes every connection of this process work in the
    /// background only (set by `mcp --background-only`).
    public static let backgroundOnlyVariable = HarnessProduct.environmentVariable("BACKGROUND_ONLY")

    /// The argument that tells the app a command started it and not a person, so it shows no window.
    public static let backgroundArgument = "--in-background"

    /// Whether this process's connections work in the background only.
    public static var isBackgroundOnly: Bool {
        ["1", "true", "yes"].contains(HarnessProduct.environmentValue("BACKGROUND_ONLY")?.lowercased() ?? "")
    }

    /// The variable that makes every action of this process say what it would do and do nothing.
    public static let dryRunVariable = HarnessProduct.environmentVariable("DRY_RUN")

    private static let dryRun = Mutex(false)

    /// Makes the actions of this process's later connections only say what they would do.
    public static func startDryRun() { dryRun.withLock { $0 = true } }

    /// Whether this process's actions only say what they would do.
    public static var isDryRun: Bool {
        dryRun.withLock { $0 } || ["1", "true", "yes"].contains(HarnessProduct.environmentValue("DRY_RUN")?.lowercased() ?? "")
    }

    /// Connects to the helper, starting it if it isn't running, and restricts the connection to the
    /// background when this process works in the background only.
    public static func open(
        location: HelperLocation? = HelperLocator.locate(),
        launchIfNeeded: Bool = true,
        timeout: TimeInterval = 10
    ) throws -> HarnessConnection {
        let connection = try connect(location: location, launchIfNeeded: launchIfNeeded, timeout: timeout)
        let restrictions = PolicyRestrictions(backgroundOnly: isBackgroundOnly ? true : nil, dryRun: isDryRun ? true : nil)
        if !restrictions.isEmpty {
            let kept = try connection.call(RestrictMethod.self, restrictions, timeout: 130).restrictions
            if isDryRun, kept.dryRun != true { throw HarnessClientError.noDryRun }
        }
        return connection
    }

    static func connect(location: HelperLocation?, launchIfNeeded: Bool, timeout: TimeInterval) throws -> HarnessConnection {
        guard let location else { throw HarnessClientError.helperNotFound }
        do {
            return HarnessConnection(location: location, socket: try LineSocket.connect(path: location.socketPath))
        } catch let error as SocketError {
            guard launchIfNeeded, [ENOENT, ECONNREFUSED].contains(error.errnoCode ?? 0) else {
                throw HarnessClientError.helperUnreachable(path: location.socketPath, underlying: error.description)
            }
        }
        try launch(location)
        let deadline = Date().addingTimeInterval(timeout)
        var lastError = "not started"
        while Date() < deadline {
            do {
                return HarnessConnection(location: location, socket: try LineSocket.connect(path: location.socketPath))
            } catch {
                lastError = String(describing: error)
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
        throw HarnessClientError.helperUnreachable(path: location.socketPath, underlying: lastError)
    }

    /// Connects to an already listening socket. For tests and diagnostics.
    public static func connect(socketPath: String, variant: HarnessVariant = .dev) throws -> HarnessConnection {
        let location = HelperLocation(variant: variant, appURL: nil, socketPath: socketPath)
        return HarnessConnection(location: location, socket: try LineSocket.connect(path: socketPath))
    }

    static func launch(_ location: HelperLocation) throws {
        #if os(Linux)
        try launchLinux(location)
        #else
        try launchMac(location)
        #endif
    }

    /// Starts the Linux helper in its own session, so it outlives this command and the terminal,
    /// logging to the logs directory.
    static func launchLinux(_ location: HelperLocation) throws {
        guard let helper = location.appURL else { throw HarnessClientError.helperNotFound }
        let process = Process()
        let setsid = "/usr/bin/setsid"
        if FileManager.default.isExecutableFile(atPath: setsid) {
            process.executableURL = URL(fileURLWithPath: setsid)
            process.arguments = ["-f", helper.path]
        } else {
            process.executableURL = helper
        }
        var environment = ProcessInfo.processInfo.environment
        environment[HarnessProduct.environmentVariable("VARIANT")] = location.variant.rawValue
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let logs = HarnessPaths.logsDirectory()
        try? FileManager.default.createDirectory(atPath: logs, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let log = "\(logs)/helper-\(location.variant.rawValue).log"
        if !FileManager.default.fileExists(atPath: log) {
            _ = FileManager.default.createFile(atPath: log, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        let output = (try? FileHandle(forWritingTo: URL(fileURLWithPath: log))) ?? FileHandle.nullDevice
        _ = try? output.seekToEnd()
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
        } catch {
            throw HarnessClientError.launchFailed(String(describing: error))
        }
    }

    static func launchMac(_ location: HelperLocation) throws {
        if HarnessProduct.environmentValue("LAUNCH") == "child", let app = location.appURL {
            let helper = Process()
            helper.executableURL = Bundle(url: app)?.executableURL ?? app.appendingPathComponent("Contents/MacOS/\(HarnessProduct.helperName)")
            helper.standardOutput = FileHandle.nullDevice
            helper.standardError = FileHandle.nullDevice
            do {
                try helper.run()
            } catch {
                throw HarnessClientError.launchFailed(String(describing: error))
            }
            return
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        if let app = location.appURL {
            task.arguments = ["-g", app.path]
        } else {
            task.arguments = ["-g", "-b", location.variant.bundleIdentifier]
        }
        task.arguments? += ["--args", backgroundArgument]
        let errors = Pipe()
        task.standardError = errors
        do {
            try task.run()
        } catch {
            throw HarnessClientError.launchFailed(String(describing: error))
        }
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw HarnessClientError.launchFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Sends one request and waits for its response, for `timeout` seconds or as long as `patience`
    /// says. Late replies
    /// to requests that timed out earlier are skipped.
    public func call<M: RPCMethod>(_ method: M.Type, _ params: M.Params, timeout: TimeInterval? = nil) throws -> M.Result {
        if (params as? ActMethod.Params)?.option != nil { try requireOptions() }
        let id = nextID
        nextID += 1
        lastRequestID = id
        let request = RPCRequest(id: id, method: M.name, params: try JSONValue(encoding: params))
        try socket.writeLine(try HarnessJSON.encoder.encode(request))
        let deadline = (timeout ?? patience).map { Date().addingTimeInterval($0) }
        var response = try readResponse(to: id, until: deadline)
        while let late = response.id, late != id, abandoned.remove(late) != nil {
            response = try readResponse(to: id, until: deadline)
        }
        guard response.id == id else {
            throw HarnessClientError.protocolError("response id \(String(describing: response.id)) for request \(id)")
        }
        if let error = response.error { throw mismatch(behind: error, of: M.name) ?? error }
        guard let result = response.result else {
            throw HarnessClientError.protocolError("response has neither result nor error")
        }
        return try result.decode(as: M.Result.self)
    }

    /// The next response on the connection, waiting until `deadline` (nil waits forever); when
    /// that passes, request `id` counts as abandoned. Notifications that come first are
    /// queued, or dropped (see `keepsNotifications`).
    private func readResponse(to id: Int, until deadline: Date?) throws -> RPCResponse {
        while true {
            let line: Data
            do {
                line = try readLine(until: deadline)
            } catch SocketError.timedOut {
                abandoned.insert(id)
                throw SocketError.timedOut
            }
            if let notification = Self.notification(in: line) {
                if keepsNotifications { queued.append(notification) }
                continue
            }
            return try HarnessJSON.decoder.decode(RPCResponse.self, from: line)
        }
    }

    /// The next notification: one queued while a response was awaited, or the next to arrive
    /// within `timeout` (nil waits forever). Nil when none arrives in time. Late responses to
    /// requests that timed out are skipped.
    public func nextNotification(timeout: TimeInterval?) throws -> RPCNotification? {
        if !queued.isEmpty { return queued.removeFirst() }
        let deadline = timeout.map { Date().addingTimeInterval($0) }
        while true {
            let line: Data
            do {
                line = try readLine(until: deadline)
            } catch SocketError.timedOut {
                return nil
            }
            if let notification = Self.notification(in: line) { return notification }
            if let late = try? HarnessJSON.decoder.decode(RPCResponse.self, from: line), let id = late.id { abandoned.remove(id) }
        }
    }

    /// The notifications that arrived while a response was awaited, oldest first, without reading
    /// the connection; they are no longer queued afterwards.
    public func takeQueuedNotifications() -> [RPCNotification] {
        defer { queued = [] }
        return queued
    }

    /// The next line on the connection, waiting until `deadline` (nil waits forever).
    private func readLine(until deadline: Date?) throws -> Data {
        if let deadline {
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else { throw SocketError.timedOut }
            socket.setReadTimeout(max(left, 0.001))
        } else {
            socket.setReadTimeout(nil)
        }
        guard let line = try socket.readLine() else {
            throw HarnessClientError.protocolError("the helper closed the connection")
        }
        return line
    }

    /// The notification a line holds, when it has a method and no id.
    static func notification(in line: Data) -> RPCNotification? {
        guard let probe = try? HarnessJSON.decoder.decode(LineKind.self, from: line), probe.method != nil, probe.id == nil else { return nil }
        return try? HarnessJSON.decoder.decode(RPCNotification.self, from: line)
    }

    /// The fields that tell a notification from a response.
    private struct LineKind: Decodable {
        var id: Int?
        var method: String?
    }
}

extension HarnessConnection {
    /// Throws unless the helper is of this version: an older one leaves an option it doesn't know
    /// out of a `select`, and selects the control instead.
    private func requireOptions() throws {
        if helperVersion == nil { _ = try helloAnnouncingPairing(kind: "cli", note: { _ in }) }
        if let refusal = Self.optionRefusal(helper: helperVersion ?? "", client: HarnessVersion.string) { throw refusal }
    }

    /// The error for choosing an option through a helper of another version; nil for the same one.
    static func optionRefusal(helper: String, client: String) -> RPCError? {
        guard helper != client else { return nil }
        return RPCError(
            code: RPCErrorCode.failed,
            message: "The \(HarnessProduct.displayName) helper that is running is version \(helper) and this is \(client), so it may not know how to choose an option. Quit it from its menu bar panel and try again; `\(HarnessProduct.commandName) doctor` shows both versions."
        )
    }

    /// The error to give in place of `error` when the helper couldn't read the request for `method`
    /// because it is of another version; nil when it is of this one.
    private func mismatch(behind error: RPCError, of method: String) -> RPCError? {
        guard Self.isUnreadRequest(error), method != HelloMethod.name else { return nil }
        if helperVersion == nil { _ = try? helloAnnouncingPairing(kind: "cli", note: { _ in }) }
        guard let helperVersion, let helperProtocol else { return nil }
        return Self.mismatch(helper: helperVersion, protocol: helperProtocol)
    }

    /// Whether an error is the helper's for a request whose shape it doesn't know.
    static func isUnreadRequest(_ error: RPCError) -> Bool {
        error.code == RPCErrorCode.invalidParams && error.message.hasPrefix("invalid params for ")
    }

    /// The error for a helper of another version; nil for one of this version and protocol.
    static func mismatch(helper: String, protocol helperProtocol: Int) -> RPCError? {
        guard helper != HarnessVersion.string || helperProtocol != HarnessVersion.protocolVersion else { return nil }
        let name = HarnessProduct.displayName
        return RPCError(
            code: RPCErrorCode.failed,
            message: "The \(name) helper that is running is version \(helper), of another build than this one (\(HarnessVersion.string)), and couldn't read the request, so nothing was done. Restart \(name): quit it from its menu bar panel and try again, which starts the new one."
        )
    }

    /// Says hello to the helper as a client of `kind` and, if this agent isn't paired yet, gives
    /// `note` a line saying where the user approves it.
    public func helloAnnouncingPairing(kind: String, note: (String) -> Void) throws -> HelloMethod.Result {
        let hello = try call(HelloMethod.self, .init(clientVersion: HarnessVersion.string, clientKind: kind), timeout: 10)
        (helperVersion, helperProtocol) = (hello.helperVersion, hello.protocolVersion)
        if !hello.caller.paired {
            note("Waiting for you to allow “\(hello.caller.displayName)” in the \(HarnessProduct.displayName) prompt (up to 2 minutes)…")
        }
        return hello
    }
}
