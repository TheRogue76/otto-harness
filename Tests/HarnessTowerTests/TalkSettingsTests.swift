import HarnessProtocol
@testable import HarnessTower
import Testing

struct TalkSettingsTests {
    @Test func theSwitchNamesOnlyKeysThatAreThere() {
        func title(isOn: Bool, keys: String?) -> String { TalkSettings.title(of: TowerState.Talk(isOn: isOn, keys: keys, suggestedKeys: "Ctrl+Alt+Space")) }
        #expect(title(isOn: true, keys: "Ctrl+Alt+O") == "Ask Otto with Ctrl+Alt+O")
        #expect(title(isOn: true, keys: nil) == "Ask Otto")
        #expect(title(isOn: false, keys: nil) == "Ask Otto with Ctrl+Alt+Space")
    }
}
