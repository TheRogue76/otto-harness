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
}
