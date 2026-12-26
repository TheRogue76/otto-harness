import Foundation
import HarnessProtocol

/// `look`, `do` and `see` as commands: each runs once, on the code of the MCP server's tools, and
/// answers in the same words.
public enum CommandLineVerbs {
    /// What a command answers.
    public struct Answer {
        let pieces: [AnswerPiece]

        /// The lines to print, each reply after the changes that came before it.
        public var text: String { pieces.map(\.text).joined(separator: "\n") }

        /// The code to exit with: 0 when every line ran, 64 when the first that failed couldn't be
        /// read, and 1 when it failed.
        public var exitCode: Int32 {
            guard let failure = pieces.first(where: { $0.status == .failed }) else { return 0 }
            return failure.isUnreadable ? 64 : 1
        }

        /// One result for each line, for a program.
        public var results: [LineResult] {
            var results: [LineResult] = []
            for piece in pieces {
                if let name = piece.addition, let last = results.indices.last, case .object(var result)? = results[last].result {
                    result[name] = piece.result.flatMap { try? JSONValue(encoding: $0) }
                    results[last].result = .object(result)
                } else if piece.status == .later, !results.isEmpty {
                    results[results.count - 1].later = (results[results.count - 1].later ?? []) + [String(piece.text.dropFirst(2))]
                } else {
                    results.append(LineResult(piece))
                }
            }
            return results
        }
    }

    /// What came of one line, for a program.
    public struct LineResult: Encodable {
        /// The line; nil when what failed was the call itself.
        var line: String?
        var status: AnswerPiece.Status
        /// What the line answers, without its mark.
        var reply: String?
        /// The file a picture was saved in.
        var path: String?
        /// The helper's result, with the fields its request gives.
        var result: JSONValue?
        var error: RPCError?
        /// The changes that landed after the reply.
        var later: [String]?

        init(_ piece: AnswerPiece) {
            line = piece.line?.trimmingCharacters(in: .whitespacesAndNewlines)
            status = piece.status
            path = piece.path
            error = piece.error
            if piece.status == .ran { reply = piece.text.hasPrefix("= ") ? String(piece.text.dropFirst(2)) : piece.text }
            var picture = piece.picture
            picture?.pngBase64 = ""
            let made: (any Encodable)? = picture ?? piece.result
            if status == .ran { result = made.flatMap { try? JSONValue(encoding: $0) } }
        }
    }

    /// Lists the running apps, or what is in an app's window: all that is in view, the elements that
    /// hold `find`, or what is inside one element.
    public static func look(app: String?, window: String?, find: String?, inside: String?, note: @escaping (String) -> Void) -> Answer {
        let given = ["app": app, "window": window, "find": find, "inside": inside].compactMapValues { $0.map(JSONValue.string) }
        return answer("look", given, note: note)
    }

    /// Runs lines, in an app's window or in none.
    public static func run(_ lines: [String], app: String?, window: String?, note: @escaping (String) -> Void) -> Answer {
        var given = ["app": app, "window": window].compactMapValues { $0.map(JSONValue.string) }
        given["lines"] = .array(lines.map(JSONValue.string))
        return answer("do", given, note: note)
    }

    /// Saves a picture of an app's window, or of one element, in `file` or a file of Otto's own.
    public static func see(app: String, window: String?, on: String?, file: String?, note: @escaping (String) -> Void) -> Answer {
        let given = ["app": app, "window": window, "on": on].compactMapValues { $0.map(JSONValue.string) }
        return answer("see", given, file: file, note: note)
    }

    /// The commands in `text`, one a line.
    public static func lines(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }
    }

    /// Why the first of `lines` that can't be read, or that needs an app when none is given, can't
    /// run; nil when they all can.
    public static func problem(in lines: [String], hasApp: Bool) -> String? {
        for line in lines {
            switch Lines.parse(line) {
            case .problem(let message): return "\(line): \(message)"
            case .command(let command) where command.needsApp && !hasApp: return "\(line): it works in an app's window, and no app is given."
            case .blank, .command: continue
            }
        }
        return nil
    }

    /// What to say after `answer` to a caller who gave each word as a line of its own, as a shell
    /// does with a line that isn't in quotes; nil when that isn't what went wrong.
    public static func quotingAdvice(for answer: Answer, to lines: [String]) -> String? {
        guard lines.count > 1, answer.exitCode == 64, lines.contains(where: { !$0.contains(" ") }) else { return nil }
        return "Each argument is one line, so a line of several words goes in quotes: \(HarnessProduct.commandName) do -a Notes 'press \"Save\"' 'look'"
    }

    /// Where the measures of the pictures commands took are kept, for the points of later ones.
    static var pictureFile: URL { TemporaryScreenshots.directory.appendingPathComponent("pictures.json") }

    /// Runs one of the three verbs.
    static func answer(
        _ verb: String, _ given: [String: JSONValue], file: String? = nil, open: @escaping () throws -> HarnessConnection = { try HarnessConnection.open() },
        record: URL? = pictureFile, note: @escaping (String) -> Void
    ) -> Answer {
        var options = LineSession.Options()
        options.waitsForBuilds = true
        options.listPatience = 180
        options.savePicture = { picture in try save(picture, in: file) }
        let tools = MCPTools(pictures: true, kind: "cli", options: options, record: PictureRecord(file: record), open: open, note: note)
        return Answer(pieces: tools.answered(verb, MCPArguments(.object(given))).pieces)
    }

    /// Writes a picture to `file`, or to a new file of Otto's own, and gives its path.
    static func save(_ picture: ScreenshotMethod.Result, in file: String?) throws -> String {
        guard let data = Data(base64Encoded: picture.pngBase64) else { throw LineProblem("the picture isn't valid base64") }
        let url = try file.map { URL(fileURLWithPath: LaunchMethod.openItem($0)) } ?? TemporaryScreenshots.file(for: picture.window)
        try data.write(to: url)
        return url.path
    }
}

/// The command line's own words for a command it doesn't have.
public enum UnknownCommand {
    /// What to say when `arguments` start with something that is none of `commands`; nil when they
    /// don't.
    public static func message(for arguments: [String], commands: [String]) -> String? {
        guard let word = arguments.first, !word.hasPrefix("-"), word != "help", !commands.contains(word) else { return nil }
        let name = HarnessProduct.commandName
        return "There's no command “\(word)”. \(HarnessProduct.displayName) has three for apps, look, do and see, and what is done in an app is a line of do: "
            + "`\(name) do 'help'` lists the lines, and `\(name) --help` the commands."
    }
}
