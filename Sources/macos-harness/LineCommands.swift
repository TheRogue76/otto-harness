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
    @Flag(help: "Say what each line would do, and do nothing.")
    var dryRun = false
    @OptionGroup var output: OutputOptions

    func run() throws {
        if dryRun { HarnessConnection.startDryRun() }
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

struct Ask: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Do what a plain request says, such as scroll down or press Save.",
        discussion: """
            It knows short requests of common forms and runs them as lines of `do`, with no AI: scrolling, tabs, going back, copying \
            and saving, pressing a control by its name, setting a field or a switch, typing, menus, and opening or quitting an \
            app. Each line it runs is written to standard error, and answered as `do` answers. A request it doesn't know runs \
            nothing and exits with 64.

              \(HarnessProduct.commandName) ask open Safari
              \(HarnessProduct.commandName) ask -a Safari scroll down a bit
              \(HarnessProduct.commandName) ask -a Notes "type hello and press return"

            On Linux, with no request it opens the bar the user asks in, once that is turned on in Otto's window: \
            for a desktop, such as Sway, where a key starts a command. Only the user can open it, not an agent.
            """
    )

    @Argument(help: "The request, in quotes or not.")
    var request: [String] = []
    @Option(name: .shortAndLong, help: "The app it is for, as for do; not needed when the request names one, as in open Safari.")
    var app: String?
    @Option(name: .shortAndLong, help: windowHelp)
    var window: String?
    @Flag(help: .hidden)
    var pressed = false
    @Flag(help: .hidden)
    var released = false
    @OptionGroup var output: OutputOptions

    func validate() throws {
        #if !os(Linux)
        if request.isEmpty { throw ValidationError("Missing expected argument '<request> ...'") }
        #endif
    }

    func run() throws {
        if request.isEmpty { return try openBar() }
        let said = request.joined(separator: " ")
        guard let understood = SpokenRequest.understood(said) else {
            Output.error("“\(said)” isn't a request \(HarnessProduct.displayName) knows, so nothing was done. It knows ones like \(SpokenRequest.examples.joined(separator: ", ")).")
            throw ExitCode(64)
        }
        guard let target = understood.app ?? app else {
            Output.error("Say which app it is for with -a, like \(HarnessProduct.commandName) ask -a Safari \(said).")
            throw ExitCode(64)
        }
        for line in understood.lines { Output.note("> \(line)") }
        try output.show(CommandLineVerbs.run(understood.lines, app: target, window: understood.app == nil ? window : nil, note: Output.note))
    }

    /// Opens the talk bar, or closes it when it has the keyboard.
    private func openBar() throws {
        guard app == nil, window == nil else { throw ValidationError("Say what to do in the app, like \(HarnessProduct.commandName) ask -a Safari scroll down.") }
        let now = Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
        let key: TalkOpenMethod.Key? = pressed ? .pressed : released ? .released : nil
        try reportingErrors(json: output.json) {
            _ = try HarnessConnection.open().call(TalkOpenMethod.self, .init(key: key, at: key == nil ? nil : now), timeout: 15)
        }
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
