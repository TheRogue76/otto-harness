import Foundation
import HarnessProtocol
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// A window as Sway's tree shows it, in layout coordinates.
public struct SwayWindow: Sendable, Equatable {
    public var id: Int
    public var pid: Int32?
    public var appID: String?
    public var title: String
    /// Where the window's content is: its container's rectangle plus the window's place in it.
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var focused: Bool
    public var visible: Bool
    public var output: String?
    /// The window's container with the title bar and borders Sway draws round it: x, y, width
    /// and height, or nil when it draws none.
    public var container: [Double]?
    /// Whether it's in Sway's scratchpad, which is where a minimized window goes.
    public var inScratchpad = false
    /// Whether it floats, above the tiled windows of its workspace.
    public var floating = false
    /// Whether it's full screen, on its output or on all of them.
    public var fullscreen = false
}

/// The part of an output that windows go in.
public struct SwayWorkArea: Sendable, Equatable {
    public var output: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var isFocused: Bool
}

/// An output as Sway lays it out.
public struct SwayOutput: Sendable, Equatable {
    public var name: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var scale: Double
}

/// Sway's IPC: i3's protocol of a magic string, a length, a type and a JSON payload.
public enum SwayIPC {
    static let magic = Array("i3-ipc".utf8)
    static let getWorkspaces: UInt32 = 1
    static let getTree: UInt32 = 4
    static let getOutputs: UInt32 = 3
    static let subscribe: UInt32 = 2
    public static let getBindingState: UInt32 = 12
    public static let command: UInt32 = 0

    /// Sway's socket, from `SWAYSOCK`.
    public static func socketPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        environment["SWAYSOCK"].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// A request's bytes.
    static func encode(type: UInt32, payload: String) -> [UInt8] {
        let body = Array(payload.utf8)
        var bytes = magic
        WaylandWire.append(UInt32(body.count), to: &bytes)
        WaylandWire.append(type, to: &bytes)
        return bytes + body
    }

    /// Sends one request and returns the reply's JSON.
    public static func request(_ type: UInt32, _ payload: String = "", socket path: String) throws -> Any {
        let socket = try LineSocket.connect(path: path)
        socket.setReadTimeout(5)
        let request = encode(type: type, payload: payload)
        try write(request, to: socket.fd)
        return try readMessage(from: socket.fd).body
    }

    /// Reads one message, with its type.
    fileprivate static func readMessage(from fd: Int32) throws -> (type: UInt32, body: Any) {
        let header = try read(14, from: fd)
        guard Array(header.prefix(6)) == magic else { throw WaylandError.malformed("Sway's reply has no i3-ipc header") }
        let body = try read(Int(WaylandWire.word(header[...], at: 6)), from: fd)
        return (WaylandWire.word(header[...], at: 10), try JSONSerialization.jsonObject(with: Data(body), options: .fragmentsAllowed))
    }

    /// The windows in Sway's tree, with their content rectangles.
    public static func windows(socket path: String) throws -> [SwayWindow] {
        windows(inTree: try request(getTree, socket: path))
    }

    /// The container's frame with its title bar, when Sway draws a title bar or borders round it.
    static func container(rect: [String: Any], window: [String: Any], title: [String: Any]?) -> [Double]? {
        func number(_ map: [String: Any]?, _ key: String) -> Double { (map?[key] as? NSNumber)?.doubleValue ?? 0 }
        let titleHeight = number(title, "height")
        guard titleHeight > 0 || number(window, "x") > 0 || number(rect, "width") > number(window, "width") else { return nil }
        return [number(rect, "x"), number(rect, "y") - titleHeight, number(rect, "width"), number(rect, "height") + titleHeight]
    }

    static func windows(inTree tree: Any) -> [SwayWindow] {
        var found: [SwayWindow] = []
        func visit(_ node: [String: Any], output: String?, visible: Bool, scratch: Bool) {
            let type = node["type"] as? String
            let currentOutput = type == "output" ? node["name"] as? String : output
            let inScratch = scratch || (type == "workspace" && node["name"] as? String == "__i3_scratch")
            let shown = visible && (node["visible"] as? Bool ?? true)
            if node["pid"] != nil, let rect = node["rect"] as? [String: Any], let window = node["window_rect"] as? [String: Any] {
                func number(_ map: [String: Any], _ key: String) -> Double { (map[key] as? NSNumber)?.doubleValue ?? 0 }
                found.append(SwayWindow(
                    id: (node["id"] as? NSNumber)?.intValue ?? 0, pid: (node["pid"] as? NSNumber).map { Int32(truncating: $0) },
                    appID: node["app_id"] as? String, title: node["name"] as? String ?? "",
                    x: number(rect, "x") + number(window, "x"), y: number(rect, "y") + number(window, "y"),
                    width: number(window, "width"), height: number(window, "height"),
                    focused: node["focused"] as? Bool ?? false, visible: node["visible"] as? Bool ?? shown, output: currentOutput,
                    container: container(rect: rect, window: window, title: node["deco_rect"] as? [String: Any]), inScratchpad: inScratch,
                    floating: type == "floating_con", fullscreen: number(node, "fullscreen_mode") > 0
                ))
            }
            for key in ["nodes", "floating_nodes"] {
                for child in node[key] as? [[String: Any]] ?? [] { visit(child, output: currentOutput, visible: shown, scratch: inScratch) }
            }
        }
        if let root = tree as? [String: Any] { visit(root, output: nil, visible: true, scratch: false) }
        return found
    }

    /// Sway's active outputs.
    public static func outputs(socket path: String) throws -> [SwayOutput] {
        outputs(inReply: try request(getOutputs, socket: path))
    }

    /// Where windows go on each output: the shown workspace, which leaves room for bars.
    public static func workAreas(socket path: String) throws -> [SwayWorkArea] {
        workAreas(inReply: try request(getWorkspaces, socket: path))
    }

    static func workAreas(inReply reply: Any) -> [SwayWorkArea] {
        (reply as? [[String: Any]] ?? []).compactMap { workspace in
            guard workspace["visible"] as? Bool ?? false, let output = workspace["output"] as? String, let rect = workspace["rect"] as? [String: Any] else { return nil }
            func number(_ key: String) -> Double { (rect[key] as? NSNumber)?.doubleValue ?? 0 }
            return SwayWorkArea(
                output: output, x: number("x"), y: number("y"), width: number("width"), height: number("height"), isFocused: workspace["focused"] as? Bool ?? false
            )
        }
    }

    static func outputs(inReply reply: Any) -> [SwayOutput] {
        (reply as? [[String: Any]] ?? []).compactMap { output in
            guard output["active"] as? Bool ?? true, let name = output["name"] as? String, let rect = output["rect"] as? [String: Any] else {
                return nil
            }
            func number(_ key: String) -> Double { (rect[key] as? NSNumber)?.doubleValue ?? 0 }
            return SwayOutput(
                name: name, x: number("x"), y: number("y"), width: number("width"), height: number("height"),
                scale: (output["scale"] as? NSNumber)?.doubleValue ?? 1
            )
        }
    }

    fileprivate static func write(_ bytes: [UInt8], to fd: Int32) throws {
        var offset = 0
        while offset < bytes.count {
            let sent = bytes.withUnsafeBytes { raw in unsafe POSIX.send(fd, raw.baseAddress! + offset, raw.count - offset) }
            if sent < 0, errno == EINTR { continue }
            guard sent > 0 else { throw WaylandError.closed }
            offset += sent
        }
    }

    private static func read(_ count: Int, from fd: Int32) throws -> [UInt8] {
        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while bytes.count < count {
            let got = unsafe Glibc.read(fd, &chunk, min(chunk.count, count - bytes.count))
            if got < 0, errno == EINTR { continue }
            guard got > 0 else { throw got == 0 ? WaylandError.closed : WaylandError.timedOut }
            bytes += chunk[0..<got]
        }
        return bytes
    }
}

/// What Sway tells as it happens, over a connection of its own.
public final class SwayEvents: Sendable {
    /// Something that happened: the kind Sway calls it, such as `binding`, and what it says of it.
    public struct Event: @unchecked Sendable {
        public let kind: String
        public let body: [String: Any]
    }

    /// The kinds, by their numbers.
    private static let kinds: [UInt32: String] = [0: "workspace", 2: "mode", 5: "binding"]

    private let socket: LineSocket

    /// Asks for events of `kinds`.
    public init(_ kinds: [String], socket path: String) throws {
        socket = try LineSocket.connect(path: path)
        socket.setReadTimeout(5)
        let asked = String(decoding: try JSONSerialization.data(withJSONObject: kinds), as: UTF8.self)
        try SwayIPC.write(SwayIPC.encode(type: SwayIPC.subscribe, payload: asked), to: socket.fd)
        guard (try SwayIPC.readMessage(from: socket.fd).body as? [String: Any])?["success"] as? Bool == true else { throw WaylandError.closed }
        socket.setReadTimeout(nil)
    }

    /// Waits for the next one; throws once the connection has ended.
    public func next() throws -> Event {
        while true {
            let message = try SwayIPC.readMessage(from: socket.fd)
            if let kind = Self.kinds[message.type & 0x7FFF_FFFF] { return Event(kind: kind, body: message.body as? [String: Any] ?? [:]) }
        }
    }

    /// Ends the connection, and with it a `next` that waits.
    public func close() { shutdown(socket.fd, Int32(SHUT_RDWR)) }
}
