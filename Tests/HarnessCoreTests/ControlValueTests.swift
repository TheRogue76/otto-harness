import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

/// A slider or stepper that goes by steps between its limits.
private final class Steps {
    var value: Double
    let size: Double
    let limits: ClosedRange<Double>
    let wraps: Bool
    var steps = 0

    init(_ value: Double, by size: Double, in limits: ClosedRange<Double>, wraps: Bool = false) {
        self.wraps = wraps
        self.value = value
        self.size = size
        self.limits = limits
    }

    func step(_ direction: ValueStepper.Direction) {
        steps += 1
        value += direction == .up ? size : -size
        guard !limits.contains(value) else { return }
        let isAbove = value > limits.upperBound
        value = isAbove == wraps ? limits.lowerBound : limits.upperBound
    }
}

struct ValueStepperTests {
    private func run(_ steps: Steps, to goal: Double) async throws -> Double? {
        try await ValueStepper(goal: goal, deadline: .distantFuture)
            .run(read: { steps.value }, step: { steps.step($0) }, settled: { _ in steps.value })
    }

    @Test func itStepsToTheValueAndNoFurther() async throws {
        let up = Steps(30, by: 5, in: 0...100)
        #expect(try await run(up, to: 60) == 60 && up.steps == 6)
        let down = Steps(0.5, by: 0.1, in: 0...1)
        #expect(SetValue.isClose(try await run(down, to: 0.2) ?? 0, 0.2))
        let there = Steps(7, by: 1, in: 0...9)
        #expect(try await run(there, to: 7) == 7 && there.steps == 0)
    }

    @Test func itStopsAtTheNearestStep() async throws {
        #expect(try await run(Steps(30, by: 10, in: 0...100), to: 43) == 40)
        #expect(try await run(Steps(30, by: 10, in: 0...100), to: 47) == 50)
        #expect(try await run(Steps(30, by: 10, in: 0...100), to: 31) == 30)
        #expect(try await run(Steps(30, by: 10, in: 0...100), to: 12) == 10)
    }

    @Test func itStopsAtALimit() async throws {
        #expect(try await run(Steps(1, by: 1, in: 1...9), to: 400) == 9)
        #expect(try await run(Steps(9, by: 1, in: 1...9), to: 400) == 9)
        #expect(try await run(Steps(5, by: 1, in: 1...9), to: -1e300) == 1)
    }

    @Test func aValueThatWrapsRoundGoesBackToTheNearestItHad() async throws {
        for (from, goal, end) in [(2.0, 99.0, 5.0), (5, 99, 5), (4, -7, 1), (1, 6, 5)] {
            let steps = Steps(from, by: 1, in: 1...5, wraps: true)
            #expect(try await run(steps, to: goal) == end, "\(from) to \(goal)")
        }
    }

    @Test func theDeadlineIsCheckedBeforeEveryStep() async throws {
        let steps = Steps(0, by: 1, in: 0...1000)
        _ = try await ValueStepper(goal: 900, deadline: Date().addingTimeInterval(0.1)).run(read: { steps.value }, step: {
            try await Task.sleep(for: .milliseconds(30))
            steps.step($0)
        }, settled: { _ in steps.value })
        #expect(steps.steps < 12)
    }

    @Test func zeroIsReachedThroughRounding() async throws {
        #expect(SetValue.isClose(1e-17, 0) && !SetValue.isClose(0.001, 0))
        let steps = Steps(0.3, by: 0.1, in: -1...1)
        #expect(SetValue.isClose(try await run(steps, to: 0) ?? 1, 0) && steps.steps == 3)
    }

    @Test func itStopsWhenTheValueCannotBeReadOrTimeIsUp() async throws {
        let steps = Steps(1, by: 1, in: 1...9)
        #expect(try await ValueStepper(goal: 5, deadline: .distantFuture).run(read: { nil }, step: { steps.step($0) }, settled: { _ in nil }) == nil)
        #expect(try await ValueStepper(goal: 5, deadline: .distantPast).run(read: { 1 }, step: { steps.step($0) }, settled: { $0 }) == 1)
        #expect(steps.steps == 0)
    }
}

struct ControlValueTests {
    @Test func aSwitchTakesOnAndOffInAnyOfTheirForms() throws {
        for text in ["on", "ON", "true", "1", " yes "] { #expect(ControlValue.isOn(text) == true) }
        for text in ["off", "false", "0", "No"] { #expect(ControlValue.isOn(text) == false) }
        #expect(ControlValue.isOn("maybe") == nil && ControlValue.isOn("") == nil && ControlValue.isOn("2") == nil)
        #expect(throws: RPCError.self) { try ControlValue.isOn("maybe", for: "switch “Wi-Fi” (k1)") }
    }

    @Test(arguments: ["inf", "-inf", "nan", "infinity", "1e400", "abc", ""])
    func whatIsNotAFiniteNumberIsRefused(text: String) {
        #expect(throws: RPCError.self) { try ControlValue.number(text, for: "slider") }
        #expect(ControlValue.shownNumber(text) == nil)
    }

    @Test func numbersAreReadAsTheyAreWritten() throws {
        #expect(try ControlValue.number(" 0.80", for: "slider") == 0.8)
        #expect(try ControlValue.number("-3", for: "slider") == -3)
        #expect(ControlValue.shownNumber("50%") == 50 && ControlValue.shownNumber("50 %") == 50 && ControlValue.shownNumber(nil) == nil)
    }

    @Test func aPutBackValueIsSaidAndAdvisedAsTheControlShowsIt() {
        let notice = SetValue.reverted(to: "0", role: "AXCheckBox")
        #expect(notice.message == "The element took the value, then held “off” again. `press` or `click` it to change it.")
        #expect(SetValue.reverted(to: "0", role: "AXSlider").message.contains("held “0” again"))
        var result = ActionResult(
            app: AppRef(name: "Fixture", bundleIdentifier: nil, pid: 9), window: nil, element: UINode(ref: "k1", role: "AXCheckBox"),
            performed: "set", via: "AX", notices: [notice]
        )
        ActionEffect.judge(&result, step: .element(.setValue), checked: true, outcome: .refused("0"))
        #expect(result.suggestion == "The app put its own value back. `press` or `click` it to change it.")
    }
}

struct OptionChoiceTests {
    private let sizes = ["Small", "Medium", "Large", "large"]

    @Test func theExactLabelComesFirstThenTheOnlyOneAlike() {
        #expect(OptionChoice.find("Large", in: sizes) == .one(2))
        #expect(OptionChoice.find("large", in: sizes) == .one(3))
        #expect(OptionChoice.find("medium ", in: sizes) == .one(1))
        #expect(OptionChoice.find("LARGE", in: sizes) == .several([2, 3]))
        #expect(OptionChoice.find("Lar", in: sizes) == .none)
        #expect(OptionChoice.find("Small", in: ["Small", "Small"]) == .one(0))
    }

    @Test func aMissingOptionIsAnsweredWithTheOnesThereAre() {
        let few = OptionChoice.missing("Tiny", in: sizes, of: "popup “Size” (k1)")
        #expect(few.message == "popup “Size” (k1) has no option “Tiny”; it has “Small”, “Medium”, “Large”, “large”.")
        #expect(few.code == RPCErrorCode.notFound)
        let many = OptionChoice.missing("x", in: (1...300).map { "Country number \($0)" }, of: "popup")
        #expect(many.message.count < 400 && many.message.hasSuffix(" more."))
        #expect(OptionChoice.missing("x", in: [], of: "popup").message == "popup has no option “x”; it shows no options.")
    }
}

struct OwnResultTests {
    private let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 9)
    private let field = UINode(ref: "k1", role: "AXTextField", label: "Name", frame: Rect(x: 10, y: 10, width: 100, height: 20))

    private func result(_ changes: [UIChange] = [], notices: [Notice] = []) -> ActionResult {
        ActionResult(app: app, window: nil, element: field, performed: "set", via: "AX", changes: changes, notices: notices)
    }

    private func editing(_ changes: [UIChange], outcome: SetValue.Outcome? = .took, notices: [Notice] = []) -> Bool {
        var result = result(changes, notices: notices)
        ActionEffect.noteEditing(&result, outcome: outcome, text: "Ada")
        return result.notices.contains { $0.kind == "editing" }
    }

    @Test func whatIsAsAskedAlreadyIsConfirmed() {
        for step in [ElementAction.focus, .select, .setValue, .scrollTo] {
            var result = result()
            ActionEffect.judge(&result, step: .element(step), checked: true, outcome: .took)
            #expect(result.effect == "confirmed" && result.suggestion == nil)
        }
    }

    @Test func editingIsSaidOnlyWhenNothingElseTookTheValue() {
        var held = field
        held.value = "Ada"
        let own = UIChange(kind: "changed", node: held, before: field)
        let inside = UIChange(kind: "added", node: UINode(ref: "k2", role: "AXStaticText", value: "Ada", frame: Rect(x: 12, y: 12, width: 20, height: 16)))
        let greeting = UIChange(kind: "changed", node: UINode(ref: "k3", role: "AXStaticText", value: "Hello, Ada", frame: Rect(x: 10, y: 60, width: 90, height: 16)))
        #expect(editing([own]))
        #expect(editing([own, inside]))
        #expect(!editing([own, greeting]))
        #expect(!editing([greeting]))
        #expect(!editing([own], notices: [Notice(kind: "changedOutOfView", message: "")]))
        #expect(!editing([own], outcome: .refused("")) && !editing([own], outcome: nil))
    }

    @Test func movingTheFocusIsNotTakingTheValue() {
        var focused = field
        focused.focused = true
        let other = UINode(ref: "k4", role: "AXButton", label: "Save", focused: true)
        let lost = UINode(ref: "k4", role: "AXButton", label: "Save")
        #expect(editing([UIChange(kind: "changed", node: focused, before: field), UIChange(kind: "changed", node: lost, before: other)]))
    }

    @Test func aWindowThatStaysOpenWasOnlyAskedToClose() {
        #expect(ActionEffect.closed("window 7 “Notes”", stillOpen: true) == "asked window 7 “Notes” to close")
        #expect(ActionEffect.closed("window 7 “Notes”", stillOpen: false) == "closed window 7 “Notes”")
    }
}
