import Foundation

/// A JSON-RPC 2.0 request. Messages are framed as one JSON object per line.
public struct RPCRequest: Codable, Sendable, Equatable {
    public var jsonrpc = "2.0"
    public var id: Int
    public var method: String
    public var params: JSONValue?

    public init(id: Int, method: String, params: JSONValue?) {
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct RPCResponse: Codable, Sendable, Equatable {
    public var jsonrpc = "2.0"
    public var id: Int?
    public var result: JSONValue?
    public var error: RPCError?

    public init(id: Int?, result: JSONValue) {
        self.id = id
        self.result = result
    }

    public init(id: Int?, error: RPCError) {
        self.id = id
        self.error = error
    }
}

public struct RPCError: Codable, Sendable, Equatable, Error, CustomStringConvertible {
    public var code: Int
    public var message: String
    public var data: JSONValue?

    public init(code: Int, message: String, data: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    public var description: String { message }
}

/// Error codes: the JSON-RPC reserved range plus harness-specific ones from 1000 up.
public enum RPCErrorCode {
    public static let parseError = -32700
    public static let invalidRequest = -32600
    public static let methodNotFound = -32601
    public static let invalidParams = -32602
    public static let internalError = -32603

    /// The user declined (or hasn't answered) the pairing prompt for this agent.
    public static let pairingDenied = 1001
    /// The helper lacks a macOS permission the request needs.
    public static let permissionMissing = 1002
    /// The request is valid but can't be carried out (no such app, element, …).
    public static let failed = 1003
    /// The user stopped this agent (or all agents) from the menu bar or the stop hotkey.
    public static let stoppedByUser = 1004
    /// The user's policy file blocks this app, or makes it read-only.
    public static let blockedByPolicy = 1005
    /// Another agent session is working in the window right now.
    public static let windowClaimed = 1006
    /// Other sessions held the real mouse and keyboard for longer than the request could wait.
    public static let inputBusy = 1007
    /// Nothing matched the element, menu item or text the request named.
    public static let notFound = 1008
    /// Several elements matched and the request didn't say which.
    public static let ambiguous = 1009
    /// The element, menu item or extra is disabled right now.
    public static let disabled = 1010
    /// The helper didn't answer within the time the client waits.
    public static let timedOut = 1011
    /// The user was asked before a step and said no, or didn't answer.
    public static let declined = 1012
}

#if compiler(>=6.2)
public protocol RPCMethodBase: SendableMetatype {}
#else
public protocol RPCMethodBase {}
#endif

/// What a request does about the actions that have answered but whose windows are still settling.
public enum RequestTiming: String, Sendable {
    /// It acts: it ends the wait of the caller's action before it.
    case acts
    /// It reads, or needs the window as the action before it leaves it: it waits until that window
    /// has settled.
    case waits
    /// As `waits`, and for the window's pixels to hold still too.
    case waitsForPixels
    /// It has nothing to do with a window, and leaves them settling.
    case apart
}

/// A typed RPC method. The helper registers handlers by type; the client calls by type.
public protocol RPCMethod: RPCMethodBase {
    associatedtype Params: Codable & Sendable
    associatedtype Result: Codable & Sendable
    static var name: String { get }
    /// Whether the caller must be paired before the helper runs this method.
    static var requiresPairing: Bool { get }
    /// What a request for this method does about windows that are still settling.
    static var timing: RequestTiming { get }
}

extension RPCMethod {
    public static var requiresPairing: Bool { true }
    public static var timing: RequestTiming { .apart }
}

public struct EmptyParams: Codable, Sendable, Equatable {
    public init() {}
}

/// A JSON-RPC 2.0 notification: a line with a `method` and no `id`, which the helper sends
/// without being asked and the client doesn't answer.
public struct RPCNotification: Codable, Sendable, Equatable {
    public var jsonrpc = "2.0"
    public var method: String
    public var params: JSONValue?

    public init(method: String, params: JSONValue?) {
        self.method = method
        self.params = params
    }
}
