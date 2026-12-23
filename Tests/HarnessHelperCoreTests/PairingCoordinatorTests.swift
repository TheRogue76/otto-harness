import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessHelperCore

@MainActor
struct PairingCoordinatorTests {
    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "pairing-test-\(UUID())")!
    }

    private func caller(_ name: String, pid: Int32 = getpid()) -> CallerIdentity {
        CallerIdentity(
            displayName: name, key: "\(name)|TEAM|id",
            chain: [ProcessSnapshot(pid: pid, parentPID: 1, path: "/usr/bin/\(name)", arguments: [name])], agentPID: pid
        )
    }

    @Test func asksOnceAndRemembersAnApproval() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        var asked: [String] = []
        pairing.onNewRequest = { request in
            asked.append(request.caller.displayName)
            pairing.resolve(request.id, .allow)
        }
        let agent = caller("agent")
        #expect(await pairing.requestApproval(for: agent))
        #expect(await pairing.isPaired(agent))
        #expect(await pairing.requestApproval(for: agent))
        #expect(asked == ["agent"])
        #expect(pairing.paired.map(\.displayName) == ["agent"])
    }

    @Test func deniedCallersStayUnpaired() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        pairing.onNewRequest = { pairing.resolve($0.id, .deny) }
        let agent = caller("agent")
        #expect(await pairing.requestApproval(for: agent) == false)
        #expect(await pairing.isPaired(agent) == false)
        #expect(pairing.pending.isEmpty)
    }

    @Test func aSessionApprovalLastsWhileItsProcessRuns() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        pairing.onNewRequest = { pairing.resolve($0.id, .session) }
        let agent = caller("agent")
        #expect(await pairing.requestApproval(for: agent))
        #expect(pairing.isApproved(agent))
        #expect(pairing.paired.isEmpty)
    }

    @Test func unattendedHelpersApproveEveryone() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()), approvesEveryone: true)
        pairing.onNewRequest = { _ in Issue.record("nobody should be asked") }
        #expect(await pairing.requestApproval(for: caller("anyone")))
    }

    @Test func revokingForgetsAnAgent() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        pairing.onNewRequest = { pairing.resolve($0.id, .allow) }
        let agent = caller("agent")
        _ = await pairing.requestApproval(for: agent)
        pairing.revoke(key: agent.key)
        #expect(pairing.isApproved(agent) == false)
    }

    @Test func liveModeAsksOnceAndRemembers() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        var asked: [PairingCoordinator.Kind] = []
        pairing.onNewRequest = { request in
            asked.append(request.kind)
            pairing.resolve(request.id, .allow)
        }
        let agent = caller("agent")
        #expect(await pairing.requestApproval(for: agent))
        #expect(await pairing.isLiveApproved(agent) == false)
        #expect(await pairing.requestLiveApproval(for: agent))
        #expect(await pairing.isLiveApproved(agent))
        #expect(await pairing.requestLiveApproval(for: agent))
        #expect(asked == [.pairing, .live])
        #expect(pairing.paired.first?.liveApprovedAt != nil)
    }

    @Test func deniedLiveModeStaysUnapproved() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        pairing.onNewRequest = { pairing.resolve($0.id, $0.kind == .pairing ? .allow : .deny) }
        let agent = caller("agent")
        #expect(await pairing.requestApproval(for: agent))
        #expect(await pairing.requestLiveApproval(for: agent) == false)
        #expect(pairing.isLiveAllowed(agent) == false)
        #expect(pairing.isApproved(agent))
        #expect(pairing.pending.isEmpty)
        #expect(pairing.paired.first?.liveApprovedAt == nil)
    }

    @Test func aLiveSessionApprovalLastsWhileItsProcessRuns() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        pairing.onNewRequest = { pairing.resolve($0.id, $0.kind == .pairing ? .allow : .session) }
        let agent = caller("agent")
        _ = await pairing.requestApproval(for: agent)
        #expect(await pairing.requestLiveApproval(for: agent))
        #expect(pairing.isLiveAllowed(agent))
        #expect(pairing.paired.first?.liveApprovedAt == nil)
        let gone = caller("agent", pid: 999_999)
        #expect(pairing.isLiveAllowed(gone) == false)
    }

    @Test func unattendedHelpersAllowLiveModeWithoutAsking() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()), approvesEveryone: true)
        pairing.onNewRequest = { _ in Issue.record("nobody should be asked") }
        #expect(await pairing.isLiveApproved(caller("anyone")))
        #expect(await pairing.requestLiveApproval(for: caller("anyone")))
    }

    @Test func revokingForgetsLiveMode() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        pairing.onNewRequest = { pairing.resolve($0.id, .allow) }
        let agent = caller("agent")
        _ = await pairing.requestApproval(for: agent)
        _ = await pairing.requestLiveApproval(for: agent)
        pairing.revoke(key: agent.key)
        #expect(pairing.isLiveAllowed(agent) == false)
        pairing.onNewRequest = { pairing.resolve($0.id, $0.kind == .pairing ? .allow : .deny) }
        _ = await pairing.requestApproval(for: agent)
        #expect(pairing.isLiveAllowed(agent) == false)
    }

    @Test func revokingForgetsALiveSessionApproval() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        pairing.onNewRequest = { pairing.resolve($0.id, .session) }
        let agent = caller("agent")
        _ = await pairing.requestApproval(for: agent)
        _ = await pairing.requestLiveApproval(for: agent)
        #expect(pairing.isLiveAllowed(agent))
        pairing.revoke(key: agent.key)
        #expect(pairing.isLiveAllowed(agent) == false)
    }

    @Test func aStoredPairingWithoutLiveModeStillLoads() throws {
        let defaults = defaults()
        let stored = #"[{"key":"agent|TEAM|id","displayName":"agent","approvedAt":700000000}]"#
        defaults.set(Data(stored.utf8), forKey: "pairedAgents")
        let store = PairingStore(defaults: defaults)
        #expect(store.isPaired("agent|TEAM|id"))
        #expect(store.isLiveApproved("agent|TEAM|id") == false)
        #expect(store.all.first?.liveApprovedAt == nil)
        #expect(store.approveLive(key: "agent|TEAM|id"))
        #expect(store.isLiveApproved("agent|TEAM|id"))
    }

    @Test func theDemoLiveRequestKeepsNoAnswer() async {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        var shown: [CallerIdentity] = []
        pairing.onNewRequest = { request in
            #expect(request.kind == .live)
            shown.append(request.caller)
            pairing.resolve(request.id, .allow)
        }
        let pid = getpid()
        await pairing.showDemoLiveRequest(chain: caller("demo-agent", pid: pid).chain, agentPID: pid)
        #expect(shown.map(\.displayName) == ["Demo Agent"])
        #expect(shown.first?.folder == "demo-project")
        #expect(shown.allSatisfy { pairing.isLiveAllowed($0) == false })
        #expect(pairing.paired.isEmpty)
        #expect(pairing.pending.isEmpty)
    }

    @Test func liveModeIsOnlyApprovedForAPairedKey() {
        let store = PairingStore(defaults: defaults())
        #expect(store.approveLive(key: "stranger|TEAM|id") == false)
        #expect(store.isLiveApproved("stranger|TEAM|id") == false)
        #expect(store.all.isEmpty)
    }
}

@MainActor
struct ActivityCenterTests {
    @Test func stopsAreSavedAndRestored() {
        let defaults = UserDefaults(suiteName: "activity-test-\(UUID())")!
        let activity = ActivityCenter(defaults: defaults)
        activity.stop(key: "agent|TEAM|id", name: "Agent")
        #expect(activity.isStopped("agent|TEAM|id"))
        let restarted = ActivityCenter(defaults: defaults)
        #expect(restarted.isStopped("agent|TEAM|id"))
        restarted.stopAll()
        #expect(ActivityCenter(defaults: defaults).allStopped)
        restarted.resumeAll()
        #expect(ActivityCenter(defaults: defaults).isStopped("agent|TEAM|id") == false)
    }

    @Test func countsLiveSessionsForEachProcess() {
        let activity = ActivityCenter(defaults: UserDefaults(suiteName: "activity-test-\(UUID())")!)
        let key = "agent|TEAM|id#\(getpid())"
        #expect(activity.isLive(key) == false)
        activity.liveSessionStarted(key)
        activity.liveSessionStarted(key)
        activity.liveSessionEnded(key)
        #expect(activity.isLive(key))
        activity.liveSessionEnded(key)
        #expect(activity.isLive(key) == false)
        activity.liveSessionEnded(key)
        #expect(activity.liveSessions.isEmpty)
    }

    @Test func forgetsTheLiveSessionsOfAProcessThatIsGone() {
        let activity = ActivityCenter(defaults: UserDefaults(suiteName: "activity-test-\(UUID())")!)
        let running = "agent|TEAM|id#\(getpid())"
        let gone = "agent|TEAM|id#999999"
        activity.liveSessionStarted(running)
        activity.liveSessionStarted(gone)
        activity.refresh()
        #expect(activity.isLive(running))
        #expect(activity.isLive(gone) == false)
    }
}
