import Foundation
import HarnessProtocol
import Testing

@testable import HarnessClient

struct CodexThinkerTests {
    private func json(_ text: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }

    private func delta(_ text: String, thread: String = "t") throws -> JSONValue {
        try json(#"{"method":"item/agentMessage/delta","params":{"threadId":"\#(thread)","turnId":"1","itemId":"m","delta":"\#(text)"}}"#)
    }

    private func retry() throws -> JSONValue {
        try json(#"{"method":"error","params":{"threadId":"t","turnId":"1","willRetry":true,"error":{"message":"Reconnecting"}}}"#)
    }

    private func end(_ status: String, error: String = "null") throws -> JSONValue {
        try json(#"{"method":"turn/completed","params":{"threadId":"t","turn":{"id":"1","status":"\#(status)","error":\#(error)}}}"#)
    }

    @Test func aConversationAsksForNoTools() {
        let folder = URL(fileURLWithPath: "/tmp/otto-talk")
        let wanted = CodexThinker.conversation(model: "", directory: folder)
        #expect(wanted["isolatedDynamicTools"] == .bool(true))
        #expect(wanted["dynamicTools"] == .array([]))
        #expect(wanted["environments"] == .array([]))
        #expect(wanted["ephemeral"] == .bool(true))
        #expect(wanted["baseInstructions"] == .string(ThinkingLoop.instructions))
        #expect(wanted["model"] == nil)
        #expect(CodexThinker.conversation(model: "gpt-x", directory: folder)["model"] == .string("gpt-x"))
    }

    @Test func onlyOneThatSaysItHasNoToolsIsUsed() throws {
        #expect(CodexThinker.isWithoutTools(try json(#"{"isolatedDynamicTools":true,"thread":{"id":"t"}}"#)))
        #expect(!CodexThinker.isWithoutTools(try json(#"{"isolatedDynamicTools":false,"thread":{"id":"t"}}"#)))
        #expect(!CodexThinker.isWithoutTools(try json(#"{"thread":{"id":"t"}}"#)))
    }

    @Test func aMissingSignInIsNoticed() throws {
        #expect(CodexThinker.lacksSignIn(try json(#"{"account":null,"requiresOpenaiAuth":true}"#)))
        #expect(!CodexThinker.lacksSignIn(try json(#"{"account":null,"requiresOpenaiAuth":false}"#)))
        #expect(!CodexThinker.lacksSignIn(try json(#"{"account":{"type":"apiKey"},"requiresOpenaiAuth":true}"#)))
    }

    @Test func hiddenModelsAreLeftOut() throws {
        let listed = try json(#"{"data":[{"model":"a","hidden":false},{"model":"b","hidden":true},{"model":"c"}]}"#)
        #expect(CodexThinker.models(in: listed) == ["a", "c"])
        #expect(CodexThinker.models(in: .object([:])).isEmpty)
    }

    @Test func anAnswerIsItsTextUntilItEnds() throws {
        var answer = CodexThinker.Answer(thread: "t")
        #expect(try answer.text(in: delta("press w1")) == "press w1")
        #expect(try answer.text(in: delta("press w2", thread: "other")) == nil)
        #expect(try answer.text(in: json(#"{"method":"item/completed","params":{"threadId":"t","item":{"type":"agentMessage"}}}"#)) == "\n")
        #expect(try answer.text(in: json(#"{"method":"item/completed","params":{"threadId":"t","item":{"type":"reasoning"}}}"#)) == nil)
        #expect(!answer.isComplete)
        #expect(try answer.text(in: end("completed")) == nil)
        #expect(answer.isComplete)
    }

    @Test func aFailureIsSaidInItsWords() throws {
        var answer = CodexThinker.Answer(thread: "t")
        #expect(throws: ThinkerProblem("Codex: No more today.")) { try answer.text(in: end("failed", error: #"{"message":"No more today."}"#)) }
    }

    @Test func linesThatRanAreNotHeardAgain() throws {
        var answer = CodexThinker.Answer(thread: "t")
        #expect(try answer.text(in: retry()) == nil)
        _ = try answer.text(in: delta("press w1"))
        #expect(throws: ThinkerProblem("Codex lost the connection in the middle of its answer.")) { try answer.text(in: retry()) }
    }

    @Test func itIsGivenUpOnWithoutANetwork() throws {
        var answer = CodexThinker.Answer(thread: "t")
        #expect(try answer.text(in: retry()) == nil)
        #expect(try answer.text(in: retry()) == nil)
        #expect(throws: ThinkerProblem.self) { try answer.text(in: retry()) }
    }

    @Test func everyToolReachesAProvider() {
        for tool in AIProvider.Tool.allCases {
            #expect(AIProvider.allCases.contains { $0.tool == tool })
        }
    }

    @Test func theModelIsTheToolsOwnUnlessOneHasToBePicked() {
        #expect(AIProvider.openAI.usualModel == "The model Codex uses")
        #expect(AIProvider.openRouter.usualModel == "The model OpenCode uses")
        for provider in [AIProvider.claude, .deepSeek, .gemini, .local] { #expect(provider.usualModel == nil) }
    }
}
