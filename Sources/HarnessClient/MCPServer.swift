import Foundation
import HarnessProtocol
import Synchronization

/// An MCP server over JSON-RPC messages, serving `look`, `do` and `see`.
public final class MCPServer {
    public static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    private let tools: MCPTools
    /// The calls their caller has cancelled. Another thread may note them while `handle` runs one,
    /// which then runs no more lines and gets no answer.
    public let cancellations = Cancellations()

    /// A server reaching the helper through connections `open` makes; without `pictures` it has no
    /// `see`. Notes for whoever started it, such as where to answer a prompt, go to `note`.
    public init(
        pictures: Bool = true, open: @escaping () throws -> HarnessConnection = { try HarnessConnection.open() },
        note: @escaping (String) -> Void = MCPTools.standardError
    ) {
        tools = MCPTools(pictures: pictures, options: .init(offersPictures: pictures), open: open, note: note)
    }

    /// Handles one JSON-RPC message; returns the encoded reply, or nil for notifications and for a
    /// call that was cancelled.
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
            let cancellations = cancellations
            guard !cancellations.contains(id) else { return nil }
            result = tools.call(params?["name"]?.stringValue ?? "", MCPArguments(params?["arguments"] ?? .object([:]))) { cancellations.contains(id) }
            guard !cancellations.contains(id) else { return nil }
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
            connection = nil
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

/// The calls their caller has cancelled, noted by whoever reads the server's input while a call runs.
public final class Cancellations: Sendable {
    private let requests = Mutex<[JSONValue]>([])

    /// The most requests remembered, since one may be cancelled after its answer was sent.
    private static let limit = 64

    /// Notes the request a `notifications/cancelled` message names; any other message is let be.
    public func note(_ line: String) {
        guard line.contains("notifications/cancelled"),
              let message = try? HarnessJSON.decoder.decode(JSONValue.self, from: Data(line.utf8)),
              message["method"]?.stringValue == "notifications/cancelled", let request = message["params"]?["requestId"] else { return }
        requests.withLock { $0 = Array(($0 + [request]).suffix(Self.limit)) }
    }

    /// Whether the request with this ID has been cancelled.
    func contains(_ request: JSONValue) -> Bool {
        requests.withLock { $0.contains(request) }
    }
}

/// Typed access to a tool call's arguments.
struct MCPArguments {
    private let raw: JSONValue

    init(_ raw: JSONValue) {
        self.raw = raw
    }

    /// The text of an argument, or a number written as text, since a host may send a pid as one;
    /// nil when it isn't given or is blank.
    func text(_ key: String) -> String? {
        switch raw[key] {
        case .string(let value)?: value.allSatisfy(\.isWhitespace) ? nil : value
        case .number(let value)?: String(Int(bounded: value))
        default: nil
        }
    }

    /// The window an argument names, by its title or its ID, which takes all 32 bits on Linux.
    func window(_ key: String) -> String? {
        guard case .number(let value)? = raw[key] else { return text(key) }
        return String(UInt32(windowID: value))
    }

    /// The text of an argument the call can't do without.
    func required(_ key: String) throws -> String {
        guard let value = text(key) else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Missing required argument “\(key)”.")
        }
        return value
    }

    /// The commands an argument holds, blank ones left out: each line of a text, or each text of a
    /// list whole, whatever line breaks it has.
    func commands(_ key: String) -> [String] {
        let given: [String] = switch raw[key] {
        case .string(let text)?: text.split(whereSeparator: \.isNewline).map(String.init)
        case .array(let values)?: values.compactMap(\.stringValue)
        default: []
        }
        return given.filter { !$0.allSatisfy(\.isWhitespace) }
    }

    /// Refuses an argument that isn't among `properties`, the ones the schema of `tool` has, that
    /// isn't of a kind it takes, or that is blank, which would otherwise mean another window or app
    /// than whoever filled it in had in mind.
    func check(against properties: [String: JSONValue], of tool: String) throws {
        guard case .object(let given) = raw else {
            if raw == .null { return }
            throw LineProblem("\(tool)'s arguments are an object: \(Self.names(properties)).")
        }
        for (name, value) in given.sorted(by: { $0.key < $1.key }) where value != .null {
            guard properties[name] != nil else { throw LineProblem("\(tool) has no \(name); it takes \(Self.names(properties)).") }
            switch value {
            case .string(let text) where name != "lines" && text.allSatisfy(\.isWhitespace):
                throw LineProblem("\(name) is given and empty: say which, or leave it out. Nothing was done.")
            case .string: continue
            case .number where ["app", "window"].contains(name): continue
            case .array(let values) where name == "lines" && values.allSatisfy({ $0.stringValue != nil }): continue
            default: throw LineProblem("\(name) takes " + (name == "lines" ? "a text, one command per line, or a list of texts, one command each." : "a text."))
            }
        }
    }

    private static func names(_ properties: [String: JSONValue]) -> String {
        let names = properties.keys.sorted()
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }
}
