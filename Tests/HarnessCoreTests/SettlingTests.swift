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
        #expect(unsettled != nil)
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
        wait.markSettled()
        Task {
            await wait.sleep(for: .seconds(5))
            wait.finish()
        }
        let unsettled = await router(windows).makeWay(for: try press("Fixture"), context: context("a"))
        #expect(wait.isCut && unsettled == nil)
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

    @Test func theActionsOwnResultStands() {
        let set = early { $0.effect = "confirmed" }
        #expect(set.effect == "confirmed" && set.suggestion == nil)
        #expect(early { ($0.effect, $0.suggestion) = ("unverifiable", "What it holds isn't what was asked.") }.suggestion == "What it holds isn't what was asked.")
    }
}
