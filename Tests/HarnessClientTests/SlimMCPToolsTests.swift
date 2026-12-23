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

private func names(_ tools: [JSONValue]) -> [String] {
    tools.compactMap { $0["name"]?.stringValue }
}

private func required(_ tool: JSONValue) -> [String] {
    tool["inputSchema"]?["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
}

private func properties(_ tool: JSONValue) -> Set<String> {
    guard case .object(let properties)? = tool["inputSchema"]?["properties"] else { return [] }
    return Set(properties.keys)
}

private func description(_ tools: [JSONValue], _ name: String) -> String {
    tools.first { $0["name"]?.stringValue == name }?["description"]?.stringValue ?? ""
}

private let fullToolNames = [
    "doctor", "apps", "windows", "clipboard", "snapshot", "find", "tabs", "read", "collect", "screenshot", "menu", "act",
    "pointer", "steps", "menu_select", "window", "launch", "quit", "wait", "simulator", "android", "build", "build_status",
    "record",
]

@Suite struct SlimMCPProfileTests {
    @Test func theSlimServerGivesShortInstructions() throws {
        let slim = try reply(MCPServer(profile: .slim(pictures: true)), initialize)
        #expect(slim["result"]?["instructions"]?.stringValue == "Otto operates the apps on this computer. look lists what is in an app's window, do runs commands on it, see gives a picture of it. Start with look.")
        let plain = try reply(MCPServer(profile: .slim(pictures: false)), initialize)
        #expect(plain["result"]?["instructions"]?.stringValue == "Otto operates the apps on this computer. look lists what is in an app's window, do runs commands on it. Start with look.")
        let full = try reply(MCPServer(), initialize)
        #expect(full["result"]?["instructions"]?.stringValue == MCPTools.instructions)
        #expect(full["result"]?["serverInfo"] == slim["result"]?["serverInfo"])
    }

    @Test func theSlimServerHasThreeTools() throws {
        let listed = try tools(MCPServer(profile: .slim(pictures: true)))
        #expect(names(listed) == ["look", "do", "see"])
        #expect(listed.map(required) == [[], ["app", "lines"], ["app"]])
        #expect(listed.map(properties) == [["app", "window", "element"], ["app", "window", "lines"], ["app", "window", "element"]])
        #expect(description(listed, "do").contains("\nclick <x>,<y>     click a point as it is in the last picture\n"))
    }

    @Test func withNoPicturesThereIsNoSeeAndNoPoint() throws {
        let listed = try tools(MCPServer(profile: .slim(pictures: false)))
        #expect(names(listed) == ["look", "do"])
        #expect(!description(listed, "do").contains("<x>,<y>"))
        #expect(!description(listed, "do").contains("picture"))
    }

    @Test func theFullProfileIsAsItWas() throws {
        let listed = try tools(MCPServer())
        #expect(names(listed) == fullToolNames)
        #expect(listed == MCPTools.definitions)
        #expect(try tools(MCPServer(profile: .full)) == listed)
    }

    @Test(arguments: [true, false]) func doCarriesTheLinesOfDescribeButLookAndSee(pictures: Bool) {
        let described = LiveLines.describe(pictures: pictures).split(separator: "\n").map(String.init)
        let grammar = SlimMCPTools.grammar(pictures: pictures).split(separator: "\n").map(String.init)
        let commands = described.dropFirst().dropLast(2).filter { !["look", "see"].contains($0.prefix { $0 != " " }) }
        #expect(grammar.first == "Run commands in an app's window, one per line. Each line gets one line back.")
        #expect(grammar.dropFirst().first == "launch            start the app, when it isn't running")
        #expect(Array(grammar.dropFirst(2).dropLast(2)) == Array(commands))
        #expect(commands.count == (pictures ? 12 : 11))
        #expect(grammar.dropLast().last == described.dropLast().last)
        #expect(grammar.dropLast().last?.hasPrefix("<el> is the element's label in double quotes") == true)
        #expect(grammar.last == described.last)
    }

    @Test func theSlimListAndInstructionsAreShort() throws {
        let encoded = try HarnessJSON.encoder.encode(JSONValue.array(SlimMCPTools.definitions(pictures: true)))
        let size = encoded.count + SlimMCPTools.instructions(pictures: true).count
        #expect(size < 3_300)
        let full = try HarnessJSON.encoder.encode(JSONValue.array(MCPTools.definitions)).count + MCPTools.instructions.count
        #expect(size * 10 < full)
    }

    @Test func anUnknownToolNamesTheToolsThereAre() throws {
        let call = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"snapshot","arguments":{"app":"Fixture"}}}"#
        let slim = try reply(MCPServer(profile: .slim(pictures: true)), call)
        #expect(slim["result"]?["isError"]?.boolValue == true)
        #expect(slim["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue == "Unknown tool snapshot; the tools are look, do and see.")
        let see = #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"see","arguments":{"app":"Fixture"}}}"#
        let plain = try reply(MCPServer(profile: .slim(pictures: false)), see)
        #expect(plain["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue == "Unknown tool see; the tools are look and do.")
    }

    @Test func launchIsALineOfItsOwn() {
        #expect(SlimMCPTools.isLaunch("launch") && SlimMCPTools.isLaunch("  Launch ") && SlimMCPTools.isLaunch(": launch"))
        #expect(!SlimMCPTools.isLaunch("launch Notes") && !SlimMCPTools.isLaunch("press launch"))
    }

    @Test func anAppThatIsntRunningIsToldFromTheHelpersError() {
        #expect(SlimMCPTools.isNotRunning(RPCError(code: RPCErrorCode.failed, message: "No running app matches \"Notes\". Did you mean Notes?")))
        #expect(SlimMCPTools.isNotRunning(RPCError(code: RPCErrorCode.notFound, message: "No app matching “gedit” has an accessibility tree. Apps that do: Files.")))
        #expect(!SlimMCPTools.isNotRunning(RPCError(code: RPCErrorCode.notFound, message: "“g” could be any of gedit, gnome-calculator; use a fuller name or a pid.")))
        #expect(!SlimMCPTools.isNotRunning(RPCError(code: RPCErrorCode.failed, message: "Notes (pid 4) has quit and isn't running now.")))
        #expect(!SlimMCPTools.isNotRunning(RPCError(code: RPCErrorCode.notFound, message: "No running app matches \"Notes\".")))
        #expect(!SlimMCPTools.isNotRunning(RPCError(code: RPCErrorCode.failed, message: "TextEdit has no windows. It may be closed, or a menu bar app.")))
        let mac = RPCError(code: RPCErrorCode.failed, message: "No running app matches \"Harness Fixture\". Run `otto apps` to see what's running.")
        #expect(SlimMCPTools.isNotRunning(mac))
        #expect(LiveLines.failure(mac, refLetters: nil, adding: SlimMCPTools.launchAdvice) == #"No running app matches "Harness Fixture". Start it with do and the line launch."#)
    }

    @Test func anElementIsWrittenAsALineNamesIt() {
        #expect(SlimMCPTools.elementWord("e12") == "e12")
        #expect(SlimMCPTools.elementWord(#""Save""#) == #""Save""#)
        #expect(SlimMCPTools.elementWord("Save As") == #""Save As""#)
        #expect(SlimMCPTools.elementWord(#"a "b" \c"#) == #""a \"b\" \\c""#)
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
        #expect(SlimMCPTools.appsAndWindows([app("Idle", 2), app("Fixture", 1)], [window(1, "One"), window(2, "Two")]) == "Fixture: 2 windows\nIdle: no windows")
        #expect(SlimMCPTools.appsAndWindows([app("Fixture", 1)], [window(1, "One")]) == "Fixture: 1 window")
        #expect(SlimMCPTools.appsAndWindows([app("Idle", 2), app("Quiet", 3)], [window(1, "One")]) == "Idle: no windows\nQuiet: no windows")
        #expect(SlimMCPTools.appsAndWindows([], []) == "no apps running")
        let crowd = [app("Fixture", 1)] + (2...25).map { app("Idle \($0)", Int32($0)) }
        #expect(SlimMCPTools.appsAndWindows(crowd, [window(1, "One")]) == "Fixture: 1 window")
        let few = [app("Fixture", 1)] + (2...19).map { app("Idle \($0)", Int32($0)) }
        #expect(SlimMCPTools.appsAndWindows(few, [window(1, "One")]).split(separator: "\n").count == 19)
    }
}
