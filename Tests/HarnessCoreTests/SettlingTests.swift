import Foundation
@testable import HarnessCore
import HarnessProtocol
import Synchronization
import Testing

private struct OpenGate: PairingGate {
    func isPaired(_ caller: CallerIdentity) async -> Bool { true }
    func requestApproval(for caller: CallerIdentity) async -> Bool { true }
}

private let fixture = AppRef(name: "Fixture", bundleIdentifier: "com.example.fixture", pid: 41)
private let notes = AppRef(name: "Notes", bundleIdentifier: "com.example.notes", pid: 42)

private func context(_ agent: String, _ connection: ConnectionState = ConnectionState()) -> RequestContext {
    RequestContext(caller: CallerIdentity(displayName: agent, key: agent, chain: []), connection: connection, request: 1)
}

/// The instance key requests from `context` have.
private func key(_ agent: String) -> String { context(agent).caller.instanceKey }

private func request<M: RPCMethod>(_ method: M.Type, _ params: M.Params) throws -> RPCRequest {
    RPCRequest(id: 1, method: M.name, params: try JSONValue(encoding: params))
}

private func look(_ app: String, window: UInt32? = nil) throws -> RPCRequest {
    try request(SnapshotMethod.self, .init(target: Target(app: app, window: window)))
}

private func press(_ app: String, window: UInt32? = nil) throws -> RPCRequest {
    try request(ActMethod.self, .init(target: Target(app: app, window: window), element: ElementSelector(ref: "k1"), action: .press))
}

private let unhandled = RPCError(code: RPCErrorCode.internalError, message: "These tests handle no request.")

/// A router that knows the methods the tests ask about, over `windows`.
private func router(_ windows: SettlingWindows) -> Router {
    let router = Router(gate: OpenGate(), settling: windows) { ["Fixture": 41, "Notes": 42][$0] }
    router.register(SnapshotMethod.self) { _, _ in throw unhandled }
    router.register(ScreenshotMethod.self) { _, _ in throw unhandled }
    router.register(WindowsMethod.self) { _, _ in throw unhandled }
    router.register(ClipboardMethod.self) { _, _ in throw unhandled }
    router.register(WaitMethod.self) { _, _ in throw unhandled }
    router.register(ActMethod.self) { _, _ in throw unhandled }
    router.register(DoctorMethod.self) { _, _ in throw unhandled }
    return router
}

/// A wait of `owner`'s in `app` that ends `milliseconds` after it starts, or as soon as it is cut.
private func settling(
    _ owner: String, _ app: AppRef, window: UInt32?, in windows: SettlingWindows, milliseconds: Int = 200, real: Bool = false
) -> SettlingWait {
    let wait = SettlingWait(owner: key(owner), in: windows)
    wait.begin(in: app, window: window, usingRealInput: real)
    Task {
        await wait.sleep(for: .milliseconds(milliseconds))
        wait.markSettled()
        wait.finish()
    }
    return wait
}

@Suite struct SettlingTests {
    @Test func aReadWaitsForTheWindowWhoeverActedInItAndOnAnyConnection() async throws {
        for (agent, query, window) in [("a", "Fixture", nil), ("b", "Fixture", 7), ("a", "41", nil)] as [(String, String, UInt32?)] {
            let windows = SettlingWindows()
            let wait = settling("a", fixture, window: 7, in: windows)
            let unsettled = await router(windows).makeWay(for: try look(query, window: window), context: context(agent))
            #expect(wait.isFinished && wait.isHurried && !wait.isCut)
            #expect(unsettled == nil)
        }
    }

    @Test func aReadOfWhatNothingActedOnDoesNotWait() async throws {
        let windows = SettlingWindows()
        let wait = settling("a", fixture, window: 7, in: windows, milliseconds: 5_000)
        let started = ContinuousClock.now
        for read in [try look("Notes"), try look("Fixture", window: 8), RPCRequest(id: 1, method: DoctorMethod.name, params: nil)] {
            _ = await router(windows).makeWay(for: read, context: context("a"))
        }
        #expect(ContinuousClock.now - started < .seconds(3))
        #expect(!wait.isFinished && !wait.isHurried)
        wait.cut()
    }

    @Test func aWindowTheActionOpenedIsWaitedForToo() async throws {
        let windows = SettlingWindows()
        let wait = settling("a", fixture, window: 7, in: windows)
        wait.spread(to: [8])
        _ = await router(windows).makeWay(for: try look("Fixture", window: 8), context: context("a"))
        #expect(wait.isFinished)
    }

    @Test func aPictureDoesNotHurryTheWait() async throws {
        let windows = SettlingWindows()
        let wait = settling("a", fixture, window: 7, in: windows)
        let picture = try request(ScreenshotMethod.self, .init(target: Target(app: "Fixture")))
        _ = await router(windows).makeWay(for: picture, context: context("a"))
        #expect(wait.isFinished && !wait.isHurried)
    }

    @Test func aReadThatNamesNoAppWaitsForTheAgentsOwn() async throws {
        let windows = SettlingWindows()
        let own = settling("a", fixture, window: 7, in: windows)
        let other = settling("b", notes, window: 9, in: windows, milliseconds: 5_000)
        _ = await router(windows).makeWay(for: try request(ClipboardMethod.self, .init()), context: context("a"))
        #expect(own.isFinished && !other.isFinished && !other.isHurried)
        other.cut()
    }

    @Test func anActionEndsTheSameAgentsWaitThereAndNoOther() async throws {
        let windows = SettlingWindows()
        let own = settling("a", fixture, window: 7, in: windows, milliseconds: 5_000)
        let elsewhere = settling("a", notes, window: 9, in: windows, milliseconds: 5_000)
        let others = settling("b", fixture, window: 7, in: windows, milliseconds: 5_000)
        let unsettled = await router(windows).makeWay(for: try press("Fixture"), context: context("a"))
        #expect(own.isCut && own.isFinished && !own.isCutForRealInput)
        #expect(unsettled?.hasShown == false)
        #expect(!elsewhere.isCut && !others.isCut)
        elsewhere.cut()
        others.cut()
    }

    @Test func realInputEndsTheAgentsRealInputInAnyApp() async throws {
        let windows = SettlingWindows()
        let real = settling("a", notes, window: 9, in: windows, milliseconds: 5_000, real: true)
        let quiet = settling("a", notes, window: 10, in: windows, milliseconds: 5_000)
        let typing = try request(ActMethod.self, .init(target: Target(app: "Fixture"), element: nil, action: .type, value: "x", real: true))
        let unsettled = await router(windows).makeWay(for: typing, context: context("a"))
        #expect(real.isCutForRealInput && real.isFinished && !quiet.isCut)
        #expect(unsettled == nil)
        quiet.cut()
    }

    @Test func onlyAWaitCutBeforeItsWindowSettledLeavesItUnsettled() async throws {
        let windows = SettlingWindows()
        let wait = SettlingWait(owner: key("a"), in: windows)
        wait.begin(in: fixture, window: 7)
        wait.markShown()
        wait.markSettled()
        Task {
            await wait.sleep(for: .seconds(5))
            wait.finish()
        }
        let unsettled = await router(windows).makeWay(for: try press("Fixture"), context: context("a"))
        #expect(wait.isCut && unsettled?.hasSettled == true)
    }

    @Test func whatEndedWithNothingToSeeMayStillShow() async throws {
        let windows = SettlingWindows()
        for hasShown in [false, true] {
            let wait = SettlingWait(owner: key("a"), in: windows)
            wait.begin(in: hasShown ? notes : fixture, window: 7)
            if hasShown { wait.markShown() }
            wait.markSettled()
            wait.finish()
        }
        let router = router(windows)
        #expect(await router.makeWay(for: try press("Fixture"), context: context("a"))?.hasShown == false)
        let shown = await router.makeWay(for: try press("Notes"), context: context("a"))
        #expect(shown?.hasShown == true && shown?.hasSettled == true)
        #expect(await router.makeWay(for: try press("Fixture"), context: context("b")) == nil)
        #expect(await router.makeWay(for: try look("Fixture"), context: context("a")) == nil)
    }

    @Test func readsGoOnceTheResultIsKnownAndRealInputOnceEverythingIsGivenBack() async throws {
        let windows = SettlingWindows()
        let wait = SettlingWait(owner: key("a"), in: windows)
        wait.begin(in: fixture, window: 7, usingRealInput: true)
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            wait.conclude()
            try? await Task.sleep(for: .seconds(1))
            wait.finish()
        }
        let router = router(windows)
        _ = await router.makeWay(for: try look("Fixture"), context: context("b"))
        #expect(wait.isConcluded && !wait.isFinished)
        _ = await router.makeWay(for: try press("Fixture"), context: context("a"))
        #expect(!wait.isFinished)
        let typing = try request(ActMethod.self, .init(target: Target(app: "Fixture"), element: nil, action: .type, value: "x", real: true))
        _ = await router.makeWay(for: typing, context: context("a"))
        #expect(wait.isFinished)
    }

    @Test func endingEveryWaitGivesUpAfterItsPatience() async {
        let windows = SettlingWindows()
        let quick = settling("a", fixture, window: 7, in: windows, milliseconds: 20_000)
        let stuck = SettlingWait(owner: key("a"), in: windows)
        stuck.begin(in: notes, window: 9)
        let started = ContinuousClock.now
        await windows.endAll(within: .milliseconds(300))
        #expect(quick.isFinished && stuck.isCut && !stuck.isFinished)
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test func anAppNamedAsBeforeIsNotLookedUpAgain() async throws {
        let windows = SettlingWindows()
        let lookups = Mutex(0)
        let router = Router(gate: OpenGate(), settling: windows) { _ in
            lookups.withLock { $0 += 1 }
            return getpid()
        }
        router.register(ActMethod.self) { _, _ in throw unhandled }
        let gone = SettlingWait(owner: key("a"), query: "Fix", in: windows)
        gone.begin(in: AppRef(name: "Fixture", bundleIdentifier: nil, pid: 99_999_999), window: 3)
        gone.finish()
        #expect(await router.makeWay(for: try press("Fix"), context: context("a")) == nil)
        #expect(lookups.withLock { $0 } == 1)
        let wait = SettlingWait(owner: key("a"), query: "Fix", in: windows)
        wait.begin(in: AppRef(name: "Fixture", bundleIdentifier: nil, pid: getpid()), window: 7)
        wait.finish()
        #expect(await router.makeWay(for: try press("Fix"), context: context("a")) != nil)
        #expect(lookups.withLock { $0 } == 1)
        #expect(await router.makeWay(for: try press("fixture"), context: context("a")) != nil)
        #expect(lookups.withLock { $0 } == 2)
    }

    @Test func aWaitThatWasCutIsForgottenAfterAWhileToo() async throws {
        let windows = SettlingWindows()
        let wait = SettlingWait(owner: key("a"), in: windows)
        wait.begin(in: fixture, window: 7)
        wait.cut()
        wait.finish()
        #expect(windows.ended.count == 1)
        try await Task.sleep(for: Unsettled.limit + .milliseconds(100))
        #expect(windows.ended.isEmpty)
    }

    @Test func theConnectionsOwnWaitCountsBeforeItSaysWhereItIs() async throws {
        let windows = SettlingWindows()
        let connection = ConnectionState()
        let wait = SettlingWait(owner: key("a"), in: windows)
        connection.adopt(wait)
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            wait.finish()
        }
        _ = await router(windows).makeWay(for: try look("Notes"), context: context("a", connection))
        #expect(wait.isFinished && wait.isHurried)
    }

    @Test func aWaitForNothingInParticularIsNotHurried() throws {
        let router = router(SettlingWindows())
        let bare = try request(WaitMethod.self, .init(target: Target(app: "Fixture"), element: ElementSelector()))
        let named = try request(WaitMethod.self, .init(target: Target(app: "Fixture"), element: ElementSelector(text: "Done")))
        #expect(router.timing(of: bare) == .waitsForPixels)
        #expect(router.timing(of: named) == .waits)
        #expect(router.timing(of: RPCRequest(id: 1, method: "no.such.method", params: nil)) == .apart)
    }

    @Test func anActionWithNoReplyOfItsOwnIsWaitedForAfterItsAnswer() async throws {
        let done = Mutex(false)
        SettlingWait.start(owner: "launcher-\(UUID())", app: notes, window: nil) { wait in
            await wait.sleep(for: .milliseconds(150))
            done.withLock { $0 = true }
        }
        _ = await router(.shared).makeWay(for: try look("Notes", window: 3), context: context("b"))
        #expect(done.withLock { $0 })
    }
}

@Suite struct StillnessTests {
    /// Gives `readings` one after another, the last one again and again.
    private func reached(_ readings: [Int?], least: Duration = .zero, limit: Duration = .seconds(2)) async -> (Bool, Int) {
        var taken = 0
        let isStill = await Stillness.reached(every: .milliseconds(5), least: least, limit: limit) {
            defer { taken += 1 }
            return readings[min(taken, readings.count - 1)]
        }
        return (isStill, taken)
    }

    @Test func twoEqualReadsAreStill() async {
        #expect(await reached([1]) == (true, 2))
        #expect(await reached([1, 2, 3, 3]) == (true, 4))
        #expect(await reached([nil, nil, 4, 4]) == (true, 4))
    }

    @Test func itReadsOnForTheLeastTime() async {
        let started = ContinuousClock.now
        #expect(await reached([1], least: .milliseconds(100)).0)
        #expect(ContinuousClock.now - started >= .milliseconds(100))
    }

    @Test func whatGoesOnChangingIsNot() async {
        var count = 0
        let isStill = await Stillness.reached(every: .milliseconds(5), limit: .milliseconds(60)) {
            count += 1
            return count
        }
        #expect(!isStill)
        #expect(await Stillness.reached(every: .milliseconds(5), limit: .seconds(5), sleep: { _ in false }) { 1 } == false)
    }
}

@Suite struct LookingAgainForWhatIsLateTests {
    /// Looks for something that is there `after` this many milliseconds, as after an action that
    /// `hasShown` an effect or not `began` milliseconds ago, in a window that changes when it comes
    /// and may have settled; until then the look fails with `code`. Gives whether it was found, and
    /// in how many milliseconds.
    private func look(
        after: Int, hasShown: Bool = false, hasSettled: Bool = false, began: Int = 0, code: Int = RPCErrorCode.notFound
    ) async -> (found: Bool, milliseconds: Int) {
        let started = ContinuousClock.now
        @Sendable func isThere() -> Bool { ContinuousClock.now - started >= .milliseconds(after) }
        let unsettled = Unsettled(since: started - .milliseconds(began), hasShown: hasShown, hasSettled: hasSettled)
        let found: Bool? = try? await Stillness.lookingAgain(
            after: unsettled, every: .milliseconds(20), canStillCome: { $0 is RPCError }, read: { isThere() },
            find: { () throws -> Bool in
                guard isThere() else { throw RPCError(code: code, message: "Not there.") }
                return true
            }
        )
        return (found == true, Int((ContinuousClock.now - started) / .milliseconds(1)))
    }

    @Test func whatComesLateAfterAnActionThatShowedNothingIsFound() async {
        let late = await look(after: 600)
        #expect(late.found && late.milliseconds < 1_900)
    }

    @Test func itIsGivenUpTwoSecondsAfterTheAction() async {
        let never = await look(after: 60_000)
        #expect(!never.found && never.milliseconds >= 1_900)
        let old = await look(after: 60_000, began: 1_500)
        #expect(!old.found && old.milliseconds < 1_900)
    }

    @Test func afterAnEffectOneMoreLookAtTheStillWindowIsEnough() async {
        let shown = await look(after: 60_000, hasShown: true)
        #expect(!shown.found && shown.milliseconds < 1_500)
        let settled = await look(after: 60_000, hasShown: true, hasSettled: true)
        #expect(!settled.found && settled.milliseconds < 300)
    }

    @Test(arguments: [false, true])
    func whatIsDisabledIsLookedForWhateverHasShown(hasSettled: Bool) async {
        let late = await look(after: 700, hasShown: true, hasSettled: hasSettled, code: RPCErrorCode.disabled)
        #expect(late.found && late.milliseconds >= 700 && late.milliseconds < 1_900)
        let never = await look(after: 60_000, hasShown: true, hasSettled: hasSettled, began: 1_000, code: RPCErrorCode.disabled)
        #expect(!never.found && never.milliseconds >= 900 && never.milliseconds < 1_900)
    }

    @Test func whatIsUsableAtOnceIsNotWaitedFor() async {
        let ready = await look(after: 0, hasShown: true, hasSettled: true, code: RPCErrorCode.disabled)
        #expect(ready.found && ready.milliseconds < 100)
    }

    @Test func theLastActionThatMayStillShowSomethingCountsForWhatIsMissing() throws {
        let now = ContinuousClock.now
        let silent = Unsettled(since: now - .milliseconds(1_000), hasShown: false, hasSettled: true)
        let shown = Unsettled(since: now - .milliseconds(200), hasShown: true, hasSettled: true)
        let both = try #require(Unsettled.last(of: [shown, silent]))
        #expect(both.since == silent.since && both.later == shown.since && !both.hasShown)
        let missing = try #require(both.left(for: RPCError(code: RPCErrorCode.notFound, message: "")))
        let disabled = try #require(both.left(for: RPCError(code: RPCErrorCode.disabled, message: "")))
        #expect(disabled - missing > .milliseconds(700))
        #expect(shown.left(for: RPCError(code: RPCErrorCode.notFound, message: "")) == nil)
        #expect(Unsettled.last(of: [shown])?.since == shown.since && Unsettled.last(of: []) == nil)
    }
}

@Suite struct ConsequenceTests {
    private func field(_ value: String) -> (ref: String, node: UINode) { ("f1", UINode(ref: "f1", role: "AXTextField", value: value)) }
    private func button(_ label: String, enabled: Bool) -> (ref: String, node: UINode) {
        ("b1", UINode(ref: "b1", role: "AXButton", label: label, enabled: enabled))
    }

    @Test func whatTheElementItselfHoldsAndAButtonThatTurnsDisabledAreNone() {
        let before = [field(""), button("Send", enabled: true)]
        let after = [field("123"), button("Send", enabled: false)]
        #expect(Settle.showsEffect(before: before, after: after))
        #expect(!Settle.hasConsequence(before: before, after: after, besides: ["f1"]))
        #expect(Settle.hasConsequence(before: before, after: after))
    }

    @Test func whatFollowsIsOne() {
        let before = [field(""), button("Send", enabled: false)]
        #expect(Settle.hasConsequence(before: before, after: [field("123"), button("Send", enabled: true)], besides: ["f1"]))
        #expect(Settle.hasConsequence(before: before, after: [field("123"), button("Checking", enabled: false)], besides: ["f1"]))
        #expect(Settle.hasConsequence(before: before, after: [field("123")], besides: ["f1"]))
    }
}

@Suite struct OutboxTests {
    /// Takes lines, blocking while it is shut.
    private final class Gate: @unchecked Sendable {
        private let condition = NSCondition()
        private var isShut = true
        private var taken: [Data] = []

        func take(_ line: Data) -> Bool {
            condition.withLock {
                while isShut { condition.wait() }
                taken.append(line)
                condition.broadcast()
                return true
            }
        }

        func open() {
            condition.withLock {
                isShut = false
                condition.broadcast()
            }
        }

        /// The lines taken, once there are `count` or 5 s have passed.
        func lines(_ count: Int) -> [LaterChanges] {
            lines { $0.count >= count }
        }

        /// The lines taken, once the last of a request is among them or 5 s have passed.
        func linesToTheLast() -> [LaterChanges] {
            lines { $0.last.flatMap(Self.line)?.done == true }
        }

        private func lines(once isEnough: ([Data]) -> Bool) -> [LaterChanges] {
            let deadline = Date().addingTimeInterval(5)
            let data = condition.withLock {
                while !isEnough(taken), condition.wait(until: deadline) {}
                return taken
            }
            return data.compactMap(Self.line)
        }

        private static func line(_ data: Data) -> LaterChanges? {
            let notification = try? HarnessJSON.decoder.decode(RPCNotification.self, from: data)
            return try? notification?.params?.decode(as: LaterChanges.self)
        }
    }

    private func change(_ label: String) -> UIChange {
        UIChange(kind: "changed", node: UINode(ref: "k1", role: "AXStaticText", label: label))
    }

    @Test func aClientThatDoesNotReadHoldsNothingUpAndTheNextLineCountsWhatWasLeftOut() {
        let gate = Gate()
        let outbox = Outbox { gate.take($0) }
        let started = Date()
        for number in 1...100 {
            outbox.send(LaterChanges(request: 3, changes: [change(String(number))], milliseconds: number))
        }
        let late = Notice(kind: "valueReverted", message: "It was put back.")
        outbox.send(LaterChanges(request: 3, notices: [late], milliseconds: 101, done: true, effect: "noChange"))
        #expect(Date().timeIntervalSince(started) < 2)
        #expect(outbox.count <= Outbox.limit)
        gate.open()
        let lines = gate.linesToTheLast()
        #expect(lines.last?.done == true && lines.last?.notices == [late])
        let told = lines.reduce(0) { $0 + $1.changes.count + $1.moreChanges }
        #expect(told == 100)
        #expect(lines.map(\.milliseconds) == lines.map(\.milliseconds).sorted())
    }

    @Test func aResponseWaitsForTheLinesBeforeItAndIsNeverLeftOut() {
        let gate = Gate()
        let outbox = Outbox { gate.take($0) }
        for number in 1...50 { outbox.send(LaterChanges(request: number, milliseconds: number, done: true)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { gate.open() }
        #expect(outbox.respond(Data(#"{"jsonrpc":"2.0","id":51}"#.utf8)))
        #expect(gate.lines(33).count >= 32)
        outbox.close()
        #expect(!outbox.respond(Data("{}".utf8)))
    }
}

@Suite struct EarlyEffectTests {
    private func early(_ change: (inout ActionResult) -> Void) -> ActionResult {
        var result = ActionResult(app: fixture, window: nil, element: nil, performed: "pressed", via: "AX")
        change(&result)
        ActionEffect.judgeEarly(&result)
        return result
    }

    @Test func nothingShownYetIsSentAndNeverNoChange() {
        let sent = early { _ in }
        #expect(sent.effect == "unverifiable")
        #expect(sent.suggestion == ActionEffect.sentAdvice)
        #expect(early { $0.notices = [Notice(kind: "keyWindow", message: "Made it the focused window.")] }.effect == "unverifiable")
    }

    @Test func whatHasShownIsConfirmed() {
        let node = UINode(ref: "k1", role: "AXStaticText", label: "1")
        #expect(early { $0.changes = [UIChange(kind: "changed", node: node)] }.effect == "confirmed")
        #expect(early { $0.focus = FocusMove(element: node) }.effect == "confirmed")
        #expect(early { $0.notices = [Notice(kind: "windowOpened", message: "Opened window 3.")] }.effect == "confirmed")
        #expect(early { $0.notices = [Notice(kind: "appQuit", message: "Fixture quit.")] }.suggestion == nil)
    }

    @Test func textSentIsNotConfirmedByTheFocusAlone() {
        let field = UINode(ref: "k2", role: "AXTextField", label: "Name")
        var focused = field
        focused.focused = true
        var result = ActionResult(app: fixture, window: nil, element: nil, performed: "pasted", via: "background keys")
        result.changes = [UIChange(kind: "changed", node: focused, before: field)]
        #expect(!ActionEffect.changed(result, focusConfirms: false) && ActionEffect.changed(result, focusConfirms: true))
        var pasted = result
        ActionEffect.judgeEarly(&pasted, focusConfirms: false)
        #expect(pasted.effect == "unverifiable")
        ActionEffect.judge(&result, step: .element(.paste), checked: true)
        #expect(result.effect == "noChange")
        ActionEffect.judge(&result, step: .element(.key), checked: true)
        #expect(result.effect == "confirmed")
    }

    @Test func theActionsOwnResultStands() {
        let set = early { $0.effect = "confirmed" }
        #expect(set.effect == "confirmed" && set.suggestion == nil)
        #expect(early { ($0.effect, $0.suggestion) = ("unverifiable", "What it holds isn't what was asked.") }.suggestion == "What it holds isn't what was asked.")
    }
}
