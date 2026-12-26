import Foundation
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct LinuxBrowserTests {
    /// A made-up `/proc` with one process, and a folder for profiles beside it.
    private struct Computer {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("linux-browser-\(UUID().uuidString)").path
        let pid: pid_t = 4242
        var processes: LinuxProcesses { LinuxProcesses(procRoot: "\(root)/proc") }
        var process: String { "\(root)/proc/\(pid)" }

        init(program: String, open: [String], label: String = "unconfined") throws {
            for folder in ["\(process)/fd", "\(process)/attr", "\(process)/root"] {
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            }
            try link("\(process)/exe", to: program)
            for (number, path) in open.enumerated() { try link("\(process)/fd/\(number)", to: path.replacingOccurrences(of: "~", with: root)) }
            try label.write(toFile: "\(process)/attr/current", atomically: true, encoding: .utf8)
        }

        func link(_ path: String, to target: String) throws {
            try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: target)
        }

        func lock(_ profile: String, by pid: pid_t) throws {
            try FileManager.default.createDirectory(atPath: "\(root)/\(profile)", withIntermediateDirectories: true)
            try link("\(root)/\(profile)/SingletonLock", to: "my-computer-\(pid)")
        }

        func remove() { try? FileManager.default.removeItem(atPath: root) }
    }

    @Test func knowsChromesProfileByTheLockAboveItsOpenFiles() throws {
        let computer = try Computer(program: "/opt/google/chrome/chrome (deleted)", open: ["socket:[1]", "/dev/null", "~/other/notes", "~/my prof/Default/History"])
        defer { computer.remove() }
        try computer.lock("other", by: 77)
        #expect(throws: RPCError.self) { try LinuxBrowser.running(computer.pid, name: "Chrome", processes: computer.processes) }
        try computer.lock("my prof", by: computer.pid)
        let browser = try #require(try LinuxBrowser.running(computer.pid, name: "Chrome", processes: computer.processes))
        #expect(browser == LinuxBrowser(engine: .chromium, program: "/opt/google/chrome/chrome", profile: "\(computer.root)/my prof"))
        #expect(browser.commands(opening: ["https://example.com/?a=b", "/tmp/a b#c.html"]).map(\.arguments) == [
            ["--user-data-dir=\(computer.root)/my prof", "https://example.com/?a=b", "file:///tmp/a%20b%23c.html"],
        ])
    }

    @Test func knowsFirefoxesProfileByItsLock() throws {
        let computer = try Computer(program: "/usr/lib/firefox/firefox", open: ["~/ff/places.sqlite", "~/ff/.parentlock"])
        defer { computer.remove() }
        let browser = try #require(try LinuxBrowser.running(computer.pid, name: "Firefox", processes: computer.processes))
        #expect(browser.profile == "\(computer.root)/ff" && browser.command.arguments == ["--profile", "\(computer.root)/ff"])
        #expect(browser.commands(opening: ["https://a.example", "https://b.example"]).map(\.arguments.last) == ["https://a.example", "https://b.example"])
    }

    @Test func aBrowserInASandboxIsRefusedAndAnotherAppIsNone() throws {
        let snap = try Computer(program: "/snap/firefox/1/firefox", open: ["~/ff/.parentlock"], label: "snap.firefox.firefox (enforce)\n")
        let flatpak = try Computer(program: "/app/firefox/firefox", open: ["~/ff/.parentlock"])
        let editor = try Computer(program: "/usr/bin/gnome-text-editor", open: [])
        defer { for computer in [snap, flatpak, editor] { computer.remove() } }
        try "".write(toFile: "\(flatpak.process)/root/.flatpak-info", atomically: true, encoding: .utf8)
        for (computer, name) in [(snap, "snap"), (flatpak, "Flatpak")] {
            let error = #expect(throws: RPCError.self) { try LinuxBrowser.running(computer.pid, name: "Firefox", processes: computer.processes) }
            #expect(error?.message.contains("\(name)'s sandbox") == true)
        }
        #expect(try LinuxBrowser.running(editor.pid, name: "Text Editor", processes: editor.processes) == nil)
    }

    @Test func aCommandGetsTheAppsOwnVariablesUnlessItWroteOverThem() throws {
        let computer = try Computer(program: "/usr/bin/app", open: [])
        defer { computer.remove() }
        let own = ["HOME": "/own", "DESKTOP_STARTUP_ID": "x"]
        try "     ".write(toFile: "\(computer.process)/environ", atomically: true, encoding: .utf8)
        #expect(computer.processes.environmentForCommand(of: computer.pid, own: own) == ["HOME": "/own"])
        try "HOME=/its\0XDG_ACTIVATION_TOKEN=t\0A=b\0".write(toFile: "\(computer.process)/environ", atomically: true, encoding: .utf8)
        #expect(computer.processes.environmentForCommand(of: computer.pid, own: own) == ["HOME": "/its", "A": "b"])
    }
}
