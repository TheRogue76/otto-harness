import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinux

/// A made-up home with desktop entries, programs and processes.
private struct Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("installed-apps-\(UUID().uuidString)").resolvingSymlinksInPath().path

    var environment: [String: String] {
        ["HOME": root, "XDG_DATA_HOME": "\(root)/data", "XDG_DATA_DIRS": "\(root)/none", "PATH": "\(root)/bin", "XDG_CURRENT_DESKTOP": "GNOME"]
    }
    var processes: LinuxProcesses { LinuxProcesses(procRoot: "\(root)/proc") }
    var installed: InstalledApps { InstalledApps(environment: environment, processes: processes) }

    func remove() { try? FileManager.default.removeItem(atPath: root) }

    func program(_ name: String, script: String? = nil) throws {
        try FileManager.default.createDirectory(atPath: "\(root)/bin", withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: "\(root)/bin/\(name)", contents: Data((script ?? "ELF").utf8), attributes: [.posixPermissions: 0o755])
    }

    func entry(_ id: String, name: String, exec: String, more: String = "") throws {
        try FileManager.default.createDirectory(atPath: "\(root)/data/applications", withIntermediateDirectories: true)
        try "[Desktop Entry]\nType=Application\nName=\(name)\nExec=\(exec)\n\(more)\n"
            .write(toFile: "\(root)/data/applications/\(id).desktop", atomically: true, encoding: .utf8)
    }

    func process(_ pid: Int32, program: String, arguments: [String] = [], environment: [String] = []) throws {
        let folder = "\(root)/proc/\(pid)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: "\(folder)/exe", withDestinationPath: "\(root)/bin/\(program)")
        try Data(([program] + arguments).map { $0 + "\0" }.joined().utf8).write(to: URL(fileURLWithPath: "\(folder)/cmdline"))
        try Data(environment.map { $0 + "\0" }.joined().utf8).write(to: URL(fileURLWithPath: "\(folder)/environ"))
    }

    /// A text editor that runs under its program's name, and a calculator.
    func fill() throws {
        for name in ["quill-editor", "sums"] { try program(name) }
        try entry("org.example.TextEditor", name: "Text Editor", exec: "quill-editor %U")
        try entry("org.example.Sums", name: "Calculator", exec: "sums")
        try process(999_999_001, program: "quill-editor")
        try process(999_999_002, program: "sums")
    }

    let apps = [
        ATSPIApp(bus: ":1.1", name: "quill-editor", pid: 999_999_001), ATSPIApp(bus: ":1.2", name: "sums", pid: 999_999_002),
    ]
}

struct InstalledAppsTests {
    @Test func aRunningAppIsFoundByItsDesktopEntry() throws {
        let fixture = Fixture()
        defer { fixture.remove() }
        try fixture.fill()
        for query in ["org.example.TextEditor", "Text Editor", "texteditor", "quill-editor"] {
            #expect(try LinuxDesktop.pick(query, from: fixture.apps, installed: fixture.installed).pid == 999_999_001)
        }
        #expect(try LinuxDesktop.pick("Calculator", from: fixture.apps, installed: fixture.installed).pid == 999_999_002)
        #expect(throws: RPCError.self) { try LinuxDesktop.pick("Editor of texts", from: fixture.apps, installed: fixture.installed) }
        #expect(throws: RPCError.self) { try LinuxDesktop.pick("Text Editor", from: [fixture.apps[1]], installed: fixture.installed) }
    }

    @Test func aRuleOnAnyNameHoldsWhicheverIsUsed() async throws {
        let fixture = Fixture()
        defer { fixture.remove() }
        try fixture.fill()
        let installed = fixture.installed
        let apps = fixture.apps
        let queries = ["Text Editor", "org.example.TextEditor", "TextEditor", "quill-editor", "quill", "999999001", "\(fixture.root)/bin/quill-editor"]
        for running in [apps, []] {
            let store = PolicyStore(path: "\(fixture.root)/policy.yaml") { query in
                AppLookup.names(for: query, among: running, installed: installed, processes: fixture.processes) {
                    LinuxApps.command(for: $0, environment: fixture.environment, helperDirectory: "")
                }
            }
            for rule in ["Text Editor", "org.example.TextEditor", "quill-editor"] {
                try "blocked: [\"\(rule)\"]\n".write(toFile: store.path, atomically: true, encoding: .utf8)
                let fresh = PolicyStore(path: store.path, appNames: store.appNames)
                for query in queries where !running.isEmpty || query != "quill" {
                    #expect(await PolicyEnforcer.refusalToAct(in: query, store: fresh) != nil, "\(query) got past a rule on \(rule)")
                }
                #expect(await PolicyEnforcer.refusalToAct(in: "Calculator", store: fresh) == nil)
            }
        }
    }

    @Test func entriesOfOneProgramAreToldApartByTheirArguments() throws {
        let fixture = Fixture()
        defer { fixture.remove() }
        try fixture.program("web")
        try fixture.entry("web", name: "Web", exec: "web %U")
        try fixture.entry("web-mail", name: "Mail on the web", exec: "web --app=mail")
        try fixture.process(999_999_003, program: "web", arguments: ["--app=mail", "--quiet"])
        try fixture.process(999_999_004, program: "web")
        #expect(fixture.installed.identities(of: 999_999_003).map(\.id) == ["web-mail"])
        #expect(fixture.installed.identities(of: 999_999_004).map(\.id) == ["web"])
    }

    @Test func anInterpretedAppIsKnownByItsScript() throws {
        let fixture = Fixture()
        defer { fixture.remove() }
        try fixture.program("python3")
        try fixture.program("notes", script: "#!/usr/bin/python3\n")
        try fixture.entry("org.example.Notes", name: "Notes", exec: "env LANG=C notes")
        try fixture.entry("org.example.Shell", name: "Shell", exec: "python3")
        try fixture.process(999_999_005, program: "python3", arguments: ["-u", "\(fixture.root)/bin/notes"])
        try fixture.process(999_999_006, program: "python3", arguments: ["\(fixture.root)/bin/other"])
        #expect(fixture.installed.identities(of: 999_999_005).map(\.id) == ["org.example.Notes"])
        #expect(fixture.installed.identities(of: 999_999_006).isEmpty)
    }

    @Test func theDesktopsOwnWordCountsOnlyForTheProcessItStarted() throws {
        let fixture = Fixture()
        defer { fixture.remove() }
        try fixture.fill()
        let told = ["GIO_LAUNCHED_DESKTOP_FILE=/usr/share/applications/org.example.Sums.desktop", "GIO_LAUNCHED_DESKTOP_FILE_PID=999999007"]
        try fixture.program("other")
        try fixture.process(999_999_007, program: "other", environment: told)
        try fixture.process(999_999_008, program: "other", environment: told)
        #expect(fixture.installed.identities(of: 999_999_007).map(\.id) == ["org.example.Sums"])
        #expect(fixture.installed.identities(of: 999_999_008).isEmpty)
    }

    @Test func menusLeaveOutWhatTheyHide() throws {
        let fixture = Fixture()
        defer { fixture.remove() }
        try fixture.fill()
        try fixture.entry("hidden", name: "Hidden", exec: "sums", more: "NoDisplay=true")
        try fixture.entry("elsewhere", name: "Elsewhere", exec: "sums", more: "OnlyShowIn=KDE;")
        try fixture.entry("nothere", name: "Not here", exec: "sums", more: "NotShowIn=GNOME;")
        try fixture.entry("gone", name: "Gone", exec: "missing-program")
        #expect(Set(fixture.installed.all.filter(\.isShown).map(\.name)) == ["Text Editor", "Calculator"])
    }

    @Test func theBarKnowsWhatMenusShowAndWhichOfItRuns() throws {
        let fixture = Fixture()
        defer { fixture.remove() }
        try fixture.fill()
        try fixture.entry("hidden", name: "Hidden", exec: "sums", more: "NoDisplay=true")
        try fixture.program("homemade")
        try fixture.process(999_999_009, program: "homemade")
        let homemade = ATSPIApp(bus: ":1.3", name: "homemade", pid: 999_999_009)
        let window = CompositorWindow(pid: 999_999_009, title: "", appID: "homemade", frame: .zero, focused: true, visible: true)
        try fixture.program("otto-tower")
        try fixture.process(999_999_010, program: "otto-tower")
        let own = ATSPIApp(bus: ":1.4", name: "otto-tower", pid: 999_999_010)
        let panel = CompositorWindow(pid: 999_999_010, title: "", appID: "\(HarnessProduct.linuxAppID).Tower", frame: .zero, focused: false, visible: true)
        let known = AppLookup.known(installed: fixture.installed, running: [fixture.apps[0], homemade, own], windows: [window, panel])
        let others = CompositorWindow(pid: 999_999_010, title: "", appID: "\(HarnessProduct.linuxAppID)Dev.Tower", frame: .zero, focused: false, visible: true)
        #expect(AppLookup.known(installed: fixture.installed, running: [own], windows: [others]).contains { $0.name == "otto-tower" })
        #expect(known.map(\.name).sorted() == ["Calculator", "Text Editor", "homemade"])
        #expect(known.filter(\.isRunning).map(\.id).sorted() == ["homemade", "org.example.TextEditor"])
    }
}
