import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

/// What a scripted control does otherwise than a plain one.
private struct Habits: OptionSet {
    let rawValue: Int
    /// Its options are listed while it is closed.
    static let listsWhenClosed = Habits(rawValue: 1)
    /// A press of an option while it is closed changes nothing.
    static let ignoresWhenClosed = Habits(rawValue: 2)
    /// A press doesn't open it.
    static let staysClosed = Habits(rawValue: 4)
    /// It doesn't close when asked to.
    static let staysOpen = Habits(rawValue: 8)
    /// A choice leaves it open.
    static let keepsOpenAfterChoice = Habits(rawValue: 16)
    /// The agent is stopped as soon as its options were asked for.
    static let stopsAfterOpening = Habits(rawValue: 32)
    /// Another control's menu is open.
    static let hasOtherMenu = Habits(rawValue: 64)
}

/// A control whose menu opens and closes as a script says.
private final class ScriptedMenu: OptionControl {
    struct State {
        var habits: Habits = []
        var isOpen = false
        var value: String?
        var opens = 0
        var closes = 0
        var pressed: [String] = []
        var isStopped = false
    }

    let state: Mutex<State>
    let options: [ControlOption]
    init(_ options: [ControlOption], value: String? = nil) {
        self.options = options
        state = Mutex(State(value: value))
    }

    convenience init(_ labels: String..., value: String? = nil) {
        self.init(labels.map { ControlOption(label: $0, path: "/" + $0) }, value: value)
    }

    func chosen() async -> String? { state.withLock { $0.value } }
    func isNamed(after label: String) async -> Bool { false }
    func isOtherMenuOpen() async -> Bool { snapshot.habits.contains(.hasOtherMenu) }
    func closedOptions() async -> [ControlOption]? { snapshot.habits.contains(.listsWhenClosed) ? options : nil }
    func openOptions() async -> [ControlOption]? {
        state.withLock { state in
            if state.habits.contains(.stopsAfterOpening), state.isOpen { state.isStopped = true }
            return state.isOpen ? options : nil
        }
    }
    func options(seeking wanted: String, after shown: [ControlOption]) async throws -> [ControlOption] { shown }
    func isOpen() async -> Bool { state.withLock { $0.isOpen } }
    func open() async throws {
        state.withLock {
            $0.opens += 1
            if !$0.habits.contains(.staysClosed) { $0.isOpen = true }
        }
    }
    func close() async {
        state.withLock {
            $0.closes += 1
            if !$0.habits.contains(.staysOpen) { $0.isOpen = false }
        }
    }
    func press(_ option: ControlOption) async throws {
        state.withLock { state in
            state.pressed.append(option.label)
            if !state.isOpen, state.habits.contains(.ignoresWhenClosed) { return }
            if state.value != nil { state.value = option.label }
            if !state.habits.contains(.keepsOpenAfterChoice) { state.isOpen = false }
        }
    }
    func openingAdvice() async -> String { "" }

    /// Everything there is to know about it now.
    var snapshot: State { state.withLock { $0 } }

    func choose(_ wanted: String) async throws -> OptionChooser.Done {
        let base = ContinuousClock.now
        let elapsed = Clock()
        var chooser = OptionChooser(name: "Size")
        chooser.aborted = { self.state.withLock { $0.isStopped } }
        chooser.now = { base + elapsed.time }
        chooser.sleep = { elapsed.pass($0) }
        return try await chooser.choose(wanted, in: self)
    }

    /// Runs a choice that should fail and returns its error.
    func failure(_ wanted: String) async throws -> RPCError {
        do {
            _ = try await choose(wanted)
        } catch let error as RPCError {
            return error
        }
        throw RPCError(code: 0, message: "it didn't fail")
    }
}

/// A clock that moves only when something sleeps on it.
private final class Clock: Sendable {
    private let elapsed = Mutex(Duration.zero)
    var time: Duration { elapsed.withLock { $0 } }
    func pass(_ duration: Duration) { elapsed.withLock { $0 += duration } }
}

struct OptionChooserTests {
    @Test func opensPressesAndReadsBack() async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Small")
        #expect(try await menu.choose("large") == OptionChooser.Done(asked: "Large", outcome: .took))
        #expect(menu.snapshot.pressed == ["Large"] && menu.snapshot.opens == 1 && !menu.snapshot.isOpen && menu.snapshot.closes == 0)
    }

    @Test func leavesWhatIsChosenAlready() async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Large")
        #expect(try await menu.choose(" Large ") == OptionChooser.Done(asked: "Large", outcome: .took, wasSo: true))
        #expect(menu.snapshot.opens == 0)
        #expect(try await menu.choose("large").wasSo)
        #expect(menu.snapshot.pressed.isEmpty && !menu.snapshot.isOpen)
    }

    @Test func choosesFromAClosedListWithoutOpeningIt() async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Small")
        menu.state.withLock { $0.habits.formUnion(.listsWhenClosed) }
        #expect(try await menu.choose("Large").outcome == .took)
        #expect(menu.snapshot.opens == 0)
        #expect(try await menu.failure("Tiny").code == RPCErrorCode.notFound)
        #expect(menu.snapshot.opens == 0)
    }

    @Test func opensAListThatIgnoresAChoiceWhileItIsClosed() async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Small")
        menu.state.withLock { $0.habits = [.listsWhenClosed, .ignoresWhenClosed] }
        #expect(try await menu.choose("Large").outcome == .took)
        #expect(menu.snapshot.pressed == ["Large", "Large"] && menu.snapshot.opens == 1 && !menu.snapshot.isOpen)
    }

    @Test func aMissingAmbiguousOrDisabledOptionClosesTheMenu() async throws {
        let options = ["Small", "SMALL", "Large"].map { ControlOption(label: $0, isEnabled: $0 != "Large", path: "/" + $0) }
        let menu = ScriptedMenu(options, value: "")
        for (wanted, code) in [("Tiny", RPCErrorCode.notFound), ("small", RPCErrorCode.ambiguous), ("Large", RPCErrorCode.disabled)] {
            let error = try await menu.failure(wanted)
            #expect(error.code == code && !error.message.contains("still open"))
            #expect(!menu.snapshot.isOpen)
        }
        #expect(menu.snapshot.pressed.isEmpty && menu.snapshot.closes == 3)
        #expect(try await menu.failure("Tiny").message.contains("“Small”, “SMALL”, “Large”"))
    }

    @Test func aMenuThatCannotBeClosedIsSaidToBeOpen() async throws {
        let menu = ScriptedMenu("Small", value: "")
        menu.state.withLock { $0.habits.formUnion(.staysOpen) }
        let error = try await menu.failure("Tiny")
        #expect(error.code == RPCErrorCode.notFound && error.message.contains("no option “Tiny”") && error.message.contains("still open"))
    }

    @Test func aMenuAChoiceLeavesOpenIsClosed() async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Small")
        menu.state.withLock { $0.habits.formUnion(.keepsOpenAfterChoice) }
        #expect(try await menu.choose("Large").outcome == .took)
        #expect(menu.snapshot.closes == 1 && !menu.snapshot.isOpen)
        menu.state.withLock { $0.habits.formUnion(.staysOpen) }
        let error = try await menu.failure("Small")
        #expect(error.message.contains("“Small” was pressed") && error.message.contains("still open"))
    }

    @Test func aControlThatShowsNothingIsPressedTwice() async throws {
        let menu = ScriptedMenu("Small", value: "")
        menu.state.withLock { $0.habits.formUnion(.staysClosed) }
        #expect(try await menu.failure("Small").message == "Size showed no options to choose from.")
        #expect(menu.snapshot.opens == 2)
    }

    @Test(arguments: [false, true])
    func anotherControlsOpenMenuIsLeftAlone(listed: Bool) async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Small")
        menu.state.withLock { $0.habits = listed ? [.hasOtherMenu, .listsWhenClosed] : .hasOtherMenu }
        #expect(try await menu.failure("Large").message.contains("Another menu is open"))
        #expect(menu.snapshot.opens == 0 && menu.snapshot.closes == 0 && menu.snapshot.pressed.isEmpty)
    }

    @Test func aStopOrAMenuLeftOpenIsPassedOn() async throws {
        let menu = ScriptedMenu("Small", value: "")
        #expect(try await !OptionChooser.isFinal(menu.failure("Tiny")))
        menu.state.withLock { $0.habits = .staysOpen }
        #expect(try await OptionChooser.isFinal(menu.failure("Tiny")))
        #expect(OptionChooser.isFinal(LinuxDesktop.stoppedPartway))
    }

    @Test func aNameShowsAChoiceWhenItCameToHoldIt() {
        #expect(OptionChooser.showsChoice("Date", before: "Sort", now: "Date") && OptionChooser.showsChoice("Date", before: "Sort", now: "Sort: Date"))
        #expect(!OptionChooser.showsChoice("Date", before: "Update", now: "Update") && !OptionChooser.showsChoice("Date", before: "Sort", now: "Dates"))
        #expect(!OptionChooser.showsChoice("Date", before: "Sort by Date", now: "Sort by Date") && !OptionChooser.showsChoice("Date", before: nil, now: nil))
    }

    @Test func aStopClosesTheMenuItOpenedAndPressesNothing() async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Small")
        menu.state.withLock { $0.habits.formUnion(.stopsAfterOpening) }
        #expect(try await menu.failure("Large").code == RPCErrorCode.stoppedByUser)
        #expect(menu.snapshot.pressed.isEmpty && menu.snapshot.closes == 1 && !menu.snapshot.isOpen)
    }

    @Test func aStopBeforeItBeginsOpensNothing() async throws {
        let menu = ScriptedMenu("Small", "Large", value: "Small")
        menu.state.withLock { $0.isStopped = true }
        #expect(try await menu.failure("Large").code == RPCErrorCode.stoppedByUser)
        #expect(menu.snapshot.opens == 0)
    }

    @Test func aControlWithoutAValueLeavesTheOutcomeOpen() async throws {
        let menu = ScriptedMenu("Copy", "Paste")
        #expect(try await menu.choose("Copy") == OptionChooser.Done(asked: "Copy", outcome: nil))
    }
}
