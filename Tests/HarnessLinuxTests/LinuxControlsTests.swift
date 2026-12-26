#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

/// A control held in memory, on a clock that moves only as the setter sleeps.
private final class ScriptedControl: Sendable {
    let value: Mutex<Double>
    let presses = Mutex(0)
    let stopped = Mutex(false)
    private let elapsed = Mutex(Duration.zero)
    private let base = ContinuousClock.now

    init(_ value: Double) {
        self.value = Mutex(value)
    }

    var held: String { ATSPITree.decimal(value.withLock { $0 }) }
    var pressCount: Int { presses.withLock { $0 } }

    var setter: ControlSetter {
        var setter = ControlSetter(name: "Level")
        setter.aborted = { self.stopped.withLock { $0 } }
        setter.now = { self.base + self.elapsed.withLock { $0 } }
        setter.sleep = { step in self.elapsed.withLock { $0 += step } }
        return setter
    }

    /// Moves by `size` in a direction, within 0 and 10.
    func step(_ direction: ValueStepper.Direction, size: Double) {
        presses.withLock { $0 += 1 }
        value.withLock { $0 = min(max($0 + (direction == .up ? size : -size), 0), 10) }
    }

    func failure(_ body: () async throws -> ControlSetter.Done) async -> RPCError? {
        do {
            _ = try await body()
            return nil
        } catch {
            return error as? RPCError
        }
    }
}

struct LinuxControlsTests {
    @Test func aSwitchIsPressedOnlyWhenItIsNotAsAsked() async throws {
        let control = ScriptedControl(0)
        let press = { control.presses.withLock { $0 += 1 }; control.value.withLock { $0 = 1 - $0 } }
        let on = try await control.setter.setSwitch("on", isRadio: false, held: { control.held }, press: press)
        #expect(on == ControlSetter.Done(asked: "1", outcome: .took) && control.pressCount == 1)
        let again = try await control.setter.setSwitch("true", isRadio: false, held: { control.held }, press: press)
        #expect(again.wasSo && again.outcome == .took && control.pressCount == 1)
    }

    @Test func aThirdStateTakesTwoPressesAtMost() async throws {
        let control = ScriptedControl(0)
        let press = { control.presses.withLock { $0 += 1 }; control.value.withLock { $0 = ($0 + 1).truncatingRemainder(dividingBy: 3) } }
        #expect(try await control.setter.setSwitch("on", isRadio: false, held: { control.held }, press: press).outcome == .took)
        #expect(try await control.setter.setSwitch("off", isRadio: false, held: { control.held }, press: press).outcome == .took)
        #expect(control.pressCount == 3)
        let stuck = ScriptedControl(0)
        let turn = { stuck.presses.withLock { $0 += 1 }; stuck.value.withLock { $0 = $0 == 2 ? 3 : 2 } }
        #expect(try await stuck.setter.setSwitch("on", isRadio: false, held: { stuck.held }, press: turn).outcome == .changed("3"))
        #expect(stuck.pressCount == 2)
    }

    @Test func aSwitchTakesOnlyOnOrOffAndARadioButtonStaysOn() async {
        let control = ScriptedControl(1)
        let maybe = await control.failure { try await control.setter.setSwitch("maybe", isRadio: false, held: { control.held }, press: {}) }
        #expect(maybe?.code == RPCErrorCode.invalidParams)
        let off = await control.failure { try await control.setter.setSwitch("off", isRadio: true, held: { control.held }, press: { Issue.record("pressed") }) }
        #expect(off?.message == ControlValue.radioStaysOn("Level").message)
    }

    @Test func aSwitchThatDoesNotSayItsStateIsNotPressed() async {
        let control = ScriptedControl(0)
        let error = await control.failure { try await control.setter.setSwitch("on", isRadio: false, held: { nil }, press: { Issue.record("pressed") }) }
        #expect(error?.message.contains("doesn't say whether it is on") == true)
    }

    @Test func aNumberIsSetWhereThatTakes() async throws {
        let control = ScriptedControl(3)
        let set: (Double) async throws -> Double = { number in
            let kept = min(number, 10)
            control.value.withLock { $0 = kept }
            return kept
        }
        let done = try await control.setter.setNumber("8", held: { control.held }, set: set, step: { _ in Issue.record("stepped") })
        #expect(done.outcome == .took && done.sent == nil)
        let past = try await control.setter.setNumber("50", held: { control.held }, set: set, step: { _ in Issue.record("stepped") })
        #expect(past.outcome == .changed("10") && past.sent == "10")
        let still = try await control.setter.setNumber("50", held: { control.held }, set: set, step: { _ in Issue.record("stepped") })
        #expect(still.outcome == .refused("10"))
    }

    @Test func aNumberThatIsIgnoredIsSteppedTo() async throws {
        let control = ScriptedControl(3)
        let done = try await control.setter.setNumber("8", held: { control.held }, set: { $0 }, step: { control.step($0, size: 1) })
        #expect(done.outcome == .took && control.held == "8" && control.pressCount == 5)
        let between = try await control.setter.setNumber("2.4", held: { control.held }, set: nil, step: { control.step($0, size: 1) })
        #expect(between.outcome == .changed("2") && control.held == "2")
    }

    @Test func aNumberThatCannotBeSetOrSteppedIsRefused() async {
        let control = ScriptedControl(3)
        let error = await control.failure { try await control.setter.setNumber("8", held: { control.held }, set: nil, step: nil) }
        #expect(error?.message.contains("can't be set or stepped") == true)
        let ignored = try? await control.setter.setNumber("8", held: { control.held }, set: { $0 }, step: nil)
        #expect(ignored?.outcome == .refused("3"))
        let loud = await control.failure { try await control.setter.setNumber("loud", held: { control.held }, set: { $0 }, step: nil) }
        #expect(loud?.code == RPCErrorCode.invalidParams)
    }

    @Test func aStopEndsTheStepping() async {
        let control = ScriptedControl(0)
        let error = await control.failure {
            try await control.setter.setNumber("9", held: { control.held }, set: nil) { direction in
                control.step(direction, size: 1)
                if control.pressCount == 3 { control.stopped.withLock { $0 = true } }
            }
        }
        #expect(error?.code == RPCErrorCode.stoppedByUser && control.pressCount == 3)
    }

    @Test func aStopBeforeASwitchPressesNothing() async {
        let control = ScriptedControl(0)
        control.stopped.withLock { $0 = true }
        let error = await control.failure { try await control.setter.setSwitch("on", isRadio: false, held: { control.held }, press: { Issue.record("pressed") }) }
        #expect(error?.code == RPCErrorCode.stoppedByUser)
    }

    private func node(_ path: String, role: String, frame: CGRect, _ children: [RawNode] = []) -> RawNode {
        RawNode(key: AnyHashable(path), role: role, frame: frame, children: children)
    }

    @Test func anElementIsInViewWhenItsScrollAreaShowsIt() {
        let window = CGRect(x: 0, y: 0, width: 400, height: 300)
        let rows = [
            node("near", role: "AXRow", frame: CGRect(x: 10, y: 20, width: 100, height: 20)),
            node("below", role: "AXRow", frame: CGRect(x: 10, y: 120, width: 100, height: 20)),
            node("cut", role: "AXRow", frame: CGRect(x: 10, y: 92, width: 100, height: 20)),
        ]
        let list = node("list", role: "AXScrollArea", frame: CGRect(x: 0, y: 0, width: 200, height: 100), rows)
        let away = node("away", role: "AXButton", frame: CGRect(x: 10, y: 500, width: 50, height: 20))
        let tree = node("window", role: "AXWindow", frame: window, [list, away])
        #expect(LinuxDesktop.isInView("near", in: tree, clip: window))
        for key in ["below", "cut", "away", "missing"] { #expect(!LinuxDesktop.isInView(AnyHashable(key), in: tree, clip: window)) }
    }

    @Test func onlyAControlThatOpensSomethingHasOptions() {
        func item(_ states: ATSPIState...) -> ATSPIItem {
            ATSPIItem(
                path: "/a", parent: "/", index: 0, childCount: 0, interfaces: [], name: "", role: 43, description: "",
                states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue })
            )
        }
        func opens(_ role: String, _ item: ATSPIItem, actions: [String] = ["AXPress"]) -> Bool {
            LinuxDesktop.opens(RawNode(role: role, actions: actions), item: item, in: [item])
        }
        #expect(opens("AXPopUpButton", item()) && opens("AXComboBox", item()) && opens("AXMenuButton", item()))
        #expect(opens("AXButton", item(.hasPopup)) && opens("AXButton", item(.expandable)))
        #expect(!opens("AXButton", item()) && !opens("AXStaticText", item(.hasPopup), actions: []))
    }

    @Test func aPressNeverGoesToSomethingInsideWithANameOfItsOwn() {
        func node(_ role: String, _ title: String?, subrole: String? = nil, actions: [String] = [], _ children: [RawNode] = []) -> RawNode {
            RawNode(role: role, subrole: subrole, title: title, actions: actions, children: children)
        }
        let close = node("AXButton", "Close", actions: ["AXPress"])
        #expect(LinuxDesktop.standIn(for: node("AXRadioButton", "Lists page", [close])) == nil)
        let toggle = node("AXCheckBox", "Small", subrole: "AXToggle", actions: ["AXPress"])
        #expect(LinuxDesktop.standIn(for: node("AXPopUpButton", "Size", [node("AXGroup", nil, [toggle])]))?.title == "Small")
        let plain = node("AXButton", nil, actions: ["AXPress"])
        #expect(LinuxDesktop.standIn(for: node("AXRow", "Report", [plain]))?.role == "AXButton")
        #expect(LinuxDesktop.standIn(for: node("AXRow", "Report", [plain, close])) == nil)
        #expect(ATSPIRoles.actionIndex("AXPress", in: ["doDefault", "showContextMenu"]) == 0)
    }
}
