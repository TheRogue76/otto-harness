import Foundation
import HarnessCore
@testable import HarnessHelperCore
import Testing

@MainActor
@Suite struct PersonTests {
    private func defaults() -> UserDefaults {
        let name = "person-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func caller(pid: pid_t) -> CallerIdentity {
        CallerIdentity(displayName: "zsh", key: "zsh", chain: [ProcessSnapshot(pid: pid, parentPID: 1, path: "/bin/zsh", arguments: [])])
    }

    @Test func onlyThisProcessIsThePerson() {
        #expect(CallerIdentity.orPerson(caller(pid: getpid())).isPerson)
        #expect(!CallerIdentity.orPerson(caller(pid: getppid())).isPerson)
        #expect(CallerIdentity.person.instanceKey == CallerIdentity.personKey)
        #expect(!CallerIdentity.orPerson(CallerIdentity(displayName: "?", key: "?", chain: [])).isPerson)
    }

    @Test func thePersonNeedsNoPairing() {
        let pairing = PairingCoordinator(store: PairingStore(defaults: defaults()))
        #expect(pairing.isApproved(.person))
        #expect(!pairing.isApproved(caller(pid: getppid())))
    }

    @Test func stoppingTheAgentsDoesNotStopThePerson() {
        let activity = ActivityCenter(defaults: defaults())
        activity.stopAll()
        #expect(activity.isStopped(caller(pid: getppid())))
        #expect(!activity.isStopped(.person))
    }

    @Test func theTalkBarIsOffUntilTurnedOn() {
        let store = SettingsStore(defaults: defaults())
        #expect(!HelperSettings(store: store).talkBar)
        HelperSettings(store: store).talkBar = true
        #expect(store.talkBar)
    }
}
