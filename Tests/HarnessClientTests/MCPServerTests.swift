import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

private func reply(_ server: MCPServer, _ line: String) throws -> JSONValue {
    let data = try #require(server.handle(line))
    return try HarnessJSON.decoder.decode(JSONValue.self, from: data)
}

private let initialize = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#
private let listTools = #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#

private func tools(_ server: MCPServer) throws -> [JSONValue] {
    try #require(try reply(server, listTools)["result"]?["tools"]?.arrayValue)
}

private func instructions(_ server: MCPServer) throws -> String {
    try #require(try reply(server, initialize)["result"]?["instructions"]?.stringValue)
}

private func names(_ tools: [JSONValue]) -> [String] {
    tools.compactMap { $0["name"]?.stringValue }
}

private func required(_ tool: JSONValue) -> [String] {
    tool["inputSchema"]?["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
}

private func properties(_ tool: JSONValue) -> [String: JSONValue] {
    guard case .object(let properties)? = tool["inputSchema"]?["properties"] else { return [:] }
    return properties
}

private func description(_ tool: JSONValue) -> String {
    tool["description"]?.stringValue ?? ""
}

/// Everything a server tells a model before the first call.
private func texts(_ server: MCPServer) throws -> [String] {
    try [instructions(server)] + tools(server).flatMap { tool in [description(tool)] + properties(tool).values.map(description) }
}

@Suite struct MCPServerTests {
    @Test func thereAreThreeTools() throws {
        let listed = try tools(MCPServer())
        #expect(names(listed) == ["look", "do", "see"] && MCPTools.names == "look, do and see")
        #expect(listed.map(required) == [[], ["lines"], ["app"]])
        #expect(listed.map { Set(properties($0).keys) } == [["app", "window", "find", "inside"], ["app", "window", "lines"], ["app", "window", "on"]])
        #expect(description(listed[1]).contains("\nclick <x>,<y>     click a point as it is in the last picture; "))
    }

    @Test func eachIsAlwaysLoadedAndSaysWhetherItOnlyReads() throws {
        for pictures in [true, false] {
            for tool in try tools(MCPServer(pictures: pictures)) {
                #expect(tool["_meta"] == .object(["anthropic/alwaysLoad": .bool(true)]))
                #expect(tool["annotations"]?["readOnlyHint"]?.boolValue == (tool["name"]?.stringValue != "do"))
            }
        }
    }

    @Test func withNoPicturesThereIsNoSeeAndNoPoint() throws {
        let server = MCPServer(pictures: false)
        #expect(names(try tools(server)) == ["look", "do"])
        for text in try texts(server) {
            #expect(!text.contains("click <x>,<y>") && !text.contains("picture") && !text.contains("see "), "\(text)")
        }
    }

    @Test func whatAHostCutsIsShorterThanItsLimit() throws {
        for text in try texts(MCPServer()) { #expect(text.count < MCPTools.descriptionLimit) }
        #expect(try instructions(MCPServer()).count < 1_000)
        let encoded = try HarnessJSON.encoder.encode(JSONValue.array(MCPTools.definitions(pictures: true)))
        #expect(encoded.count < 6_500)
    }

    @Test func theInstructionsSayHowToStartAndWhoResumes() throws {
        let said = try instructions(MCPServer())
        for part in ["Look first", "ref", "label in double quotes", "together, in one do", "= ran", "! failed", "~ is a change", "help <command>", "ask them to resume, which only they can do"] {
            #expect(said.contains(part), "\(part)")
        }
        #expect(try instructions(MCPServer(pictures: false)).contains("look lists what is in an app's window, and do runs commands on it, one per line. Look first"))
    }

    @Test func anUnknownToolNamesTheToolsThereAre() throws {
        let call = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"snapshot","arguments":{"app":"Fixture"}}}"#
        let answer = try reply(MCPServer(), call)
        #expect(answer["result"]?["isError"]?.boolValue == true)
        #expect(answer["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue == "! There is no tool snapshot; the tools are look, do and see.")
        let see = #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"see","arguments":{"app":"Fixture"}}}"#
        #expect(try reply(MCPServer(pictures: false), see)["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue == "! There is no tool see; the tools are look and do.")
    }

    @Test func aNumberIsTakenWhereATextIsWanted() {
        let arguments = MCPArguments(.object(["app": .number(412), "window": .string("7"), "find": .string("  "), "inside": .bool(true)]))
        #expect(arguments.text("app") == "412" && arguments.text("window") == "7" && arguments.text("find") == nil && arguments.text("inside") == nil)
        #expect(MCPArguments(.object(["window": .number(4_141_263_551)])).window("window") == "4141263551")
        #expect(throws: RPCError(code: RPCErrorCode.invalidParams, message: "Missing required argument “find”.")) { try arguments.required("find") }
    }

    @Test func anArgumentItDoesntHaveIsRefusedWithTheOnesItHas() throws {
        func refusal(_ tool: String, _ arguments: String) throws -> String? {
            let call = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments)}}"#
            let answer = try reply(MCPServer(open: { throw HarnessClientError.helperNotFound }), call)
            return answer["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue
        }
        #expect(try refusal("look", #"{"app":"Notes","element":"k1"}"#) == "! look has no element; it takes app, find, inside and window.")
        #expect(try refusal("do", #"{"app":"Notes","steps":[]}"#) == "! do has no steps; it takes app, lines and window.")
        #expect(try refusal("see", #"{"app":true}"#) == "! app takes a text.")
        #expect(try refusal("do", #"{"lines":[1]}"#) == "! lines takes a text, one command per line, or a list of texts, one command each.")
        #expect(try refusal("do", #"{"lines":["help press"],"app":null}"#)?.hasPrefix("= press") == true)
        #expect(try refusal("do", #"{"lines":"help press","app":"Notes"}"#)?.hasPrefix("= press") == true)
    }

    @Test func launchIsALineOfItsOwn() {
        for line in ["launch", "  Launch ", ": launch"] { #expect(MCPTools.launch(line) == LaunchLine()) }
        #expect(MCPTools.launch("launch ~/notes.txt")?.open == ["~/notes.txt"])
        #expect(MCPTools.launch("launch Notes") == nil && MCPTools.launch("press launch") == nil)
    }

    @Test func anAppThatIsntRunningIsToldFromTheHelpersError() {
        #expect(MCPTools.isNotRunning(RPCError(code: RPCErrorCode.failed, message: "No running app matches \"Notes\". Did you mean Notes?")))
        #expect(MCPTools.isNotRunning(RPCError(code: RPCErrorCode.notFound, message: "No app matching “gedit” has an accessibility tree. Apps that do: Files.")))
        #expect(!MCPTools.isNotRunning(RPCError(code: RPCErrorCode.notFound, message: "“g” could be any of gedit, gnome-calculator; use a fuller name or a pid.")))
        #expect(!MCPTools.isNotRunning(RPCError(code: RPCErrorCode.failed, message: "Notes (pid 4) has quit and isn't running now.")))
        #expect(!MCPTools.isNotRunning(RPCError(code: RPCErrorCode.notFound, message: "No running app matches \"Notes\".")))
        #expect(!MCPTools.isNotRunning(RPCError(code: RPCErrorCode.failed, message: "TextEdit has no windows. It may be closed, or a menu bar app.")))
        let mac = RPCError(code: RPCErrorCode.failed, message: "No running app matches \"Harness Fixture\". look with no app lists the running apps.")
        #expect(MCPTools.isNotRunning(mac))
        #expect(Lines.failure(of: mac, adding: MCPTools.launchAdvice) == #"No running app matches "Harness Fixture". look with no app lists the running apps. Start it with do and the line launch."#)
    }

    @Test func aRoleInsideTheLabelIsPointedOut() {
        func advice(_ label: String) -> String? {
            MCPTools.advice(RPCError(code: RPCErrorCode.notFound, message: "Nothing matches “\(label)”. look lists what is there."))
        }
        #expect(advice("button 5") == #" A role goes before the quotes: button "5"."#)
        #expect(advice("Button Save As") == #" A role goes before the quotes: Button "Save As"."#)
        #expect(advice("button") == nil && advice("Save As") == nil)
    }

    @Test func aSlipInACommandWordIsRecognized() {
        let words = Lines.commandWords
        for (slip, word) in [("pres", "press"), ("presss", "press"), ("prses", "press"), ("lauch", "launch"), ("serach", nil), ("frobnicate", nil), ("hovre", "hover")] {
            #expect(Lines.near(slip, among: words) == word, "\(slip)")
        }
        #expect(Lines.unknown("pres").hasPrefix(#""pres" isn't a command; did you mean press? The commands are look"#))
        #expect(Lines.unknown("frobnicate").hasPrefix(#""frobnicate" isn't a command; the commands are look"#))
    }

    @Test func anElementIsWrittenAsALineNamesIt() {
        #expect(MCPTools.elementWord("e12") == "e12")
        #expect(MCPTools.elementWord(#""Save""#) == #""Save""#)
        #expect(MCPTools.elementWord(#"button "Save""#) == #"button "Save""#)
        #expect(MCPTools.elementWord("#save") == "#save")
        #expect(MCPTools.elementWord("Save As") == #""Save As""#)
        #expect(MCPTools.elementWord(#"a "b" \c"#) == #""a \"b\" \\c""#)
    }

    @Test func appsAndWindowsAreOneAppALine() {
        let fixture = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1)
        let frame = Rect(x: 0, y: 0, width: 10, height: 10)
        func window(_ id: UInt32, _ title: String) -> WindowInfo {
            WindowInfo(id: id, app: fixture, title: title, frame: frame, onScreen: true, minimized: false, focused: true, main: true, subrole: nil, hasSheet: false)
        }
        func app(_ name: String, _ pid: Int32) -> AppsMethod.App {
            AppsMethod.App(name: name, bundleIdentifier: nil, pid: pid, active: false, hidden: false, activationPolicy: "regular", windowCount: 0)
        }
        #expect(MCPTools.appsAndWindows([app("Idle", 2), app("Fixture", 1)], [window(1, "One"), window(2, "Two")]) == "Fixture: 2 windows\nIdle: no windows")
        #expect(MCPTools.appsAndWindows([app("Fixture", 1)], [window(1, "One")]) == "Fixture: 1 window")
        #expect(MCPTools.appsAndWindows([app("Idle", 2), app("Quiet", 3)], [window(1, "One")]) == "Idle: no windows\nQuiet: no windows")
        #expect(MCPTools.appsAndWindows([], []) == "no apps running")
        var front = app("Fixture", 4)
        front.active = true
        #expect(MCPTools.appsAndWindows([app("Fixture", 1), front], [window(1, "One")]) == "Fixture (pid 1): 1 window\nFixture (pid 4): no windows, in front")
        let crowd = [app("Fixture", 1)] + (2...25).map { app("Idle \($0)", Int32($0)) }
        #expect(MCPTools.appsAndWindows(crowd, [window(1, "One")]) == "Fixture: 1 window")
        let few = [app("Fixture", 1)] + (2...19).map { app("Idle \($0)", Int32($0)) }
        #expect(MCPTools.appsAndWindows(few, [window(1, "One")]).split(separator: "\n").count == 19)
    }
}
