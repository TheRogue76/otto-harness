import Foundation
@testable import HarnessClient
import Testing

struct MCPConfigFileTests {
    private func temporaryHome() throws -> String {
        let home = NSTemporaryDirectory() + "mcp-config-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        return home
    }

    @Test func cursorKeepsOtherServers() throws {
        let config: [String: Any] = ["mcpServers": ["other": ["command": "/usr/bin/other"]]]
        let updated = MCPConfigFile.registering("/opt/homebrew/bin/otto", in: config, for: .cursor, name: "otto")
        #expect(MCPConfigFile.registeredCommand(in: updated, for: .cursor, name: "otto") == "/opt/homebrew/bin/otto")
        #expect(MCPConfigFile.serverCommand(in: updated, name: "other") == "/usr/bin/other")
    }

    @Test func opencodeGetsALocalServer() throws {
        let updated = MCPConfigFile.registering("/opt/homebrew/bin/otto", in: [:], for: .opencode, name: "otto")
        let server = (updated["mcp"] as? [String: Any])?["otto"] as? [String: Any]
        #expect(server?["type"] as? String == "local")
        #expect(server?["command"] as? [String] == ["/opt/homebrew/bin/otto", "mcp"])
        #expect(updated["$schema"] as? String == "https://opencode.ai/config.json")
        #expect(MCPConfigFile.registeredCommand(in: updated, for: .opencode, name: "otto") == "/opt/homebrew/bin/otto")
    }

    @Test func writingKeepsTheOldFileAndRefusesComments() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(atPath: home) }
        let file = MCPConfigFile(host: .cursor, home: home)
        #expect(try file.read() == nil)
        try file.write(MCPConfigFile.registering("/bin/mh", in: [:], for: .cursor, name: "otto"))
        try file.write(MCPConfigFile.registering("/bin/mh2", in: try file.read() ?? [:], for: .cursor, name: "otto"))
        #expect(MCPConfigFile.registeredCommand(in: try file.read() ?? [:], for: .cursor, name: "otto") == "/bin/mh2")
        let backup = try String(contentsOfFile: file.backupPath, encoding: .utf8)
        #expect(backup.contains("/bin/mh\""))
        try "{\n  // mine\n  \"mcpServers\": {}\n}\n".write(toFile: file.path, atomically: true, encoding: .utf8)
        #expect(throws: MCPConfigFile.Unreadable.self) { try file.read() }
    }

    private func write(_ json: String, to path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try json.write(toFile: path, atomically: true, encoding: .utf8)
    }

    @Test func setupChangesOnlyItsOwnServer() throws {
        let config: [String: Any] = ["mcp": [
            "otto": ["type": "local", "command": ["/usr/bin/otto-dev", "mcp"]],
            "other": ["type": "local", "command": ["/usr/bin/node", "my-server.js"]],
        ]]
        let registration = MCPRegistration(cli: "/usr/bin/otto") { MCPConfigFile.registeredCommand(in: config, for: .opencode, name: $0) }
        #expect(!registration.isDone && !registration.conflicts)
        #expect(
            registration.pendingStatus(in: "opencode", rerun: "otto setup opencode")
                == "opencode: registered with another CLI (/usr/bin/otto-dev); run `otto setup opencode`"
        )
        let updated = MCPConfigFile.registering("/usr/bin/otto", in: config, for: .opencode, name: "otto")
        #expect(MCPConfigFile.registeredCommand(in: updated, for: .opencode, name: "otto") == "/usr/bin/otto")
        #expect(MCPConfigFile.registeredCommand(in: updated, for: .opencode, name: "other") == "/usr/bin/node")
    }

    @Test func claudeCodeAndGeminiSettingsAreRead() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(atPath: home) }
        let claude = "\(home)/.claude.json"
        try write("""
            {"projects": {}, "mcpServers": {"other": {"type": "stdio", "command": "/usr/bin/other", "args": ["mcp"], "env": {}}}}
            """, to: claude)
        let registration = MCPRegistration(cli: "/opt/homebrew/bin/otto") { MCPConfigFile.serverCommand(inFileAt: claude, name: $0) }
        #expect(registration.current == nil)
        #expect(!registration.isDone && !registration.conflicts)
        #expect(
            registration.pendingStatus(in: "Claude Code", rerun: "otto setup claude")
                == "Claude Code: not set up; run `otto setup claude`"
        )
        let gemini = "\(home)/.gemini/settings.json"
        try write(#"{"mcpServers": {"otto": {"command": "/usr/local/bin/otto-dev", "args": ["mcp"]}}}"#, to: gemini)
        let set = MCPRegistration(cli: "/usr/local/bin/otto-dev") { MCPConfigFile.serverCommand(inFileAt: gemini, name: $0) }
        #expect(set.isDone)
        #expect(MCPConfigFile.serverCommand(inFileAt: "\(home)/missing.json", name: "otto") == nil)
    }

    @Test func leavesAnotherProgramsOttoServerAlone() {
        let config: [String: Any] = ["mcpServers": [
            "otto": ["command": "/usr/local/bin/otto-server", "args": ["serve"]],
        ]]
        let registration = MCPRegistration(cli: "/opt/homebrew/bin/otto") { MCPConfigFile.registeredCommand(in: config, for: .cursor, name: $0) }
        #expect(registration.conflicts)
        #expect(!registration.isDone)
        #expect(
            registration.conflictProblem(in: "Cursor")
                == "Cursor already has an MCP server named otto that runs something else (/usr/local/bin/otto-server). Remove or rename it, then run setup again."
        )
        let ours = MCPRegistration(cli: "/opt/homebrew/bin/otto") { $0 == "otto" ? "/usr/local/bin/otto-dev" : nil }
        #expect(!ours.conflicts && !ours.isDone && ours.conflictProblem(in: "Cursor") == nil)
    }

    @Test func recognizesThisProductsCLIByName() {
        #expect(MCPRegistration.runsThisProduct("/opt/homebrew/bin/otto"))
        #expect(MCPRegistration.runsThisProduct("/Users/me/.local/bin/otto-dev"))
        #expect(!MCPRegistration.runsThisProduct("/usr/bin/ottoman"))
        #expect(!MCPRegistration.runsThisProduct("/usr/bin/node"))
    }
}
