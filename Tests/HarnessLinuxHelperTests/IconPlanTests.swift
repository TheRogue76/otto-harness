@testable import HarnessLinuxHelper
import Testing

struct IconPlanTests {
    @Test func waitsForAHostAndPrefersTheTopBar() {
        var plan = IconPlan(preference: [.topBar, .tray])
        #expect(plan.next == nil)
        plan.arrived(.tray)
        let tray = IconPlan.Place(host: .tray, arrival: 1)
        #expect(plan.next == .show(tray))
        plan.isShown(at: tray)
        #expect(plan.next == nil)
        plan.arrived(.topBar)
        #expect(plan.next == .show(IconPlan.Place(host: .topBar, arrival: 2)))
        #expect(!plan.wants(tray))
    }

    @Test func fallsBackToTheTrayAndThenToNothing() {
        var plan = IconPlan(preference: [.topBar, .tray])
        plan.arrived(.topBar)
        plan.arrived(.tray)
        plan.isShown(at: IconPlan.Place(host: .topBar, arrival: 1))
        plan.left(.topBar)
        #expect(plan.next == .show(IconPlan.Place(host: .tray, arrival: 2)))
        plan.left(.tray)
        #expect(plan.next == .takeAway)
        plan.isShown(at: nil)
        #expect(plan.next == nil)
    }

    @Test func aHostThatCameBackIsShownTheIconAgain() {
        var plan = IconPlan(preference: [.tray])
        plan.arrived(.tray)
        plan.isShown(at: IconPlan.Place(host: .tray, arrival: 1))
        plan.left(.tray)
        plan.arrived(.tray)
        #expect(plan.next == .show(IconPlan.Place(host: .tray, arrival: 2)))
    }

    @Test func triesASilentHostAFewTimesAndARefusingOneOnce() {
        var plan = IconPlan(preference: [.topBar, .tray])
        plan.arrived(.topBar)
        plan.arrived(.tray)
        let topBar = IconPlan.Place(host: .topBar, arrival: 1)
        let tray = IconPlan.Place(host: .tray, arrival: 2)
        for wait in IconPlan.waits {
            #expect(plan.next == .show(topBar))
            #expect(plan.failed(topBar, with: .silent) == wait)
        }
        #expect(plan.failed(topBar, with: .silent) == nil)
        #expect(plan.next == .show(tray))
        plan.arrived(.topBar)
        let again = IconPlan.Place(host: .topBar, arrival: 3)
        #expect(plan.next == .show(again))
        #expect(plan.failed(topBar, with: .refused) == nil)
        #expect(plan.next == .show(again))
        #expect(plan.failed(again, with: .refused) == nil)
        #expect(plan.next == .show(tray))
    }
}

@MainActor
struct IconKeeperTests {
    /// Hosts that remember the icons they were given, and forget them when they go.
    final class Stage: IconStage {
        var icons: [IconHost] = []
        var most = 0
        var shows = 0
        var answers: [IconHost: [IconAnswer]] = [:]
        var fails = 0
        var meanwhile: (() async -> Void)?

        func ask(_ host: IconHost) async -> IconAnswer {
            await Task.yield()
            if let meanwhile {
                self.meanwhile = nil
                await meanwhile()
            }
            guard var left = answers[host], !left.isEmpty else { return .ready }
            defer { answers[host] = left }
            return left.removeFirst()
        }

        func show(on host: IconHost) async -> Bool {
            await Task.yield()
            if fails > 0 {
                fails -= 1
                return false
            }
            icons.append(host)
            shows += 1
            most = max(most, icons.count)
            return true
        }

        func takeAway() { icons = [] }
    }

    @Test func twoHostsAppearingTogetherGetOneIcon() async {
        let stage = Stage()
        let keeper = IconKeeper(preference: [.topBar, .tray], stage: stage, pause: { _ in await Task.yield() })
        async let tray: Void = keeper.heard(.tray, isThere: true)
        async let topBar: Void = keeper.heard(.topBar, isThere: true)
        _ = await (tray, topBar)
        #expect(stage.icons == [.topBar])
        #expect(stage.most == 1)
    }

    @Test func swapsOverAndFallsBackWithoutASecondIcon() async {
        let stage = Stage()
        let keeper = IconKeeper(preference: [.topBar, .tray], stage: stage, pause: { _ in })
        await keeper.heard(.tray, isThere: true)
        #expect(stage.icons == [.tray])
        await keeper.heard(.topBar, isThere: true)
        #expect(stage.icons == [.topBar])
        await keeper.heard(.topBar, isThere: false)
        #expect(stage.icons == [.tray])
        await keeper.heard(.tray, isThere: false)
        #expect(stage.icons == [])
        #expect(stage.most == 1)
    }

    @Test func aHostSwitchedOffAndOnQuicklyGetsTheIconOnceMore() async {
        let stage = Stage()
        let keeper = IconKeeper(preference: [.topBar, .tray], stage: stage, pause: { _ in try? await Task.sleep(for: .milliseconds(20)) })
        await keeper.heard(.topBar, isThere: true)
        await withTaskGroup(of: Void.self) { group in
            for isThere in [false, true, false, true] { group.addTask { await keeper.heard(.topBar, isThere: isThere) } }
        }
        await keeper.heard(.topBar, isThere: true)
        #expect(stage.icons == [.topBar])
        #expect(stage.most == 1)
    }

    @Test func looksAgainAtWhatChangedWhileAHostWasAsked() async {
        let stage = Stage()
        let keeper = IconKeeper(preference: [.topBar, .tray], stage: stage, pause: { _ in })
        stage.meanwhile = { await keeper.heard(.topBar, isThere: true) }
        await keeper.heard(.tray, isThere: true)
        #expect(stage.icons == [.topBar])
        #expect(stage.shows == 1)
    }

    @Test func triesAgainWhenAHostIsntReadyYet() async {
        let stage = Stage()
        var waited: [Duration] = []
        let keeper = IconKeeper(preference: [.topBar, .tray], stage: stage, pause: { waited.append($0) })
        stage.answers[.topBar] = [.silent]
        stage.fails = 1
        await keeper.heard(.topBar, isThere: true)
        #expect(stage.icons == [.topBar])
        #expect(waited == [IconKeeper.settling] + IconPlan.waits.prefix(2))
    }

    @Test func aTopBarThatCantShowItLeavesTheTrayIconAlone() async {
        let stage = Stage()
        let keeper = IconKeeper(preference: [.topBar, .tray], stage: stage, pause: { _ in })
        await keeper.heard(.tray, isThere: true)
        stage.answers[.topBar] = [.refused]
        await keeper.heard(.topBar, isThere: true)
        #expect(stage.icons == [.tray])
        #expect(stage.shows == 1)
    }

    @Test func losingTheBusTakesTheIconAway() async {
        let stage = Stage()
        let keeper = IconKeeper(preference: [.tray], stage: stage, pause: { _ in })
        await keeper.heard(.tray, isThere: true)
        await keeper.lostAll()
        #expect(stage.icons == [])
        await keeper.heard(.tray, isThere: true)
        #expect(stage.icons == [.tray])
    }
}
