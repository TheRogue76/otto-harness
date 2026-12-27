import HarnessCore
@testable import HarnessMac
import Testing

@Suite struct OwnRequestTests {
    @Test func onlyTheUsersOwnRequestWaitsLess() {
        #expect(UserActivity.pause(1.5, caller: "Claude Code|TEAM|x#1") == 1.5)
        #expect(UserActivity.pause(1.5, caller: nil) == 1.5)
        #expect(UserActivity.pause(1.5, caller: CallerIdentity.personKey) == 0.2)
        #expect(UserActivity.pause(0.1, caller: CallerIdentity.personKey) == 0.1)
    }

    @Test func theCallerIsTheRequestsOwn() async {
        let own = await RequestCaller.$owner.withValue(CallerIdentity.personKey) { await Task { UserActivity.pause(1) }.value }
        let agents = await RequestCaller.$owner.withValue("agent") { await Task { UserActivity.pause(1) }.value }
        #expect((own, agents) == (0.2, 1))
    }
}
