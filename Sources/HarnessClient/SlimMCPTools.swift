import Foundation
import HarnessProtocol

/// The slim MCP profile: `look`, `do` and `see`, run as the lines of one live session, kept for
/// the app and window of the last call.
public final class SlimMCPTools {
    /// Whether `see` is offered and `do`'s description has the lines about pictures.
    let pictures: Bool
    private let link: HelperLink
    private let open: () throws -> HarnessConnection
    private let note: (String) -> Void
    private var session: SlimSession?

    init(pictures: Bool, link: HelperLink, open: @escaping () throws -> HarnessConnection, note: @escaping (String) -> Void) {
        self.pictures = pictures
        self.link = link
        self.open = open
        self.note = note
    }

    /// Writes a note on its own line to standard error.
    public static func standardError(_ note: String) {
        FileHandle.standardError.write(Data((note + "\n").utf8))
    }

    /// What the server tells a model when it connects.
    static func instructions(pictures: Bool) -> String {
        let seeing = pictures ? ", see gives a picture of it" : ""
        return "\(HarnessProduct.displayName) operates the apps on this computer. look lists what is in an app's window, do runs commands on it\(seeing). Start with look."
    }

    /// The tools there are: `look`, `do` and, with `pictures`, `see`.
    static func definitions(pictures: Bool) -> [JSONValue] {
        let app = property("App name, bundle ID or pid.")
        let window = property("Window ID or part of its title; defaults to the focused window.")
        var tools = [
            tool(
                "look", "List what is in an app's window, each element as: ref role \"label\" state. With no app, list the running apps and their windows.",
                ["app": app, "window": window, "element": property("A ref: list only what is inside it.")], required: [], readOnly: true
            ),
            tool("do", grammar(pictures: pictures), ["app": app, "window": window, "lines": property("The commands, one per line.")], required: ["app", "lines"]),
        ]
        if pictures {
            tools.append(tool(
                "see", "A picture of an app's window, or of one element. A point in a later click, scroll or drag is taken as it is in the last picture.",
                ["app": app, "window": window, "element": property("Its ref or its label.")], required: ["app"], readOnly: true
            ))
        }
        return tools
    }

    /// `do`'s description: what it does, then `launch` and the lines of `otto live` but `look` and
    /// `see`, which are tools here, and what the marks of the replies mean.
    static func grammar(pictures: Bool) -> String {
        let intro = "Run commands in an app's window, one per line. Each line gets one line back."
        let lines = LiveLines.commandLines(pictures: pictures, leaving: ["look", "see"])
        return ([intro, launchHelp] + lines + [LiveLines.elementSentence, LiveLines.replySentence]).joined(separator: "\n")
    }

    /// The line of `do`'s description for `launch`.
    static let launchHelp = LiveLines.CommandHelp(form: "launch", meaning: "start the app, when it isn't running").line

    /// What a failure for an app that isn't running says after the helper's message.
    static let launchAdvice = " Start it with do and the line launch."

    /// How a line that landed after the last call's answer starts the next answer.
    static let afterLastCall = "~ after your last call: "

    /// Whether `error` is the helper's for an app that isn't running: on the Mac no running app
    /// matches the name, on Linux no app with an accessibility tree does. An app with no windows
    /// is running, and isn't.
    static func isNotRunning(_ error: RPCError) -> Bool {
        guard !error.message.contains(" has no windows") else { return false }
        return (error.code == RPCErrorCode.failed && error.message.hasPrefix("No running app matches \""))
            || (error.code == RPCErrorCode.notFound && error.message.hasPrefix("No app matching “") && error.message.contains("” has an accessibility tree."))
    }

    /// Whether `line` is the `launch` line, with or without a colon before it.
    static func isLaunch(_ line: String) -> Bool {
        var text = Substring(line).drop { $0.isWhitespace }
        if text.first == ":" { text = text.dropFirst().drop { $0.isWhitespace } }
        return text.trimmingCharacters(in: .whitespaces).lowercased() == "launch"
    }

    /// An answer's `pieces` with every `~` line before its first reply saying it landed after the
    /// last answer: an action of this call has its reply before its `~` lines.
    static func markingLater(_ pieces: [SlimPiece]) -> [SlimPiece] {
        let first = pieces.firstIndex { piece in
            switch piece {
            case .picture: true
            case .line(let line): !line.hasPrefix("~ ")
            }
        } ?? pieces.count
        return pieces.enumerated().map { index, piece in
            guard index < first, case .line(let line) = piece else { return piece }
            return .line(afterLastCall + line.dropFirst(2))
        }
    }

    private static func property(_ description: String) -> JSONValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func tool(_ name: String, _ description: String, _ properties: [String: JSONValue], required: [String], readOnly: Bool = false) -> JSONValue {
        .object([
            "name": .string(name),
            "description": .string(description),
            "inputSchema": .object([
                "type": .string("object"), "properties": .object(properties), "required": .array(required.map(JSONValue.string)),
            ]),
            "annotations": .object(["readOnlyHint": .bool(readOnly)]),
        ])
    }

    /// The names of the tools there are, as an error names them.
    private var toolNames: String {
        pictures ? "look, do and see" : "look and do"
    }

    /// Runs one tool call and gives its result.
    func call(_ tool: String, _ arguments: MCPArguments) -> JSONValue {
        do {
            let (pieces, failed) = try answer(tool, arguments)
            return MCPServer.toolResult(Self.content(pieces), isError: failed)
        } catch {
            let message = (error as? RPCError)?.message ?? String(describing: error)
            return MCPServer.toolResult([MCPTools.text(message)], isError: true)
        }
    }

    private func answer(_ tool: String, _ arguments: MCPArguments) throws -> (pieces: [SlimPiece], failed: Bool) {
        let window = arguments.string("window") ?? arguments.int("window").map(String.init)
        switch tool {
        case "look":
            guard let app = arguments.string("app") else { return ([.line(try appsAndWindows())], false) }
            guard let element = arguments.string("element") else {
                var (pieces, failed) = try run(["look"], app: app, window: window)
                if !failed, let listed = session?.listedWindow, let others = try? otherWindows(of: app, besides: listed.id) {
                    pieces.append(.line(others))
                }
                return (pieces, failed)
            }
            return try run(["look " + element], app: app, window: window)
        case "do":
            let app = try arguments.requiredString("app")
            let lines = try arguments.requiredString("lines").split(whereSeparator: \.isNewline).map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard !lines.isEmpty else { throw RPCError(code: RPCErrorCode.invalidParams, message: "Give the commands to run in lines, one per line.") }
            return try run(lines, app: app, window: window)
        case "see" where pictures:
            let element = arguments.string("element").map { " " + Self.elementWord($0) } ?? ""
            return try run(["see" + element], app: try arguments.requiredString("app"), window: window)
        default:
            throw RPCError(code: RPCErrorCode.methodNotFound, message: "Unknown tool \(tool); the tools are \(toolNames).")
        }
    }

    /// An element as a line names it: a ref, or a label already in double quotes, as it is; any
    /// other text as a label in double quotes.
    static func elementWord(_ element: String) -> String {
        if LiveLines.isRef(element) || element.hasPrefix("\"") { return element }
        return "\"" + element.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Runs `lines` on the session for `app` and `window`, ending any other session and starting
    /// this one first, after the lines that landed since the last answer; `launch` first starts the
    /// app when it isn't running, and anywhere else says it is.
    private func run(_ lines: [String], app: String, window: String?) throws -> (pieces: [SlimPiece], failed: Bool) {
        let (pieces, failed) = try runUnmarked(lines, app: app, window: window)
        return (Self.markingLater(pieces), failed)
    }

    private func runUnmarked(_ lines: [String], app: String, window: String?) throws -> (pieces: [SlimPiece], failed: Bool) {
        var pieces: [SlimPiece] = []
        if let current = session, current.app != app || current.window != window || current.isLost {
            session = nil
            pieces += current.finish()
        } else if let current = session {
            let caught = current.catchUp()
            pieces += current.isLost ? caught.dropLast() : caught
            if current.isLost { session = nil }
        }
        var index = 0
        while index < lines.count {
            if Self.isLaunch(lines[index]) {
                if index > 0 {
                    pieces.append(.line(LiveLines.line(.reply, "already running")))
                } else {
                    do {
                        pieces.append(.line(LiveLines.line(.reply, try launch(app))))
                    } catch {
                        let message = (error as? RPCError).map(LiveLines.failure) ?? LiveLines.failure(message: String(describing: error))
                        pieces.append(.line(LiveLines.line(.failure, message)))
                        return (pieces + Self.notRun(lines.count - 1), true)
                    }
                }
                index += 1
                continue
            }
            let end = lines[index...].firstIndex(where: Self.isLaunch) ?? lines.count
            let (written, failed) = try perform(Array(lines[index..<end]), app: app, window: window)
            pieces += written
            if failed { return (pieces + Self.notRun(lines.count - end), true) }
            index = end
        }
        return (pieces, false)
    }

    /// Runs `lines` on the session for `app` and `window`, starting one when there is none. When
    /// the connection closes while a line that only reads runs, a new session runs the lines again
    /// from it, once; when an action was being sent, the session's failure stands, the lines
    /// behind it are not run, and the session is ended.
    private func perform(_ lines: [String], app: String, window: String?) throws -> (pieces: [SlimPiece], failed: Bool) {
        var pieces: [SlimPiece] = []
        var remaining = lines
        var retried = false
        while true {
            let current = try session ?? SlimSession(app: app, window: window, open: open, note: note)
            session = current
            let (performed, written) = current.perform(remaining)
            guard let lost = performed.lost else { return (pieces + written, performed.failed) }
            session = nil
            if !retried, HelperLink.isClosed(lost.error), Self.onlyReads(remaining[lost.line]) {
                pieces += written.dropLast()
                remaining = Array(remaining[lost.line...])
                retried = true
                continue
            }
            return (pieces + written + Self.notRun(remaining.count - lost.line - 1), true)
        }
    }

    /// Whether `line` is a command that only reads the window.
    static func onlyReads(_ line: String) -> Bool {
        guard case .command(let command) = LiveLines.parse(line) else { return false }
        return command.onlyReads
    }

    /// `count` lines saying a line wasn't run.
    static func notRun(_ count: Int) -> [SlimPiece] {
        Array(repeating: .line(LiveLines.line(.failure, LiveLines.notRun)), count: max(count, 0))
    }

    /// Starts `app` unless it is running with a window, as the full profile's `launch` tool does,
    /// asking a running app with none to open one, and says which it did: `launched` with its
    /// window's title when it has one, `already running`, `already running; opened window` with
    /// the title of the window it opened, or `already running, with no window` when it opened none.
    private func launch(_ app: String) throws -> String {
        try link.with { connection in
            do {
                if try !connection.call(WindowsMethod.self, .init(app: app)).windows.isEmpty { return "already running" }
            } catch let error as RPCError where Self.isNotRunning(error) {}
            let result = try connection.call(LaunchMethod.self, .init(app: app, openWindow: true))
            let window = result.windows.first.map { "window \"\($0.title)\"" }
            guard result.alreadyRunning else { return (["launched"] + [window].compactMap(\.self)).joined(separator: "; ") }
            guard let window else { return "already running, with no window; a menu command may open one, like menu File > New" }
            return "already running; opened \(window)"
        }
    }

    /// The running apps and their windows, one app a line: its name, then its windows' titles;
    /// apps with no window are left out unless none has one.
    private func appsAndWindows() throws -> String {
        let (apps, windows) = try link.with { connection in
            (try connection.call(AppsMethod.self, .init()).apps, try connection.call(WindowsMethod.self, .init()).windows)
        }
        return Self.appsAndWindows(apps, windows)
    }

    /// The most lines `look` with no app gives with the apps that have no window in them.
    static let appListLimit = 20

    /// Apps as `look` with no app gives them, one a line with how many windows it has: those with
    /// windows, then those with none when every app fits in `appListLimit` lines or none has one.
    static func appsAndWindows(_ apps: [AppsMethod.App], _ windows: [WindowInfo]) -> String {
        let counted = apps.map { app in (app.name, windows.filter { $0.app.pid == app.pid }.count) }
        let shown = counted.filter { $0.1 > 0 }
        let idle = counted.filter { $0.1 == 0 }
        let listed = shown.isEmpty || counted.count < appListLimit ? shown + idle : shown
        guard !listed.isEmpty else { return "no apps running" }
        return listed.map { name, count in
            "\(name): " + (count == 0 ? "no windows" : count == 1 ? "1 window" : "\(count) windows")
        }.joined(separator: "\n")
    }

    /// The line after a listing naming `app`'s other windows than `listed`; nil when it has none.
    private func otherWindows(of app: String, besides listed: UInt32) throws -> String? {
        let windows = try link.with { try $0.call(WindowsMethod.self, .init(app: app)).windows }
        return Self.otherWindows(windows.filter { $0.id != listed })
    }

    /// The most other windows the line after a listing names.
    static let otherWindowLimit = 8

    /// The longest title the line after a listing gives whole.
    static let otherTitleLimit = 30

    /// The line naming `others`, the windows a listing didn't show, so one can be asked for.
    static func otherWindows(_ others: [WindowInfo]) -> String? {
        guard !others.isEmpty else { return nil }
        let titles = others.prefix(otherWindowLimit).map { window in
            "\"" + (window.title.count > otherTitleLimit ? window.title.prefix(otherTitleLimit - 1) + "…" : window.title) + "\""
        }
        let more = others.count > otherWindowLimit ? " and \(others.count - otherWindowLimit) more" : ""
        let noun = others.count == 1 ? "other window" : "other windows"
        return LiveLines.line(.reply, "\(others.count) \(noun): \(titles.joined(separator: ", "))\(more); name one in window to look at it")
    }

    /// An answer's content: each run of lines as one text block, and each picture as an image
    /// block followed by the text that starts with its reply line.
    static func content(_ pieces: [SlimPiece]) -> [JSONValue] {
        var content: [JSONValue] = []
        var text: [String] = []
        for piece in pieces {
            switch piece {
            case .line(let line):
                text.append(line)
            case .picture(let result, let line):
                if !text.isEmpty { content.append(MCPTools.text(text.joined(separator: "\n"))) }
                content.append(.object(["type": .string("image"), "data": .string(result.pngBase64), "mimeType": .string("image/png")]))
                text = [line]
            }
        }
        if !text.isEmpty { content.append(MCPTools.text(text.joined(separator: "\n"))) }
        return content
    }
}

/// A piece of a slim answer: a line a session wrote, or a picture with its reply line.
enum SlimPiece {
    case line(String)
    case picture(ScreenshotMethod.Result, String)
}

/// What a session has written and no answer has given yet.
private final class SlimWritten {
    var pieces: [SlimPiece] = []

    /// Gives the pieces written and forgets them.
    func take() -> [SlimPiece] {
        defer { pieces = [] }
        return pieces
    }
}

/// One live session of the slim profile, on a connection of its own, for one app and window.
final class SlimSession {
    let app: String
    /// The window as the call named it, nil for the focused one.
    let window: String?
    private let session: LiveSession
    private let written = SlimWritten()

    /// Opens a connection with `open`, says hello, finds the window and asks for live mode as
    /// `otto live` does, giving `note` the lines that say where the user answers.
    init(app: String, window: String?, open: () throws -> HarnessConnection, note: (String) -> Void) throws {
        self.app = app
        self.window = window
        let connection = try open()
        let hello = try connection.helloAnnouncingPairing(kind: "mcp", note: note)
        let windowID = try window.map { try WindowTitles.resolve($0, app: app, connection: connection) }
        try LiveSession.announce(on: connection, name: hello.caller.displayName, liveAllowed: hello.caller.liveAllowed, note: note)
        let written = self.written
        session = LiveSession(
            connection: connection, target: Target(app: app, window: windowID),
            pictures: .handed { result, line in written.pieces.append(.picture(result, line)) },
            adding: { SlimMCPTools.isNotRunning($0) ? SlimMCPTools.launchAdvice : nil }
        ) { line in
            written.pieces.append(.line(line))
        }
    }

    /// Runs `lines` and gives what the session did with them and everything it wrote, starting
    /// with the lines that came since the last call.
    func perform(_ lines: [String]) -> (LiveSession.Performed, [SlimPiece]) {
        let performed = session.perform(lines)
        return (performed, written.take())
    }

    /// Whether the session's connection has been lost.
    var isLost: Bool { session.isLost }

    /// The window the session's last listing showed.
    var listedWindow: WindowInfo? { session.listedWindow }

    /// Takes the lines that came for the running action, finding out whether the connection was
    /// lost while the session was idle, and gives everything not given yet.
    func catchUp() -> [SlimPiece] {
        session.catchUp()
        return written.take()
    }

    /// Takes the last lines of the running action, and gives everything not given yet.
    func finish() -> [SlimPiece] {
        session.finish()
        return written.take()
    }
}
