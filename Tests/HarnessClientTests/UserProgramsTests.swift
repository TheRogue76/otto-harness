#if os(Linux)
import Foundation
@testable import HarnessClient
import Testing

/// A home folder made up for a test.
private struct FakeHome {
    let path = NSTemporaryDirectory() + "otto-programs-\(UUID().uuidString.prefix(8))"

    /// Puts a program at `place` and gives where it is.
    @discardableResult func put(_ place: String, isExecutable: Bool = true) throws -> String {
        let file = URL(fileURLWithPath: "\(path)/\(place)")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/usr/bin/env node\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: isExecutable ? 0o755 : 0o644], ofItemAtPath: file.path)
        return file.path
    }

    func remove() { try? FileManager.default.removeItem(atPath: path) }
}

struct UserProgramsTests {
    @Test(arguments: [
        ".local/bin", ".claude/local", ".npm-global/bin", ".nvm/versions/node/v24.1.0/bin", ".local/share/fnm/node-versions/v24.1.0/installation/bin",
        ".volta/bin", ".local/share/mise/installs/node/24.1.0/bin", ".local/share/mise/shims", ".bun/bin", ".local/share/pnpm", ".linuxbrew/bin", ".nix-profile/bin",
    ])
    func aProgramIsFoundHoweverItWasInstalled(folder: String) throws {
        let home = FakeHome()
        defer { home.remove() }
        let program = try home.put("\(folder)/otto-test-agent")
        #expect(UserPrograms.find("otto-test-agent", home: home.path, path: nil)?.path == program)
    }

    @Test func theUsersPathComesFirstAndTheNewestVersionNext() throws {
        let home = FakeHome()
        defer { home.remove() }
        try home.put(".nvm/versions/node/v9.0.0/bin/otto-test-agent")
        let newest = try home.put(".nvm/versions/node/v22.0.0/bin/otto-test-agent")
        try home.put(".nvm/versions/node/v24.0.0/bin/node")
        #expect(UserPrograms.find("otto-test-agent", home: home.path, path: "relative:/nowhere")?.path == newest)
        let mine = try home.put("mine/otto-test-agent")
        #expect(UserPrograms.find("otto-test-agent", home: home.path, path: "\(home.path)/mine")?.path == mine)
    }

    @Test func whatCantBeStartedIsNoProgram() throws {
        let home = FakeHome()
        defer { home.remove() }
        try home.put(".local/bin/otto-test-agent", isExecutable: false)
        try home.put(".bun/bin/otto-test-agent/file")
        #expect(UserPrograms.find("otto-test-agent", home: home.path, path: nil) == nil)
    }

    @Test func aScriptFindsItsNode() throws {
        let home = FakeHome()
        defer { home.remove() }
        let program = URL(fileURLWithPath: try home.put(".npm-global/bin/otto-test-agent"))
        try home.put(".nvm/versions/node/v22.0.0/bin/node")
        let folders = UserPrograms.path(for: program, home: home.path, path: "/nowhere").split(separator: ":").map(String.init)
        #expect(folders.first == "\(home.path)/.npm-global/bin")
        #expect(folders.contains("/usr/bin"))
        #expect(folders.contains { FileManager.default.isExecutableFile(atPath: "\($0)/node") })
    }
}
#endif
