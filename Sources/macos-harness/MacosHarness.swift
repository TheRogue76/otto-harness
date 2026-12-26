import ArgumentParser
import Foundation
import HarnessClient
import HarnessProtocol

@main
struct MacosHarness: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: HarnessProduct.commandName,
        abstract: "Let agents see and operate the apps on this computer, and simulators and phones.",
        discussion: "look, do and see are for apps: look lists what is in a window, do runs lines in it (`do 'help'` lists them), and see gives a picture. The rest set \(HarnessProduct.displayName) up and control it. Commands talk to the \(HarnessProduct.displayName) menu bar helper, which holds the Screen Recording and Accessibility permissions. The helper starts automatically.",
        version: HarnessVersion.string,
        subcommands: [
            Look.self, DoLines.self, See.self, Ask.self, FlowCommand.self, JournalCommand.self, Doctor.self, Setup.self, PermissionsCommand.self, Stop.self,
            Resume.self, MCP.self, Spike.self, Parse.self,
        ]
    )

    /// Runs the command, or explains one the CLI doesn't have.
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if let message = unknownCommand(in: arguments) {
            Output.error(message)
            Foundation.exit(64)
        }
        main(arguments)
    }

    /// What to say when `arguments` start with a command the CLI doesn't have; nil when they don't.
    static func unknownCommand(in arguments: [String]) -> String? {
        let names = configuration.subcommands.map { $0.configuration.commandName ?? $0._commandName }
        return UnknownCommand.message(for: arguments, commands: names)
    }
}

struct OutputOptions: ParsableArguments {
    @Flag(help: "Print JSON instead of text.")
    var json = false
}

enum Output {
    static func json<T: Encodable>(_ value: T, encoder: JSONEncoder = HarnessJSON.encoder) throws {
        encoder.outputFormatting.insert(.prettyPrinted)
        print(String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    static func error(_ message: String) {
        fflush(nil)
        FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    }

    static func note(_ message: String) {
        fflush(nil)
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}

extension HarnessConnection {
    /// Opens a connection and, if this agent isn't paired yet, tells the user where to approve it.
    static func openAnnouncingPairing() throws -> HarnessConnection {
        let connection = try HarnessConnection.open()
        _ = try connection.helloAnnouncingPairing(kind: "cli", note: Output.note)
        return connection
    }
}

/// Runs a body, turning client and RPC errors into a message and exit code 1. With `json`, the
/// message is printed to stdout as `{"error": {"code": …, "message": …}}`.
func reportingErrors(json: Bool = false, _ body: () throws -> Void) throws {
    do {
        try body()
    } catch let error as HarnessClientError {
        try fail(RPCError(code: RPCErrorCode.internalError, message: error.description), json: json)
    } catch let error as RPCError {
        try fail(error, json: json)
    } catch SocketError.timedOut {
        try fail(RPCError(code: RPCErrorCode.timedOut, message: SocketError.timedOut.description), json: json)
    } catch let error as SocketError {
        try fail(RPCError(code: RPCErrorCode.internalError, message: error.description), json: json)
    }
}

/// Reports `error` as text on stderr, or as JSON on stdout, and exits with code 1.
func fail(_ error: RPCError, json: Bool) throws -> Never {
    if json {
        try Output.json(["error": error])
    } else {
        Output.error(error.message)
    }
    throw ExitCode.failure
}
