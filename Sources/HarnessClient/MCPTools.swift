import Foundation
import HarnessProtocol

/// The three verbs, `look`, `do` and `see`, as the MCP server's tools and the command line's
/// commands, run as the lines of one session, kept for the app and window of the last call.
public final class MCPTools {
    /// Whether `see` is offered and `do`'s description has the lines about pictures.
    let pictures: Bool
    private let link: HelperLink
    private let open: () throws -> HarnessConnection
    private let note: (String) -> Void
    private var session: ToolSession?
    private let record: PictureRecord
    /// What the helper is told the caller is: `mcp` or `cli`.
    private let kind: String
    private let options: LineSession.Options
    /// The process of each app launched by its path, by that path.
    private var launched: [String: Int32] = [:]
    /// Whether the caller has cancelled the call being answered.
    private var isCancelled: () -> Bool = { false }

    /// Seconds a request may take when nothing gives it a time of its own: longer than a user has
    /// to answer a prompt, so that a tool of the system's that hangs doesn't hang the server.
    static let patience: TimeInterval = 180

    /// The tools for a caller of `kind`, reaching the helper through connections `open` makes, and
    /// remembering how pictures lie on their windows in `record`.
    init(
        pictures: Bool, kind: String = "mcp", options: LineSession.Options = LineSession.Options(), record: PictureRecord = PictureRecord(),
        open: @escaping () throws -> HarnessConnection, note: @escaping (String) -> Void
    ) {
        let patient = {
            let connection = try open()
            connection.patience = Self.patience
            return connection
        }
        self.pictures = pictures
        self.kind = kind
        self.options = options
        self.record = record
        link = HelperLink(open: patient)
        self.open = patient
        self.note = note
    }

    /// Writes a note on its own line to standard error.
    public static func standardError(_ note: String) {
        FileHandle.standardError.write(Data((note + "\n").utf8))
    }

    /// What the server tells a model when it connects.
    static func instructions(pictures: Bool) -> String {
        let seeing = pictures ? "do runs commands on it, one per line, and see gives a picture of it" : "and do runs commands on it, one per line"
        return """
            \(HarnessProduct.displayName) operates the apps on this computer, and phones and simulators connected to it. \
            look lists what is in an app's window, \(seeing). Look first, then name an element by its ref from the \
            listing or by its label in double quotes. Send the lines you have already decided on together, in one do. \
            A reply that starts with = ran and says what changed; one with ! failed and says why, and the lines after it \
            were not run; one with ~ is a change that landed after an earlier reply. The line help <command> gives a \
            command's options. The user can stop you at any time: when a call says so, ask them to resume, which only \
            they can do.
            """
    }

    /// The tools there are: `look`, `do` and, with `pictures`, `see`.
    static func definitions(pictures: Bool) -> [JSONValue] {
        let app = "App name, bundle ID or pid; sim:<device> for an iOS Simulator, android:<device> for Android."
        let window = property("Window ID or part of its title; by default the focused window.")
        var tools = [
            tool(
                "look", "Look at an app",
                "List what is in an app's window, each element as: ref role \"label\" state. With no app, list the running apps and how many windows each has.",
                [
                    "app": property(app), "window": window,
                    "find": property("List only the elements whose label or value holds this text, in view or not."),
                    "inside": property("List only what is inside this element: its ref, or its label."),
                ], required: [], readOnly: true
            ),
            tool(
                "do", "Operate an app", grammar(pictures: pictures),
                [
                    "app": property(app + " Only clipboard, build, record stop, record frames, device list, wait <seconds> and help work without one."), "window": window,
                    "lines": .object([
                        "type": .array([.string("string"), .string("array")]), "items": .object(["type": .string("string")]),
                        "description": .string("The commands, one per line; or a list of them, one command each."),
                    ]),
                ], required: ["lines"]
            ),
        ]
        if pictures {
            tools.append(tool(
                "see", "Picture an app",
                "A picture of an app's window, or of one element. A point in a later click, scroll or drag is a pixel of the last picture.",
                ["app": property(app), "window": window, "on": property("Picture only this element: its ref, or its label.")],
                required: ["app"], readOnly: true
            ))
        }
        return tools
    }

    /// `do`'s description: what it does, the lines there are, and what the marks of the replies
    /// mean.
    static func grammar(pictures: Bool) -> String {
        let intro = "Run commands in an app's window, one per line. Each line gets one line back."
        return ([intro] + Lines.commandLines(pictures: pictures) + [Lines.elementSentence, Lines.replySentence]).joined(separator: "\n")
    }

    /// The most characters a host is sure to read of a tool's description, or of the instructions:
    /// Claude Code cuts what is longer.
    static let descriptionLimit = 4_096

    /// What a failure for an app that isn't running says after the helper's message.
    static let launchAdvice = " Start it with do and the line launch."

    /// What a failure says after the helper's message: how to start an app that isn't running, or how
    /// to write a role and a label when nothing is called by both together. Nil for any other.
    static func advice(_ error: RPCError) -> String? {
        if isNotRunning(error) { return launchAdvice }
        guard error.code == RPCErrorCode.notFound, let start = error.message.range(of: "Nothing matches “"),
              let end = error.message[start.upperBound...].firstIndex(of: "”") else { return nil }
        let words = error.message[start.upperBound..<end].split(separator: " ", maxSplits: 1).map(String.init)
        guard words.count == 2, Render.printedRoles.contains(words[0].lowercased()) else { return nil }
        return " A role goes before the quotes: \(words[0]) \(Render.quote(words[1], limit: .max))."
    }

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

    /// What `line` launches; nil when it isn't a `launch` line.
    static func launch(_ line: String) -> LaunchLine? {
        guard case .command(.launch(let launch)) = Lines.parse(line) else { return nil }
        return launch
    }

    /// An answer's `pieces` with every one that came later before its first reply saying it landed
    /// after the last answer: an action of this call has its reply before what came later.
    static func markingLater(_ pieces: [AnswerPiece]) -> [AnswerPiece] {
        let first = pieces.firstIndex { $0.status != .later } ?? pieces.count
        return pieces.enumerated().map { index, piece in
            guard index < first else { return piece }
            var marked = piece
            marked.text = afterLastCall + piece.text.dropFirst(2)
            return marked
        }
    }

    private static func property(_ description: String) -> JSONValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    /// A tool as `tools/list` gives it, marked to be loaded from the start by the hosts that would
    /// otherwise have a model search for it.
    private static func tool(
        _ name: String, _ title: String, _ description: String, _ properties: [String: JSONValue], required: [String], readOnly: Bool = false
    ) -> JSONValue {
        .object([
            "name": .string(name), "title": .string(title), "description": .string(description),
            "inputSchema": .object([
                "type": .string("object"), "properties": .object(properties), "required": .array(required.map(JSONValue.string)),
            ]),
            "annotations": .object(["readOnlyHint": .bool(readOnly), "openWorldHint": .bool(false)]),
            "_meta": .object(["anthropic/alwaysLoad": .bool(true)]),
        ])
    }

    /// The names of the tools there are, as a sentence gives them.
    public static let names = "look, do and see"

    /// Runs one tool call and gives its result; it runs no more lines once `isCancelled` says so.
    func call(_ tool: String, _ arguments: MCPArguments, isCancelled: @escaping () -> Bool = { false }) -> JSONValue {
        let (pieces, failed) = answered(tool, arguments, isCancelled: isCancelled)
        return Self.result(Self.content(pieces), isError: failed)
    }

    /// Runs one call and gives what it answers, and whether it failed; what is wrong with the call
    /// itself is one failure.
    func answered(
        _ tool: String, _ arguments: MCPArguments, isCancelled: @escaping () -> Bool = { false }
    ) -> (pieces: [AnswerPiece], failed: Bool) {
        self.isCancelled = isCancelled
        defer { self.isCancelled = { false } }
        return Lines.$offersPictures.withValue(pictures) {
            do {
                return try answer(tool, arguments)
            } catch {
                return ([.failure(Lines.failure(of: error), of: nil, error: error, isUnreadable: error is LineProblem)], true)
            }
        }
    }

    /// A tool call's result: its content, and whether the call failed.
    private static func result(_ content: [JSONValue], isError: Bool) -> JSONValue {
        .object(["content": .array(content), "isError": .bool(isError)])
    }

    private static func text(_ string: String) -> JSONValue {
        .object(["type": .string("text"), "text": .string(string)])
    }

    private func answer(_ tool: String, _ arguments: MCPArguments) throws -> (pieces: [AnswerPiece], failed: Bool) {
        let window = arguments.window("window")
        if case .object(let properties)? = Self.definitions(pictures: pictures).first(where: { $0["name"]?.stringValue == tool })?["inputSchema"]?["properties"] {
            try arguments.check(against: properties, of: tool)
        }
        switch tool {
        case "look": return try look(arguments, window: window)
        case "do":
            let lines = arguments.commands("lines")
            guard !lines.isEmpty else { throw LineProblem("Give the commands to run in lines, one per line.") }
            guard let app = arguments.text("app") else { return try runWithoutApp(lines) }
            return helpAlone(lines) ?? run(lines, app: app, window: window)
        case "see" where pictures:
            let element = arguments.text("on").map { " " + Self.elementWord($0) } ?? ""
            return run(["see" + element], app: try arguments.required("app"), window: window)
        default:
            throw LineProblem("There is no tool \(tool); the tools are \(pictures ? Self.names : "look and do").")
        }
    }

    /// Lists the running apps, or a window's elements, those that hold a text or those inside one
    /// of them; a whole window's listing is followed by the app's other windows.
    private func look(_ arguments: MCPArguments, window: String?) throws -> (pieces: [AnswerPiece], failed: Bool) {
        let (find, inside) = (arguments.text("find"), arguments.text("inside"))
        guard let app = arguments.text("app") else {
            guard window == nil, find == nil, inside == nil else { throw LineProblem("window, find and inside are of an app's window: give app too.") }
            return ([try appsAndWindows()], false)
        }
        if let find {
            guard inside == nil else { throw LineProblem("Give find or inside, not both: find searches the whole window.") }
            return run(["find " + Self.elementWord(find)], app: app, window: window)
        }
        if let inside { return run(["look " + Self.elementWord(inside)], app: app, window: window) }
        var (pieces, failed) = run(["look"], app: app, window: window)
        if !failed, let listed = session?.listedWindow, let others = try? otherWindows(of: app, besides: listed.id) {
            pieces.append(others)
        }
        return (pieces, failed)
    }

    /// Runs lines that work in no app's window, on a session for no app; when one of them needs an
    /// app, none is run.
    private func runWithoutApp(_ lines: [String]) throws -> (pieces: [AnswerPiece], failed: Bool) {
        for line in lines {
            guard case .command(let command) = Lines.parse(line, pictures: pictures), command.needsApp else { continue }
            throw LineProblem("Give app: \(line.trimmingCharacters(in: .whitespaces)) works in an app's window, and look with no app lists the running apps. Nothing was run.")
        }
        if let answered = helpAlone(lines) ?? unreadable(lines) { return answered }
        return run(lines, app: "", window: nil)
    }

    /// The answers to `lines` when they are all `help` lines, which need no helper; nil when one
    /// isn't.
    private func helpAlone(_ lines: [String]) -> (pieces: [AnswerPiece], failed: Bool)? {
        var answers: [AnswerPiece] = []
        for line in lines {
            guard case .command(.help(let word)) = Lines.parse(line, pictures: pictures) else { return nil }
            answers.append(.reply(Lines.help(word, pictures: pictures), to: line))
        }
        return (answers, false)
    }

    /// The answers to `lines` when only `help` lines come before one that can't be read, which need
    /// no helper either; nil when anything else does.
    private func unreadable(_ lines: [String]) -> (pieces: [AnswerPiece], failed: Bool)? {
        for (index, line) in lines.enumerated() {
            if case .problem(let problem) = Lines.parse(line, pictures: pictures), let answers = helpAlone(Array(lines[..<index])) {
                let failure = AnswerPiece.failure(problem, of: line, error: LineProblem(problem), isUnreadable: true)
                return (answers.pieces + [failure] + AnswerPiece.notRun(lines[(index + 1)...]), true)
            }
        }
        return nil
    }

    /// An element as a line names it: one written in a form a listing prints as it is; any other
    /// text as a label in double quotes.
    static func elementWord(_ element: String) -> String {
        if element.hasPrefix("\"") { return element }
        if let (_, after) = Lines.elementPrefix(Substring(element)), after.allSatisfy(\.isWhitespace) { return element }
        return "\"" + element.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Runs `lines` on the session for `app` and `window`, ending any other session and starting
    /// this one first, after the lines that landed since the last answer. A `launch` line runs
    /// outside the session, which can't start in a window of an app that isn't running. When a
    /// session can't start, the line it was for fails, after the replies there are.
    private func run(_ lines: [String], app: String, window: String?) -> (pieces: [AnswerPiece], failed: Bool) {
        var pieces: [AnswerPiece] = []
        var done = 0
        var failed = true
        do {
            failed = try run(lines, app: app, window: window, into: &pieces, done: &done)
        } catch {
            let advice = (error as? RPCError).flatMap(Self.advice)
            pieces.append(.failure(Lines.failure(of: error, adding: advice), of: lines[done], error: error))
            pieces += AnswerPiece.notRun(lines[(done + 1)...])
        }
        return (Self.markingLater(pieces), failed)
    }

    /// Runs `lines` as `run` does, adding what they answer to `pieces` and counting in `done` those
    /// before the one being run; whether one failed. Throws when a session can't start.
    private func run(_ lines: [String], app: String, window: String?, into pieces: inout [AnswerPiece], done: inout Int) throws -> Bool {
        if let current = session, current.app != app || current.window != window || current.target != target(app) {
            leave(current, into: &pieces)
        } else if let current = session {
            let caught = current.catchUp()
            pieces += current.isLost ? caught.dropLast() : caught
            if current.isLost { session = nil }
        }
        while done < lines.count, !isCancelled() {
            if let launch = Self.launch(lines[done]) {
                if window != nil, let current = session { leave(current, into: &pieces) }
                do {
                    let launched = try start(launch, app: app, window: window)
                    var reply = AnswerPiece.reply(launched.reply, to: lines[done])
                    reply.result = launched.result
                    pieces.append(reply)
                } catch {
                    pieces.append(.failure(Lines.failure(of: error), of: lines[done], error: error))
                    pieces += AnswerPiece.notRun(lines[(done + 1)...])
                    return true
                }
                done += 1
                continue
            }
            let end = lines[done...].firstIndex { Self.launch($0) != nil } ?? lines.count
            if try perform(lines, upTo: end, app: app, window: window, into: &pieces, done: &done) {
                pieces += AnswerPiece.notRun(lines[end...])
                return true
            }
        }
        return false
    }

    /// Ends the session of another app or window, with its last lines. A lost connection is said as
    /// something that came later, since it isn't a failure of the lines that follow.
    private func leave(_ current: ToolSession, into pieces: inout [AnswerPiece]) {
        session = nil
        pieces += current.finish().map { piece in
            guard piece.status == .failed else { return piece }
            return AnswerPiece(text: Lines.Mark.later.rawValue + piece.text.dropFirst(), status: .later)
        }
    }

    /// Runs a `launch` line on the connection the tools share, once: when the connection closes
    /// after the request that launches was sent, it may have been carried out.
    private func start(_ launch: LaunchLine, app: String, window: String?) throws -> LaunchLine.Launched {
        var sent = false
        do {
            let came = try link.with(isRepeatable: { !sent }) {
                try launch.run(app: app, running: target(app), window: window, directory: options.directory, on: $0) { sent = true }
            }
            if Self.isPath(app), let process = came.app { launched[app] = process.pid }
            return came
        } catch where sent && HelperLink.isClosed(error) {
            throw LineProblem("Lost the connection to the helper while launching, so it may or may not have launched; look before writing it again.")
        }
    }

    /// Whether `app` is the path of an app and not its name.
    static func isPath(_ app: String) -> Bool {
        app.contains("/") && Target.simulatorDevice(in: app) == nil && Target.androidDevice(in: app) == nil
    }

    /// What the helper knows a running app by: `app` itself, or for a path the process launched from
    /// it, or else the app's bundle ID, or its file's name where it has none.
    private func target(_ app: String) -> String {
        guard Self.isPath(app) else { return app }
        if let pid = launched[app], kill(pid, 0) == 0 || errno == EPERM { return String(pid) }
        let path = (app as NSString).expandingTildeInPath
        let file = ((path as NSString).lastPathComponent as NSString)
        return Bundle(path: path)?.bundleIdentifier ?? (file.pathExtension == "app" ? file.deletingPathExtension : file as String)
    }

    /// The window `window` names now, by its ID or its title.
    private func windowID(_ window: String, of app: String) throws -> UInt32 {
        if let id = UInt32(window) { return id }
        let windows = try link.with { try $0.call(WindowsMethod.self, .init(app: target(app))).windows }
        return try WindowTitles.id(of: window, in: windows, app: Self.isPath(app) ? (app as NSString).lastPathComponent : app)
    }

    /// Runs the lines from `done` to `end` on the session for `app` and `window`, starting one when
    /// there is none or a title is another window's now, and counts them in `done`; whether one
    /// failed. When the connection closes while a line that only reads runs, a new session runs the
    /// lines again from it, once; when an action was being sent, the session's failure stands, the
    /// lines behind it are not run, and the session is ended.
    private func perform(
        _ lines: [String], upTo end: Int, app: String, window: String?, into pieces: inout [AnswerPiece], done: inout Int
    ) throws -> Bool {
        let id = try window.map { try windowID($0, of: app) }
        if let current = session, current.windowID != id { leave(current, into: &pieces) }
        var retried = false
        while true {
            let current = try session ?? ToolSession(
                app: app, target: target(app), window: window, windowID: id, kind: kind, options: options, record: record, open: open, note: note,
                isCancelled: { [unowned self] in isCancelled() }
            )
            session = current
            let (performed, written) = current.perform(Array(lines[done..<end]))
            guard let lost = performed.lost else {
                pieces += written
                done = end
                return performed.failed
            }
            session = nil
            if !retried, HelperLink.isClosed(lost.error), Self.onlyReads(lines[done + lost.line]) {
                pieces += written.dropLast()
                done += lost.line
                retried = true
                continue
            }
            pieces += written + AnswerPiece.notRun(lines[(done + lost.line + 1)..<end])
            done = end
            return true
        }
    }

    /// Whether `line` is a command that only reads the window.
    static func onlyReads(_ line: String) -> Bool {
        guard case .command(let command) = Lines.parse(line) else { return false }
        return command.onlyReads
    }

    /// The running apps, one a line.
    private func appsAndWindows() throws -> AnswerPiece {
        let running = try link.with { connection in
            RunningApps(
                apps: try connection.call(AppsMethod.self, .init()).apps, windows: try connection.call(WindowsMethod.self, .init()).windows
            )
        }
        return AnswerPiece(text: Self.appsAndWindows(running.apps, running.windows), status: .ran, line: "look", result: running)
    }

    /// The running apps and their windows, as JSON gives them.
    private struct RunningApps: Encodable {
        var apps: [AppsMethod.App]
        var windows: [WindowInfo]
    }

    /// The most lines `look` with no app gives with the apps that have no window in them.
    static let appListLimit = 20

    /// Apps as `look` with no app gives them, one a line with how many windows it has, whether it is
    /// in front, and its pid when another has its name: those with windows and the one in front,
    /// then the others when every app fits in `appListLimit` lines or none has a window.
    static func appsAndWindows(_ apps: [AppsMethod.App], _ windows: [WindowInfo]) -> String {
        let counted = apps.map { app in (app: app, count: windows.filter { $0.app.pid == app.pid }.count) }
        let shown = counted.filter { $0.count > 0 || $0.app.active }
        let idle = counted.filter { $0.count == 0 && !$0.app.active }
        let listed = !shown.contains { $0.count > 0 } || counted.count < appListLimit ? shown + idle : shown
        guard !listed.isEmpty else { return "no apps running" }
        return listed.map { app, count in
            let shared = apps.filter { $0.name == app.name }.count > 1 ? " (pid \(app.pid))" : ""
            return "\(app.name)\(shared): " + (count == 0 ? "no windows" : count == 1 ? "1 window" : "\(count) windows") + (app.active ? ", in front" : "")
        }.joined(separator: "\n")
    }

    /// The line after a listing naming `app`'s other windows than `listed`; nil when it has none.
    private func otherWindows(of app: String, besides listed: UInt32) throws -> AnswerPiece? {
        let windows = try link.with { try $0.call(WindowsMethod.self, .init(app: target(app))).windows }.filter { $0.id != listed }
        return Self.otherWindows(windows).map { AnswerPiece(text: $0, status: .ran, result: windows, addition: "otherWindows") }
    }

    /// The most other windows the line after a listing names.
    static let otherWindowLimit = 8

    /// The longest title the line after a listing gives whole.
    static let otherTitleLimit = 30

    /// The line naming `others`, the windows a listing didn't show, so one can be asked for.
    static func otherWindows(_ others: [WindowInfo]) -> String? {
        guard !others.isEmpty else { return nil }
        let titles = others.prefix(otherWindowLimit).map { window -> String in
            var title: String = window.title
            if title.count > otherTitleLimit { title = String(title.prefix(otherTitleLimit - 1)) + "…" }
            return "\"\(title)\""
        }
        let more = others.count > otherWindowLimit ? " and \(others.count - otherWindowLimit) more" : ""
        let noun = others.count == 1 ? "other window" : "other windows"
        return Lines.line(.reply, "\(others.count) \(noun): \(titles.joined(separator: ", "))\(more); name one in window to look at it")
    }

    /// An answer's content: each run of lines as one text block, and each picture as an image
    /// block after the text that ends with its reply line.
    static func content(_ pieces: [AnswerPiece]) -> [JSONValue] {
        var content: [JSONValue] = []
        var lines: [String] = []
        for piece in pieces {
            lines.append(piece.text)
            guard let picture = piece.picture else { continue }
            content.append(text(lines.joined(separator: "\n")))
            content.append(.object(["type": .string("image"), "data": .string(picture.pngBase64), "mimeType": .string("image/png")]))
            lines = []
        }
        if !lines.isEmpty { content.append(text(lines.joined(separator: "\n"))) }
        return content
    }
}

/// What a session has written and no answer has given yet.
private final class WrittenPieces {
    var pieces: [AnswerPiece] = []

    /// Gives the pieces written and forgets them.
    func take() -> [AnswerPiece] {
        defer { pieces = [] }
        return pieces
    }
}

/// One session of the server's, on a connection of its own, for one app and window.
final class ToolSession {
    let app: String
    /// What the helper knows the app by.
    let target: String
    /// The window as the call named it, nil for the focused one, and the ID it had then.
    let window: String?
    let windowID: UInt32?
    private let session: LineSession
    private let written = WrittenPieces()

    /// Opens a connection with `open` and says hello, giving `note` the line that says where the user
    /// allows an agent that isn't paired yet. `record` holds how pictures lie on their windows, and
    /// outlives the session.
    init(
        app: String, target: String, window: String?, windowID: UInt32?, kind: String, options: LineSession.Options, record: PictureRecord,
        open: () throws -> HarnessConnection, note: (String) -> Void, isCancelled: @escaping () -> Bool
    ) throws {
        (self.app, self.target, self.window, self.windowID) = (app, target, window, windowID)
        let connection = try open()
        record.session = try connection.helloAnnouncingPairing(kind: kind, note: note).caller.session
        let written = self.written
        session = LineSession(
            connection: connection, target: Target(app: target, window: windowID), options: options, record: record,
            adding: MCPTools.advice, isCancelled: isCancelled
        ) { written.pieces.append($0) }
    }

    /// Runs `lines` and gives what the session did with them and everything it wrote, starting
    /// with the lines that came since the last call.
    func perform(_ lines: [String]) -> (LineSession.Performed, [AnswerPiece]) {
        let performed = session.perform(lines)
        return (performed, written.take())
    }

    /// Whether the session's connection has been lost.
    var isLost: Bool { session.isLost }

    /// The window the session's last listing showed.
    var listedWindow: WindowInfo? { session.listedWindow }

    /// Takes the lines that came for the running action, finding out whether the connection was
    /// lost while the session was idle, and gives everything not given yet.
    func catchUp() -> [AnswerPiece] {
        session.catchUp()
        return written.take()
    }

    /// Takes the last lines of the running action, and gives everything not given yet.
    func finish() -> [AnswerPiece] {
        session.finish()
        return written.take()
    }
}
