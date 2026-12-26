import ArgumentParser
import Foundation
import HarnessClient
import HarnessProtocol

private let appHelp: ArgumentHelp = "App name, bundle ID or pid; sim:<device> for an iOS Simulator, android:<device> for Android."
private let windowHelp: ArgumentHelp = "Window ID or part of its title; by default the focused window."

struct Look: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "List what is in an app's window, or the running apps.",
        discussion: "Each element is given as: ref role \"label\" state. A line of `do` names one by its ref, or by its label in double quotes."
    )

    @Option(name: .shortAndLong, help: appHelp)
    var app: String?
    @Option(name: .shortAndLong, help: windowHelp)
    var window: String?
    @Option(help: "List only the elements whose label or value holds this text, in view or not.")
    var find: String?
    @Option(help: "List only what is inside this element: its ref, or its label.")
    var inside: String?
    @OptionGroup var output: OutputOptions

    func run() throws {
        try output.show(CommandLineVerbs.look(app: app, window: window, find: find, inside: inside, note: Output.note))
    }
}

struct DoLines: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "do",
        abstract: "Run lines in an app's window: press, set, type, menu and the others.",
        discussion: """
            Each argument is one line, and without any the lines are read from standard input. Each gets one line back: = says \
            what changed, ! why it failed, and the lines after a failure aren't run. `do 'help'` lists the lines there are, and \
            `do 'help press'` explains one.

              \(HarnessProduct.commandName) do -a Calculator 'press "7"' 'press "Multiply"' 'press "6"' 'press "Equals"' look
            """
    )

    @Argument(help: "The lines, one an argument.")
    var lines: [String] = []
    @Option(name: .shortAndLong, help: appHelp)
    var app: String?
    @Option(name: .shortAndLong, help: windowHelp)
    var window: String?
    @OptionGroup var output: OutputOptions

    func run() throws {
        let given = lines.isEmpty ? CommandLineVerbs.lines(in: String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) : lines
        guard !given.isEmpty else {
            throw ValidationError("Give the lines to run, each an argument or a line of standard input; `\(HarnessProduct.commandName) do 'help'` lists them.")
        }
        let answer = CommandLineVerbs.run(given, app: app, window: window, note: Output.note)
        if !lines.isEmpty, let advice = CommandLineVerbs.quotingAdvice(for: answer, to: lines) { Output.note(advice) }
        try output.show(answer)
    }
}

struct See: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Save a picture of an app's window, or of one element, and print where it is.",
        discussion: "A point in a later line of `do`, such as click 120,45, is a pixel of the last picture you took of that window, in this session: another agent's doesn't count, and a point is refused once the window has another size."
    )

    @Option(name: .shortAndLong, help: appHelp)
    var app: String
    @Option(name: .shortAndLong, help: windowHelp)
    var window: String?
    @Option(help: "Picture only this element: its ref, or its label.")
    var on: String?
    @Option(name: .shortAndLong, help: "The PNG to write; by default a temporary file, deleted after an hour.")
    var out: String?
    @OptionGroup var output: OutputOptions

    func run() throws {
        try output.show(CommandLineVerbs.see(app: app, window: window, on: on, file: out, note: Output.note))
    }
}

extension OutputOptions {
    /// Prints an answer, as lines or as one JSON result for each line, and exits with its code.
    func show(_ answer: CommandLineVerbs.Answer) throws {
        if json {
            try Output.json(answer.results)
        } else {
            print(answer.text)
        }
        if answer.exitCode != 0 { throw ExitCode(answer.exitCode) }
    }
}
