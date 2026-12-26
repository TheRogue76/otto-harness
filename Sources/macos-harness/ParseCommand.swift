import ArgumentParser
import HarnessClient

/// Reads a command, and the lines of a `do`, and says what is wrong with them without running
/// anything, for `scripts/check_examples.py`.
struct Parse: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Check that a command can be read, without running it.",
        shouldDisplay: false
    )

    @Argument(parsing: .captureForPassthrough)
    var arguments: [String] = []

    func run() throws {
        if let message = MacosHarness.unknownCommand(in: arguments) { throw ValidationError(message) }
        let command: any ParsableCommand
        do {
            command = try MacosHarness.parseAsRoot(arguments)
        } catch {
            MacosHarness.exit(withError: error)
        }
        guard let given = command as? DoLines else { return }
        if let problem = CommandLineVerbs.problem(in: given.lines, hasApp: given.app != nil) { throw ValidationError(problem) }
    }
}
