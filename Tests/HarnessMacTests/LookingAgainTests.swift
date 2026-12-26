import Foundation
@testable import HarnessCore
@testable import HarnessMac
import HarnessProtocol
import Testing

struct LookingAgainTests {
    private let target = Target(app: "No App By This Name \(UUID())")

    /// How often `lookingAgain` looked, and what it found, when the first look fails with `error`.
    private func looks(failing error: RPCError, unsettled: Bool) async -> (count: Int, found: String?) {
        var context = ActionContext.unattended
        if unsettled { context.unsettled = Unsettled(since: .now, hasShown: true) }
        var count = 0
        let found = try? await Settle.lookingAgain(in: target, context: context) { () throws -> String in
            count += 1
            if count == 1 { throw error }
            return "found"
        }
        return (count, found)
    }

    @Test(arguments: [RPCErrorCode.notFound, RPCErrorCode.ambiguous, RPCErrorCode.disabled, RPCErrorCode.failed])
    func whatIsMissingWhileTheWindowChangesIsLookedForOnceMore(code: Int) async {
        let looks = await looks(failing: RPCError(code: code, message: "Not there."), unsettled: true)
        #expect(looks.count == 2 && looks.found == "found")
    }

    @Test func inASettledWindowItFailsAtOnce() async {
        let looks = await looks(failing: RPCError(code: RPCErrorCode.notFound, message: "Not there."), unsettled: false)
        #expect(looks.count == 1 && looks.found == nil)
    }

    @Test func aRefusalOrAMalformedRequestIsNotTriedAgain() async {
        for code in [RPCErrorCode.invalidParams, RPCErrorCode.windowClaimed, RPCErrorCode.stoppedByUser, RPCErrorCode.permissionMissing] {
            #expect(await looks(failing: RPCError(code: code, message: "No."), unsettled: true).count == 1)
        }
    }

    @Test func anAppWithoutAWindowIsStill() async {
        #expect(await Settle.untilStill(target, least: .zero, limit: .seconds(2)))
    }
}
