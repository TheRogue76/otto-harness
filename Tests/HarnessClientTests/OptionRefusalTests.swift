@testable import HarnessClient
import HarnessProtocol
import Testing

@Suite struct OptionRefusalTests {
    @Test func onlyAHelperOfAnotherVersionIsRefusedAnOption() throws {
        #expect(HarnessConnection.optionRefusal(helper: "3.0.0", client: "3.0.0") == nil)
        let refusal = try #require(HarnessConnection.optionRefusal(helper: "2.4.0", client: "3.0.0"))
        #expect(refusal.code == RPCErrorCode.failed)
        #expect(refusal.message.contains("version 2.4.0 and this is 3.0.0") && refusal.message.contains("`otto doctor`"))
        #expect(HarnessConnection.optionRefusal(helper: "", client: "3.0.0") != nil)
    }

    @Test func aHelperOfAnotherBuildIsNamedWhenItCantReadARequest() throws {
        let unread = RPCError(code: RPCErrorCode.invalidParams, message: "invalid params for pointer: keyNotFound(…)")
        #expect(HarnessConnection.isUnreadRequest(unread))
        #expect(!HarnessConnection.isUnreadRequest(RPCError(code: RPCErrorCode.invalidParams, message: "Say which element.")))
        #expect(HarnessConnection.mismatch(helper: HarnessVersion.string, protocol: HarnessVersion.protocolVersion) == nil)
        let older = try #require(HarnessConnection.mismatch(helper: HarnessVersion.string, protocol: HarnessVersion.protocolVersion - 1))
        #expect(older.message.contains("Restart"))
        #expect(HarnessConnection.mismatch(helper: "1.0.0", protocol: HarnessVersion.protocolVersion)?.message.contains("1.0.0") == true)
    }
}
