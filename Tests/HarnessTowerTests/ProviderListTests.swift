import HarnessProtocol
@testable import HarnessTower
import Testing

struct ProviderListTests {
    private func talk(_ thinker: String, provider: String? = nil, address: String = "") -> TowerState.Talk {
        TowerState.Talk(isOn: true, suggestedKeys: "Ctrl+Alt+Space", thinker: thinker, provider: provider, address: address)
    }

    @Test func claudeIsOfferedOnlyWithItsTool() {
        #expect(ProviderList.choices(hasClaudeCode: true).map(\.thinker) == ["claudeCode", "none"])
        #expect(ProviderList.choices(hasClaudeCode: true).allSatisfy { $0.missing == nil })
        let missing = ProviderList.choices(hasClaudeCode: false)
        #expect(missing[0].missing?.contains("isn't on this computer") == true)
        #expect(ProviderList.current(talk("claudeCode", provider: "claude"), in: missing)?.thinker == "none")
        #expect(ProviderList.note(talk("claudeCode"), in: missing).contains("works as No AI"))
    }

    @Test(arguments: [
        ("model", "openAI", "https://api.openai.com/v1", "OpenAI was picked"), ("model", "local", "http://localhost:11434/v1", "Local model was picked"),
        ("openCode", "deepSeek", "", "DeepSeek through OpenCode was picked"), ("openCode", nil, "", "OpenRouter through OpenCode was picked"),
        ("later", "later", "", "was picked"),
    ])
    func whatThisVersionCantUseWorksAsNoAIAndIsSaid(thinker: String, provider: String?, address: String, said: String) {
        let choices = ProviderList.choices(hasClaudeCode: true)
        let stored = talk(thinker, provider: provider, address: address)
        #expect(ProviderList.current(stored, in: choices)?.thinker == "none")
        #expect(ProviderList.note(stored, in: choices).contains(said))
        #expect(ProviderList.note(stored, in: choices).contains("works as No AI"))
    }

    @Test func whatIsInUseIsMarked() {
        let choices = ProviderList.choices(hasClaudeCode: true)
        #expect(ProviderList.current(talk("claudeCode", provider: "claude"), in: choices)?.thinker == "claudeCode")
        #expect(ProviderList.current(talk("none"), in: choices)?.thinker == "none")
        #expect(ProviderList.note(talk("none"), in: choices) == "Nothing leaves this computer.")
    }
}
