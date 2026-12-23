import ArgumentParser
import Foundation
import HarnessClient
import HarnessProtocol

/// `otto live`: runs commands read one per line from standard input on one connection, writing a
/// line back for each.
struct LiveCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "live",
        abstract: "Operate one app window with commands read one per line, answering each with a line.",
        shouldDisplay: false
    )

    @Option(name: .shortAndLong, help: "App name, bundle ID or pid.")
    var app: String?

    @Option(name: .shortAndLong, help: "Window ID from `windows`, or part of the window's title; defaults to the focused window.")
    var window: String?

    @Flag(help: "Print the commands as text for a model's prompt and exit.")
    var describe = false

    func validate() throws {
        if !describe, app == nil { throw ValidationError("Missing expected argument '--app <app>': the app to operate.") }
    }

    func run() throws {
        if describe {
            print(LiveLines.describe)
            return
        }
        guard let app else { return }
        var succeeded = true
        try reportingErrors {
            let (connection, hello) = try HarnessConnection.openAnnouncingPairingWithHello()
            let windowID = try window.map { try WindowTitles.resolve($0, app: app, connection: connection) }
            try LiveSession.announce(on: connection, name: hello.caller.displayName, liveAllowed: hello.caller.liveAllowed, note: Output.note)
            let input = LiveInputQueue()
            Thread {
                while let line = readLine(strippingNewline: true) { input.append(line) }
                input.finish()
            }.start()
            let session = LiveSession(connection: connection, target: Target(app: app, window: windowID), input: input) { line in
                FileHandle.standardOutput.write(Data((line + "\n").utf8))
            }
            succeeded = session.run()
        }
        if !succeeded { throw ExitCode.failure }
    }
}
