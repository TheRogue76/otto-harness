import Foundation
import HarnessProtocol

/// An MCP server over JSON-RPC messages, serving `look`, `do` and `see`.
public final class MCPServer {
    public static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    private let tools: MCPTools

    /// A server reaching the helper through connections `open` makes; without `pictures` it has no
    /// `see`. Notes for whoever started it, such as where to answer a prompt, go to `note`.
    public init(
        pictures: Bool = true, open: @escaping () throws -> HarnessConnection = { try HarnessConnection.open() },
        note: @escaping (String) -> Void = MCPTools.standardError
    ) {
        tools = MCPTools(pictures: pictures, link: HelperLink(open: open), open: open, note: note)
    }

    /// Handles one JSON-RPC message; returns the encoded reply, or nil for notifications.
    public func handle(_ line: String) -> Data? {
        guard let message = try? HarnessJSON.decoder.decode(JSONValue.self, from: Data(line.utf8)),
              case .object(let fields) = message else {
            return encode(["jsonrpc": .string("2.0"), "id": .null, "error": error(-32700, "parse error")])
        }
        let id = fields["id"]
        let method = fields["method"]?.stringValue ?? ""
        let params = fields["params"]
        let isNotification = id == nil || id == .null
        guard let id, !isNotification else { return nil }

        let result: JSONValue
        switch method {
        case "initialize":
            let requested = params?["protocolVersion"]?.stringValue ?? ""
            result = .object([
                "protocolVersion": .string(Self.supportedVersions.contains(requested) ? requested : Self.supportedVersions[0]),
                "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
                "serverInfo": .object([
                    "name": .string(HarnessProduct.mcpServerName), "title": .string(HarnessProduct.displayName),
                    "version": .string(HarnessVersion.string),
                ]),
                "instructions": .string(MCPTools.instructions(pictures: tools.pictures)),
            ])
        case "ping":
            result = .object([:])
        case "tools/list":
            result = .object(["tools": .array(MCPTools.definitions(pictures: tools.pictures))])
        case "tools/call":
            result = tools.call(params?["name"]?.stringValue ?? "", MCPArguments(params?["arguments"] ?? .object([:])))
        default:
            return encode(["jsonrpc": .string("2.0"), "id": id, "error": error(-32601, "method not found: \(method)")])
        }
        return encode(["jsonrpc": .string("2.0"), "id": id, "result": result])
    }

    private func error(_ code: Int, _ message: String) -> JSONValue {
        .object(["code": .number(Double(code)), "message": .string(message)])
    }

    private func encode(_ object: [String: JSONValue]) -> Data {
        (try? HarnessJSON.encoder.encode(JSONValue.object(object))) ?? Data()
    }
}

/// A connection to the helper, opened when first needed and opened again, once a call, when the
/// helper restarted or closed it.
final class HelperLink {
    private let open: () throws -> HarnessConnection
    private var connection: HarnessConnection?

    init(open: @escaping () throws -> HarnessConnection) {
        self.open = open
    }

    /// Runs `body` with the connection, reconnecting and running it again once if the helper
    /// restarted, while `isRepeatable` says that nothing was sent that shouldn't be twice.
    func with<T>(isRepeatable: () -> Bool = { true }, _ body: (HarnessConnection) throws -> T) throws -> T {
        let current = try connection ?? open()
        connection = current
        do {
            return try body(current)
        } catch SocketError.timedOut {
            throw RPCError(code: RPCErrorCode.timedOut, message: "Timed out waiting for the helper. The request may still finish; check before repeating it.")
        } catch where Self.isClosed(error) && isRepeatable() {
            let reopened = try open()
            connection = reopened
            return try body(reopened)
        }
    }

    /// Whether `error` says the connection is gone, as when the helper restarted, rather than slow.
    static func isClosed(_ error: any Error) -> Bool {
        switch error {
        case SocketError.timedOut: false
        case is SocketError: true
        case HarnessClientError.protocolError(let detail): detail.contains("closed")
        default: false
        }
    }
}

/// Typed access to a tool call's arguments.
struct MCPArguments {
    private let raw: JSONValue

    init(_ raw: JSONValue) {
        self.raw = raw
    }

    /// The text of an argument, or a number written as text, since a host may send a pid or a
    /// window's ID as one; nil when it isn't given or is blank.
    func text(_ key: String) -> String? {
        switch raw[key] {
        case .string(let value)?: value.allSatisfy(\.isWhitespace) ? nil : value
        case .number(let value)?: String(Int(bounded: value))
        default: nil
        }
    }

    /// The text of an argument the call can't do without.
    func required(_ key: String) throws -> String {
        guard let value = text(key) else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Missing required argument “\(key)”.")
        }
        return value
    }
}
