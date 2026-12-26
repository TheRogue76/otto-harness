import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

/// An element whose value changes at set times, on a clock that moves only as the check sleeps.
private final class ScriptedElement: Sendable {
    private let base = ContinuousClock.now
    private let elapsed = Mutex(Duration.zero)
    private let reads = Mutex(0)
    private let values: [(at: Int, value: String?)]

    /// `values` are what it holds from each time on, in milliseconds after the set.
    init(_ values: [(at: Int, value: String?)]) {
        self.values = values
    }

    var milliseconds: Int { elapsed.withLock { Int($0 / .milliseconds(1)) } }
    var readCount: Int { reads.withLock { $0 } }

    func outcome(asked: String, sent: String? = nil, before: String?) async -> SetValue.Outcome {
        var check = ValueCheck(asked: asked, sent: sent, before: before)
        check.now = { self.base + self.elapsed.withLock { $0 } }
        check.sleep = { step in self.elapsed.withLock { $0 += step } }
        return await check.watch {
            self.reads.withLock { $0 += 1 }
            return self.values.last { $0.at <= self.milliseconds }?.value
        }
    }
}

struct ValueCheckTests {
    @Test func aValueThatTookAtOnceIsReadOnce() async {
        let element = ScriptedElement([(0, "Ada")])
        #expect(await element.outcome(asked: "Ada", before: "") == .took)
        #expect(element.readCount == 1 && element.milliseconds == 0)
    }

    @Test func aValueThatTakesAFewReadsIsWaitedFor() async {
        let element = ScriptedElement([(0, ""), (35, "Ada")])
        #expect(await element.outcome(asked: "Ada", before: "") == .took)
        #expect(element.milliseconds == 40 && element.readCount == 5)
    }

    @Test func aValueThatStaysIsRefusedAfterASecond() async {
        let element = ScriptedElement([(0, "7")])
        #expect(await element.outcome(asked: "9", before: "7") == .refused("7"))
        #expect(element.milliseconds >= 1000 && element.milliseconds <= 1040)
        #expect(element.readCount == 41)
    }

    @Test func aValueThatBecomesSomethingElseIsGivenAMoment() async {
        let element = ScriptedElement([(0, ""), (20, "123-45")])
        #expect(await element.outcome(asked: "12345", before: "") == .reformatted("123-45"))
        #expect(element.milliseconds == 120)
    }

    @Test func aValueThatPassesThroughSomethingElseStillTakes() async {
        let element = ScriptedElement([(0, "old"), (10, ""), (60, "new")])
        #expect(await element.outcome(asked: "new", before: "old") == .took)
        #expect(element.milliseconds == 60)
    }

    @Test func aValueThatCannotBeReadSaysNothing() async {
        let element = ScriptedElement([(0, nil)])
        #expect(await element.outcome(asked: "Ada", before: nil) == .unread)
        #expect(element.readCount == 1)
    }

    @Test func aSwitchIsJudgedByItsState() async {
        #expect(await ScriptedElement([(0, "0"), (30, "1")]).outcome(asked: "1", before: "0") == .took)
        #expect(await ScriptedElement([(0, "0")]).outcome(asked: "0", before: "0") == .took)
        #expect(await ScriptedElement([(0, "0")]).outcome(asked: "1", before: "0") == .refused("0"))
    }

    @Test func aNumberKeptWithinLimitsIsAChangeKnownAtOnce() async {
        let element = ScriptedElement([(0, "0.5"), (20, "1")])
        let outcome = await element.outcome(asked: "5", sent: "1", before: "0.5")
        #expect(outcome == .changed("1"))
        #expect(element.milliseconds == 20)
        let result = judged(outcome)
        #expect(result.effect == "unverifiable" && result.suggestion != nil)
        #expect(result.performed == "set Volume to “5”; it now holds “1”")
    }

    @Test func aNumberSetPastTheLimitItIsAtIsRefusedAfterASecond() async {
        let element = ScriptedElement([(0, "1")])
        #expect(await element.outcome(asked: "5", sent: "1", before: "1") == .refused("1"))
        #expect(element.milliseconds >= 1000)
    }

    @Test func aValueTheAppPutBackIsNoChangeUnlessSomethingElseChanged() {
        #expect(judged(.refused("mine"), reverted: true).effect == "noChange")
        #expect(judged(.refused("mine"), reverted: true, changed: "b1").effect == "noChange")
        #expect(judged(.refused(""), reverted: true, changed: "b2").effect == "unverifiable")
        let notices = judged(.refused("mine"), reverted: true).notices
        #expect(notices.map(\.kind) == ["valueReverted"] && notices[0].message.contains("“mine”"))
    }

    private func judged(_ outcome: SetValue.Outcome, reverted: Bool = false, changed: String? = nil) -> ActionResult {
        var result = ActionResult(
            app: AppRef(name: "fixture", bundleIdentifier: nil, pid: 7), window: nil, element: UINode(ref: "b1", role: "AXSlider"),
            performed: SetValue.performed(name: "Volume", value: "5", isSecure: false, outcome: outcome), via: "at-spi"
        )
        if reverted, case .refused(let held) = outcome { result.notices.append(SetValue.reverted(to: held, role: "AXTextField")) }
        if let changed { result.changes = [UIChange(kind: "added", node: UINode(ref: changed, role: "AXStaticText"))] }
        LinuxDesktop.judge(&result, step: .element(.setValue), compared: true, outcome: outcome)
        return result
    }

    @Test func valuesAreReadInTheFormNodesShow() {
        #expect(ATSPITree.checkedValue(ATSPIStates(bits: 1 << ATSPIState.checked.rawValue)) == "1")
        #expect(ATSPITree.checkedValue(ATSPIStates(bits: 1 << ATSPIState.pressed.rawValue)) == "1")
        #expect(ATSPITree.checkedValue(ATSPIStates(bits: 0)) == "0")
        #expect(ATSPITree.checkedValue(ATSPIStates(bits: 1 << ATSPIState.indeterminate.rawValue)) == "2")
        let selected = ATSPIStates(bits: 1 << ATSPIState.selected.rawValue)
        #expect(ATSPITree.checkedValue(selected, role: ATSPIRoles.tab) == "1" && ATSPITree.checkedValue(selected) == "0")
        #expect(ATSPITree.shownNumber(0.8, text: "0.80") == "0.80" && ATSPITree.shownNumber(4, text: "four") == "4")
        #expect(ATSPITree.shownNumber(4, text: nil) == "4" && ATSPITree.shownNumber(50, text: "50%") == "50")
    }

    @Test(arguments: [
        (0, "0"), (-0.0, "0"), (0.5, "0.5"), (0.800000011920929, "0.8"), (0.1, "0.1"), (3, "3"), (-3, "-3"), (1e15, "1000000000000000"), (1e300, "1e+300"), (.infinity, "inf"),
        (-.infinity, "-inf"), (.nan, "nan"), (.greatestFiniteMagnitude, "1.7976931348623157e+308"),
    ] as [(Double, String)])
    func anyNumberAnAppReportsCanBeShown(number: Double, shown: String) {
        #expect(ATSPITree.decimal(number) == shown)
    }

    @Test func aNumberIsKeptWithinTheLimitsThatAreNumbers() {
        #expect(LinuxDesktop.Element.kept(5, from: 0, to: 1) == 1 && LinuxDesktop.Element.kept(-5, from: 0, to: 1) == 0)
        #expect(LinuxDesktop.Element.kept(5, from: nil, to: nil) == 5)
        #expect(LinuxDesktop.Element.kept(5, from: .nan, to: .nan) == 5)
        #expect(LinuxDesktop.Element.kept(5, from: -.infinity, to: .infinity) == 5)
        #expect(LinuxDesktop.Element.kept(5, from: 0, to: 0) == 5)
    }
}
