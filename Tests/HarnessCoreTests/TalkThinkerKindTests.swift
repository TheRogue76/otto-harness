import HarnessClient
import HarnessCore
import Testing

struct TalkThinkerKindTests {
    @Test func everyToolIsOneTheSettingsKnow() {
        for tool in AIProvider.Tool.allCases { #expect(TalkThinkerKind(rawValue: tool.rawValue) != nil) }
    }
}
