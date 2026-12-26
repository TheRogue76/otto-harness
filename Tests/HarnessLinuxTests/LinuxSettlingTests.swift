import Foundation
@testable import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct SettlePaceTests {
    private func pace(firstRead: Int = 60, isKnown: Bool = false, hasShown: Bool = false, isStill: Bool = true) -> SettlePace {
        SettlePace(firstRead: .milliseconds(firstRead), isKnown: isKnown, hasShown: hasShown, isStill: isStill)
    }

    @Test func aWindowThatStillChangesHasNotSettled() {
        #expect(!pace(hasShown: true, isStill: false).hasSettled(at: .seconds(1)))
        #expect(!pace(isKnown: true, isStill: false).hasSettled(at: .seconds(1)))
    }

    @Test func anEffectThatShowedIsReadForAShortWhile() {
        #expect(!pace(hasShown: true).hasSettled(at: .milliseconds(200)))
        #expect(pace(hasShown: true).hasSettled(at: .milliseconds(260)))
        #expect(pace(isKnown: true).hasSettled(at: .milliseconds(260)))
        #expect(!pace(firstRead: 300, hasShown: true).hasSettled(at: .milliseconds(420)))
        #expect(pace(firstRead: 300, hasShown: true).hasSettled(at: .milliseconds(540)))
    }

    @Test func anActionThatShowedNothingIsReadForLonger() {
        #expect(!pace().hasSettled(at: .milliseconds(880)))
        #expect(pace().hasSettled(at: .milliseconds(900)))
    }
}

struct LookingAgainTests {
    private func context(after action: Unsettled?, stopped: Bool = false) -> ActionContext {
        var context = ActionContext(owner: "test", ownerName: "a test") { stopped }
        context.unsettled = action
        return context
    }

    /// How often `find` looked, and what came of it, when the first `failures` looks fail with
    /// `code` and the window shows something else at each reading, or the same with `isStill`.
    private func looks(_ code: Int, failures: Int, isStill: Bool = false, context: ActionContext) async -> (looks: Int, error: Int?) {
        var (looks, readings) = (0, 0)
        do {
            try await LinuxDesktop.lookingAgain(context: context) {
                readings += 1
                return [isStill ? "still" : "\(readings / 3)"]
            } _: {
                looks += 1
                if looks <= failures { throw RPCError(code: code, message: "No.") }
            }
            return (looks, nil)
        } catch {
            return (looks, (error as? RPCError)?.code)
        }
    }

    @Test(arguments: [RPCErrorCode.notFound, RPCErrorCode.ambiguous, RPCErrorCode.disabled, RPCErrorCode.failed])
    func inAWindowThatHadSettledItFailsAtOnce(code: Int) async {
        #expect(await looks(code, failures: 1, context: context(after: nil)) == (1, code))
    }

    @Test func afterAnActionThatShowedNothingItLooksAtEveryChange() async {
        let action = Unsettled(since: .now, hasShown: false)
        #expect(await looks(RPCErrorCode.notFound, failures: 3, context: context(after: action)) == (4, nil))
    }

    @Test func afterOneThatShowedAnEffectItLooksOnceMore() async {
        let action = Unsettled(since: .now, hasShown: true)
        #expect(await looks(RPCErrorCode.notFound, failures: 2, isStill: true, context: context(after: action)) == (3, nil))
        #expect(await looks(RPCErrorCode.notFound, failures: 9, isStill: true, context: context(after: action)) == (3, RPCErrorCode.notFound))
    }

    @Test func whatIsDisabledIsLookedForAtEveryChangeEvenAfterAnEffect() async {
        let action = Unsettled(since: .now, hasShown: true)
        #expect(await looks(RPCErrorCode.disabled, failures: 5, context: context(after: action)) == (6, nil))
    }

    @Test func whatCannotComeIsNotWaitedFor() async {
        let action = Unsettled(since: .now, hasShown: false)
        #expect(await looks(RPCErrorCode.invalidParams, failures: 1, context: context(after: action)) == (1, RPCErrorCode.invalidParams))
    }

    @Test func aStopEndsTheLookingSoon() async throws {
        let stopping = ContinuousClock.now + .milliseconds(200)
        var context = ActionContext(owner: "test", ownerName: "a test") { ContinuousClock.now > stopping }
        context.unsettled = Unsettled(since: .now, hasShown: false)
        let started = ContinuousClock.now
        #expect(await looks(RPCErrorCode.notFound, failures: 99, isStill: true, context: context).error == RPCErrorCode.stoppedByUser)
        #expect(ContinuousClock.now - started < .milliseconds(1500))
    }
}

struct TextArrivesTests {
    /// How often the field was read when it holds `values` one after the other.
    private func reads(_ text: String, before: String?, _ values: [String?]) async -> Int {
        var reads = 0
        await LinuxDesktop.arrives(text, before: before) {
            defer { reads += 1 }
            return values[min(reads, values.count - 1)]
        }
        return reads
    }

    @Test func itWaitsUntilTheFieldHoldsTheText() async {
        #expect(await reads("abc", before: "", ["", "a", "ab", "abc", "abcd"]) == 4)
    }

    @Test func aFieldThatHeldItOrCannotBeReadIsNotWaitedFor() async {
        #expect(await reads("abc", before: "xabcx", ["xabcx"]) == 0)
        #expect(await reads("abc", before: "", [nil]) == 1)
    }

    @Test func aFieldThatStopsChangingIsGivenUp() async {
        let started = ContinuousClock.now
        #expect(await reads("abc", before: "", ["a"]) > 1)
        #expect(ContinuousClock.now - started < .milliseconds(900))
    }
}

struct WindowReadingTests {
    private static let bus = ":1.42"

    private func node(_ label: String, x: CGFloat = 0, value: String? = nil, enabled: Bool? = nil, children: [RawNode] = []) -> RawNode {
        RawNode(
            key: AnyHashable(ATSPIKey(bus: Self.bus, path: "/\(label)")), role: "AXButton", title: label, value: value, enabled: enabled,
            actions: ["AXPress"], frame: CGRect(x: x, y: 0, width: 10, height: 10), children: children
        )
    }

    @Test func theBareWaitSeesWhatMoves() {
        let tree = node("a", children: [node("b")])
        #expect(LinuxDesktop.places(of: tree) == LinuxDesktop.places(of: node("a", children: [node("b")])))
        #expect(LinuxDesktop.places(of: tree) != LinuxDesktop.places(of: node("a", children: [node("b", x: 1)])))
        #expect(LinuxDesktop.places(of: tree).count == 2)
    }

    @Test func aLookDiffersByWindowsAndWhatOpenedOnesShow() {
        let look = LinuxDesktop.Look(shown: [1])
        #expect(look.signature == LinuxDesktop.Look(shown: [1]).signature)
        #expect(look.signature != LinuxDesktop.Look(shown: [1, 2]).signature)
        #expect(look.signature != LinuxDesktop.Look(shown: [1], opened: ["text"]).signature)
    }

    @Test func aControlThatTurnsDisabledIsNoConsequence() {
        func button(_ label: String, enabled: Bool) -> (ref: String, node: UINode) {
            ("b1", UINode(ref: "b1", role: "button", label: label, enabled: enabled))
        }
        #expect(!LinuxDesktop.hasConsequence(before: [button("Send", enabled: true)], after: [button("Send", enabled: false)]))
        #expect(LinuxDesktop.hasConsequence(before: [button("Send", enabled: false)], after: [button("Send", enabled: true)]))
        #expect(LinuxDesktop.hasConsequence(before: [button("Send", enabled: true)], after: [button("Checking", enabled: false)]))
    }

    @Test func onlyWhatShowsItsEffectSoonAnswersEarly() {
        #expect([PointerAction.click, .doubleClick, .scroll, .drag].allSatisfy(LinuxDesktop.answersEarly))
        #expect(![PointerAction.rightClick, .hover, .longPress, .swipe].contains(where: LinuxDesktop.answersEarly))
    }
}

struct AppLookupTests {
    private let programs: [Int32: String] = [10: "/usr/bin/one", 11: "/usr/bin/two", 12: "/usr/bin/two"]

    @Test func aProgramIsFoundByItsPathWhenOnlyOneRunsIt() {
        #expect(AppLookup.pid(running: "/usr/bin/one", among: [10, 11, 12]) { programs[$0] } == 10)
        #expect(AppLookup.pid(running: "/usr/bin/two", among: [10, 11, 12]) { programs[$0] } == nil)
        #expect(AppLookup.pid(running: "/usr/bin/three", among: [10, 11, 12]) { programs[$0] } == nil)
    }

    @Test func aPidNamesItselfAndADeviceNoProcess() async {
        let own = ProcessInfo.processInfo.processIdentifier
        #expect(await AppLookup.pid(of: " \(own) ") == own)
        #expect(await AppLookup.pid(of: "android:emulator-5554") == nil)
        #expect(await AppLookup.pid(of: "") == nil)
    }
}
