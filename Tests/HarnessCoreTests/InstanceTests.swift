import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

@Suite struct InstanceTests {
    let claude = "Claude Code|Q6L2SF6YDW|com.anthropic.claude-code"

    func process(_ pid: pid_t, _ name: String, parent: pid_t = 1) -> ProcessSnapshot {
        ProcessSnapshot(pid: pid, parentPID: parent, path: "/usr/bin/\(name)", arguments: [name])
    }

    @Test func namesSessionsByTheirFolder() {
        var names = InstanceNames()
        #expect(names.name(for: "\(claude)#10", folder: "macos-harness") { _ in true } == "macos-harness")
        #expect(names.name(for: "\(claude)#11", folder: "my-app") { _ in true } == "my-app")
        #expect(names.name(for: "\(claude)#10", folder: "macos-harness") { _ in true } == "macos-harness")
    }

    @Test func numbersSessionsThatShareAFolder() {
        var names = InstanceNames()
        #expect(names.name(for: "\(claude)#10", folder: "macos-harness") { _ in true } == "macos-harness")
        #expect(names.name(for: "\(claude)#11", folder: "macos-harness") { _ in true } == "macos-harness 2")
        #expect(names.name(for: "\(claude)#12", folder: nil) { _ in true } == "")
        #expect(names.name(for: "\(claude)#13", folder: nil) { _ in true } == "2")
        #expect(names.name(for: "Codex|unsigned|codex#14", folder: "macos-harness") { _ in true } == "macos-harness")
    }

    @Test func freesTheNameOfASessionThatEnded() {
        var names = InstanceNames()
        _ = names.name(for: "\(claude)#10", folder: "macos-harness") { _ in true }
        let name = names.name(for: "\(claude)#11", folder: "macos-harness") { $0 != "\(claude)#10" }
        #expect(name == "macos-harness")
    }

    @Test func splitsInstanceKeys() {
        #expect(InstanceNames.kindKey(of: "\(claude)#4211") == claude)
        #expect(InstanceNames.pid(of: "\(claude)#4211") == 4211)
        #expect(InstanceNames.pid(of: "\(claude)#0") == nil)
        #expect(InstanceNames.pid(of: claude) == nil)
        #expect(InstanceNames.kindKey(of: claude) == claude)
    }

    @Test func anInstanceIsTheAgentAndItsProcess() {
        let caller = CallerIdentity(displayName: "Claude Code", key: claude, chain: [], agentPID: 4211, workingDirectory: "/Users/me/src/macos-harness/")
        #expect(caller.instanceKey == "\(claude)#4211")
        #expect(caller.folder == "macos-harness")
    }

    @Test func anUnrecognizedCallerIsOneSession() {
        let script = AgentClassifier.identify(chain: [process(50, "otto"), process(51, "bash", parent: 52), process(52, "bash")])
        let next = AgentClassifier.identify(chain: [process(53, "otto"), process(54, "bash", parent: 52), process(52, "bash")])
        #expect(!AgentClassifier.recognized(script))
        #expect(script.instanceKey == script.key)
        #expect(script.instanceKey == next.instanceKey)
    }

    @Test func folderNamesSayNothingForRootOrHome() {
        #expect(AgentClassifier.folderName(of: "/Users/me/src/app", home: "/Users/me") == "app")
        #expect(AgentClassifier.folderName(of: "/Users/me/src/app/.claude/worktrees/example-worktree", home: "/Users/me") == "example-worktree")
        #expect(AgentClassifier.folderName(of: "/Users/me", home: "/Users/me") == nil)
        #expect(AgentClassifier.folderName(of: "/Users/me/", home: "/Users/me") == nil)
        #expect(AgentClassifier.folderName(of: "/", home: "/Users/me") == nil)
        #expect(AgentClassifier.folderName(of: nil, home: "/Users/me") == nil)
    }

    @Test func stopsCoverTheSessionAndWhatItStarts() {
        let stopped = ["\(claude)#20"]
        let session = CallerIdentity(displayName: "Claude Code", key: claude, chain: [process(30, "otto"), process(20, "claude")], agentPID: 20)
        let other = CallerIdentity(displayName: "Claude Code", key: claude, chain: [process(31, "otto"), process(21, "claude")], agentPID: 21)
        let child = CallerIdentity(
            displayName: "Claude Code", key: claude,
            chain: [process(32, "otto"), process(22, "claude"), process(23, "zsh"), process(20, "claude")], agentPID: 22
        )
        #expect(StopRules.covers(session, stopped: stopped))
        #expect(!StopRules.covers(other, stopped: stopped))
        #expect(StopRules.covers(child, stopped: stopped))
        #expect(StopRules.covers(other, stopped: [claude]))
    }

    @Test func sessionsOfOneAgentStayApart() throws {
        var tracker = SessionTracker()
        let start = Date()
        for (index, key) in ["\(claude)#10", "\(claude)#11"].enumerated() {
            let request = RPCRequest(id: 1, method: SnapshotMethod.name, params: nil)
            let entry = try #require(ActivityDescriber.entry(
                for: request, response: RPCResponse(id: 1, result: .object([:])), agentKey: key, agentName: "Claude Code",
                instance: index == 0 ? "macos-harness" : "my-app", date: start
            ))
            tracker.record(entry)
        }
        let sessions = tracker.active(at: start)
        #expect(sessions.count == 2)
        #expect(Set(sessions.compactMap(\.instance)) == ["macos-harness", "my-app"])
        #expect(Set(sessions.map(\.kindKey)) == [claude])
    }

    @Test func onlyTheUserResetsPermissions() throws {
        let agent = AgentClassifier.identify(chain: [process(60, "otto", parent: 61), process(61, "bash", parent: 62), process(62, "claude")])
        let typed = AgentClassifier.identify(chain: [process(63, "otto", parent: 64), process(64, "bash")])
        #expect(AgentClassifier.isAgent(agent))
        #expect(!AgentClassifier.isAgent(typed))
        #expect(throws: RPCError.self) { try AgentClassifier.checkPermissionsChange(.reset, caller: agent) }
        try AgentClassifier.checkPermissionsChange(.grant, caller: agent)
        try AgentClassifier.checkPermissionsChange(.reset, caller: typed)
    }

    @Test func onlyTheUserResumesAgents() throws {
        let agent = AgentClassifier.identify(chain: [process(70, "otto", parent: 71), process(71, "claude")])
        let typed = AgentClassifier.identify(chain: [process(72, "otto", parent: 73), process(73, "bash")])
        #expect(throws: RPCError.self) { try AgentClassifier.checkResume(caller: agent) }
        try AgentClassifier.checkResume(caller: typed)
        #expect(throws: RPCError.self) { try AgentClassifier.checkOpensTalkBar(caller: agent) }
        try AgentClassifier.checkOpensTalkBar(caller: typed)
    }

    @Test func onlyTheUserOpensTheWindow() throws {
        func caller(_ parents: String...) -> CallerIdentity {
            let names = ["otto-helper"] + parents
            return AgentClassifier.identify(chain: names.enumerated().map { process(90 + Int32($0), $1, parent: 91 + Int32($0)) })
        }
        for asker in [caller("bash", "claude"), caller("otto-helper", "systemd"), caller("sh", "otto-helper", "systemd")] {
            #expect(throws: RPCError.self) { try AgentClassifier.checkOpensWindow(caller: asker) }
        }
        for asker in [caller(), caller("systemd"), caller("gnome-shell", "systemd"), caller("bash", "kitty")] { try AgentClassifier.checkOpensWindow(caller: asker) }
    }

    @Test func theCLIIsItsOwnProcessUnderBothNames() {
        for name in ["otto", "otto-dev"] {
            #expect(AgentClassifier.isOwnProcess(process(80, name)))
        }
        #expect(!AgentClassifier.isOwnProcess(process(81, "ottoman")))
    }
}
