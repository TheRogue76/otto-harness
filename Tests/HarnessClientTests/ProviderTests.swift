import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

@Suite struct ProviderTests {
    @Test func everyProviderCanBeReached() throws {
        for provider in AIProvider.allCases {
            #expect(provider.tool != nil || provider.address != nil || provider == .local)
            guard let address = provider.address else { continue }
            #expect(AIProvider.at(address) == provider)
            _ = try ModelThinker(address: address, key: "k", model: "m")
        }
        #expect(AIProvider.at("http://192.168.1.20:8000/v1") == .local)
    }

    @Test func deepSeekHasOnlyItsOwnModels() {
        let models = ["openrouter/deepseek/deepseek-r3", "omlx/qwen", "deepseek/deepseek-chat"]
        #expect(AIProvider.deepSeek.own(models) == [models[0], models[2]])
        #expect(AIProvider.openRouter.own(models) == models)
    }

    @Test func aListOfModelsIsRead() {
        let list = #"{"object":"list","data":[{"id":"models/gemini-pro"},{"id":"gpt-x"},{"name":"nameless"}]}"#
        #expect(ModelThinker.modelNames(in: Data(list.utf8)) == ["gemini-pro", "gpt-x"])
        #expect(ModelThinker.modelNames(in: Data("no".utf8)).isEmpty)
    }

    @Test func openCodeRunsWithoutAnyTool() throws {
        let settings = OpenCodeThinker.configuration
        for place in [settings, try #require(settings["agent"]?["otto"])] {
            #expect(place["tools"] == .object(["*": .bool(false)]))
            #expect(place["permission"] == .object(["*": .string("deny")]))
        }
        #expect(settings["default_agent"] == .string("otto"))
        #expect(settings["share"] == .string("disabled"))
        #expect(settings["agent"]?["otto"]?["prompt"] == .string(ThinkingLoop.instructions))
    }

    @Test func onlyWhatIsSaidIsHeard() throws {
        func event(_ kind: String) throws -> JSONValue {
            let text = #"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s","update":{"sessionUpdate":"\#(kind)","content":{"type":"text","text":"press w1"}}}}"#
            return try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        }
        #expect(OpenCodeThinker.text(in: try event("agent_message_chunk")) == "press w1")
        #expect(OpenCodeThinker.text(in: try event("agent_thought_chunk")) == nil)
        #expect(OpenCodeThinker.text(in: try event("tool_call")) == nil)
    }

    @Test func aConversationThatIsNotOttosIsNoticed() throws {
        let made = #"{"sessionId":"s","configOptions":[{"id":"model","currentValue":"a/b"},{"id":"mode","currentValue":"build"}]}"#
        #expect(OpenCodeThinker.mode(in: try JSONDecoder().decode(JSONValue.self, from: Data(made.utf8))) == "build")
        #expect(OpenCodeThinker.mode(in: .object([:])) == nil)
    }
}
