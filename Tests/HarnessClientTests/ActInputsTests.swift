@testable import HarnessClient
import HarnessProtocol
import Testing

@Suite struct ActInputsTests {
    @Test func typeWithOnlyTextTypesThatText() {
        let (element, value) = MCPServer.actInputs(action: .type, selector: ElementSelector(text: "Hello"), value: nil)
        #expect(element == nil)
        #expect(value == "Hello")
    }

    @Test func textStaysASelectorWhenThereIsAValueOrAnotherSelector() {
        let field = ElementSelector(text: "Name")
        #expect(MCPServer.actInputs(action: .type, selector: field, value: "Ada") == (field, "Ada"))
        let byRole = ElementSelector(text: "Name", role: "textfield")
        #expect(MCPServer.actInputs(action: .type, selector: byRole, value: nil) == (byRole, nil))
        #expect(MCPServer.actInputs(action: .press, selector: field, value: nil) == (field, nil))
    }
}

@Suite struct MCPQuickTests {
    private func properties(_ tool: String) -> Set<String> {
        for definition in MCPTools.definitions {
            guard case .object(let object) = definition, object["name"] == .string(tool),
                  case .object(let schema)? = object["inputSchema"], case .object(let properties)? = schema["properties"]
            else { continue }
            return Set(properties.keys)
        }
        return []
    }

    @Test func theActingToolsTakeQuickBesideDiff() {
        for tool in ["act", "pointer", "menu_select"] {
            #expect(properties(tool).isSuperset(of: ["diff", "quick"]))
        }
    }

    @Test func quickIsOffUnlessAsked() throws {
        let press: [String: JSONValue] = ["app": .string("Fixture"), "action": .string("press"), "id": .string("ok")]
        #expect(try MCPTools.actParams(MCPArguments(.object(press.merging(["window": .number(4_141_263_551)]) { $1 }))).target.window == 4_141_263_551)
        #expect(try MCPTools.actParams(MCPArguments(.object(press))).quick == nil)
        #expect(try MCPTools.actParams(MCPArguments(.object(press.merging(["quick": .bool(true)]) { $1 }))).quick == true)
        let click: [String: JSONValue] = ["app": .string("Fixture"), "action": .string("click"), "id": .string("ok")]
        #expect(try MCPTools.pointerParams(MCPArguments(.object(click))).quick == nil)
        #expect(try MCPTools.pointerParams(MCPArguments(.object(click.merging(["quick": .bool(true)]) { $1 }))).quick == true)
        let menu: [String: JSONValue] = ["app": .string("TextEdit"), "path": .array([.string("File"), .string("Close")])]
        #expect(try MCPTools.menuSelectParams(MCPArguments(.object(menu))).quick == nil)
        #expect(try MCPTools.menuSelectParams(MCPArguments(.object(menu.merging(["quick": .bool(true)]) { $1 }))).quick == true)
    }

    @Test func anOptionIsNotSentToAHelperOfAnotherVersion() {
        #expect(HarnessConnection.optionRefusal(helper: "3.0.0", client: "3.0.0") == nil)
        #expect(HarnessConnection.optionRefusal(helper: "2.4.0", client: "3.0.0")?.message.contains("version 2.4.0") == true)
    }
}
