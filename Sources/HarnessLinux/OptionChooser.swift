import Foundation
import HarnessCore
import HarnessProtocol

/// One option of a control that opens a menu or a list.
struct ControlOption: Equatable, Sendable {
    var label: String
    var isEnabled = true
    /// The element's object path; empty for an option that is known only by its position.
    var path: String
    /// Its place in the list counted from 0, when the list says.
    var position: Int?
}

/// A control that opens a menu or a list to choose from, as `OptionChooser` needs it.
protocol OptionControl: Sendable {
    /// What the control says is chosen; nil when it has no value that says.
    func chosen() async -> String?
    /// Whether a menu that isn't the control's is open, which a press would go to.
    func isOtherMenuOpen() async -> Bool
    /// Whether what it is called came to show the option with this label, for a control without a
    /// value.
    func isNamed(after label: String) async -> Bool
    /// Its options when it lists them while it is closed; nil when it doesn't.
    func closedOptions() async -> [ControlOption]?
    /// The options of the menu or list that is open and belongs to it; nil when there is none.
    func openOptions() async -> [ControlOption]?
    /// The options of the open list with those it hadn't built yet, until one is called `wanted`.
    func options(seeking wanted: String, after shown: [ControlOption]) async throws -> [ControlOption]
    /// Whether the control, or what it opened, says it is open.
    func isOpen() async -> Bool
    /// Asks it to open.
    func open() async throws
    /// Asks it to close, through accessibility.
    func close() async
    /// Presses one of its options.
    func press(_ option: ControlOption) async throws
    /// What to add to the error that the control showed no options; empty when nothing helps.
    func openingAdvice() async -> String
}

/// Chooses an option by its name in a control that opens a menu or a list, reads the control back,
/// and leaves nothing it opened open, however it ends.
struct OptionChooser {
    /// What a set or a choice left in a control.
    struct Done: Equatable {
        /// The value the control should hold.
        var asked: String
        /// What became of it; nil when the control has no value that says.
        var outcome: SetValue.Outcome?
        /// Whether the control was as asked before anything was done.
        var wasSo = false
    }

    /// The control, as messages name it.
    var name: String
    /// Whether the user stopped the agent.
    var aborted: @Sendable () async -> Bool = { false }
    /// How long a control gets to show its options after a press.
    var patience = Duration.milliseconds(1500)
    /// How long what it opened gets to close.
    var closing = Duration.milliseconds(700)
    /// How long a choice made while the control is closed gets to show in it.
    var closedPatience = Duration.milliseconds(500)
    var now: @Sendable () -> ContinuousClock.Instant = { .now }
    var sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }

    /// Chooses the option called `wanted`; an option that isn't there, or is disabled, is an error,
    /// and so is another control's menu that is open, which isn't touched.
    func choose(_ wanted: String, in control: some OptionControl) async throws -> Done {
        let before = await control.chosen()
        if let before, !before.isEmpty, before == wanted.trimmingCharacters(in: .whitespacesAndNewlines) {
            return Done(asked: before, outcome: .took, wasSo: true)
        }
        let closed = await control.closedOptions()
        guard !(await control.isOtherMenuOpen()) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Another menu is open in the app, so \(name) wasn't opened; close that first.")
        }
        if let options = closed, !options.isEmpty, !(await control.isOpen()) {
            let option = try pick(wanted, in: options)
            if option.label == before { return Done(asked: option.label, outcome: .took, wasSo: true) }
            try await checkStop()
            try await control.press(option)
            let outcome = await readBack(option.label, before: before, in: control, limit: closedPatience)
            guard case .refused? = outcome else { return Done(asked: option.label, outcome: outcome) }
        }
        let option: ControlOption
        var wasSo = false
        do {
            let shown = try await opened(control)
            option = try pick(wanted, in: try await control.options(seeking: wanted, after: shown))
            try await checkStop()
            wasSo = option.label == before
            if !wasSo { try await control.press(option) }
        } catch {
            guard await close(control, waiting: .zero) else { throw stillOpen(after: error) }
            throw error
        }
        guard await close(control, waiting: wasSo ? .zero : closing) else {
            throw stillOpen(after: RPCError(code: RPCErrorCode.failed, message: "“\(SetValue.shortened(option.label))” was pressed in \(name)."))
        }
        if wasSo { return Done(asked: option.label, outcome: .took, wasSo: true) }
        return Done(asked: option.label, outcome: await readBack(option.label, before: before, in: control, limit: .seconds(1)))
    }

    /// The option called `wanted`, unless there is none, several differ from it in case alone, or
    /// it is disabled.
    func pick(_ wanted: String, in options: [ControlOption]) throws -> ControlOption {
        let labels = options.map(\.label)
        let option: ControlOption
        switch OptionChoice.find(wanted, in: labels) {
        case .one(let index): option = options[index]
        case .none: throw OptionChoice.missing(wanted, in: labels, of: name)
        case .several(let alike): throw OptionChoice.ambiguous(wanted, alike.map { labels[$0] }, of: name)
        }
        guard option.isEnabled else {
            throw RPCError(code: RPCErrorCode.disabled, message: "“\(SetValue.shortened(option.label))” in \(name) is disabled, so nothing was chosen.")
        }
        return option
    }

    /// Opens the control unless it is open, and returns its options once they are the same twice.
    /// A press that brings up nothing is repeated once, since it closes what a control that
    /// doesn't say so had open.
    private func opened(_ control: some OptionControl) async throws -> [ControlOption] {
        if let options = await control.openOptions(), !options.isEmpty { return options }
        for _ in 0..<2 {
            try await checkStop()
            try await control.open()
            let started = now()
            var last: [ControlOption]?
            while now() - started < patience {
                await sleep(.milliseconds(60))
                try await checkStop()
                guard let options = await control.openOptions(), !options.isEmpty else { continue }
                if options.map(\.label) == last?.map(\.label) { return options }
                last = options
            }
            if let last { return last }
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(name) showed no options to choose from.\(await control.openingAdvice())")
    }

    /// Waits until the control is closed, then asks it to close if it isn't after `waiting`; false
    /// when it stays open.
    private func close(_ control: some OptionControl, waiting: Duration) async -> Bool {
        if await isClosed(control, within: waiting) { return true }
        await control.close()
        return await isClosed(control, within: closing)
    }

    private func isClosed(_ control: some OptionControl, within limit: Duration) async -> Bool {
        let started = now()
        while await control.isOpen() {
            guard now() - started < limit else { return false }
            await sleep(.milliseconds(50))
        }
        return true
    }

    /// What became of choosing `label`: judged by the control's value where it has one, else taken
    /// when its name shows the option, else nil.
    private func readBack(_ label: String, before: String?, in control: some OptionControl, limit: Duration) async -> SetValue.Outcome? {
        guard let held = await control.chosen(), !held.isEmpty else { return await control.isNamed(after: label) ? .took : nil }
        var check = ValueCheck(asked: label, before: before)
        check.limit = limit
        (check.now, check.sleep) = (now, sleep)
        return await check.watch { await control.chosen() }
    }

    private func checkStop() async throws {
        if await aborted() { throw LinuxDesktop.stoppedPartway }
    }

    /// `error` with a warning that what the control opened is still open.
    private func stillOpen(after error: any Error) -> RPCError {
        let failure = error as? RPCError
        return RPCError(
            code: failure?.code ?? RPCErrorCode.failed,
            message: "\(failure?.message ?? String(describing: error)) What \(name) opened is still open\(Self.leftOpen)"
        )
    }

    /// The end of the message of an error after which something is still open.
    private static let leftOpen = "; close it with `key escape`, or a click elsewhere."

    /// Whether an error has to be passed on whatever is tried next: the user stopped the agent, or
    /// something is still open.
    static func isFinal(_ error: any Error) -> Bool {
        guard let error = error as? RPCError else { return false }
        return error.code == RPCErrorCode.stoppedByUser || error.message.hasSuffix(leftOpen)
    }

    /// Whether a control's own name says that the option `label` was chosen: it is that, or it
    /// changed and holds it as whole words now.
    static func showsChoice(_ label: String, before: String?, now: String?) -> Bool {
        guard let now else { return false }
        if now == label { return true }
        guard now != before, let range = now.range(of: label) else { return false }
        let ends = [now[..<range.lowerBound].last, now[range.upperBound...].first].compactMap(\.self)
        return ends.allSatisfy { !$0.isLetter && !$0.isNumber }
    }
}

extension LinuxDesktop {
    /// The error for an action the user stopped while it was under way.
    static let stoppedPartway = RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent partway through the action.")
}
