import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct LaunchWindowChoiceTests {
    private let browser = AppRef(name: "Browser", bundleIdentifier: nil, pid: 7)

    private func window(_ id: UInt32, _ title: String = "Page", active: Bool = false, tabs: Int? = nil) -> LaunchWindow {
        LaunchWindow(id: id, title: title, isActive: active, tabs: tabs)
    }

    private func placed(_ title: String, focused: Bool) -> CompositorWindow {
        CompositorWindow(pid: 7, title: title, frame: .zero, focused: focused, visible: true)
    }

    @Test func aTabGoesInTheOnlyWindowOrTheActiveOne() throws {
        #expect(try LaunchWindow.choose(among: [window(1)], named: nil, of: browser) == .one(window(1)))
        #expect(try LaunchWindow.choose(among: [window(1), window(2, active: true)], named: nil, of: browser) == .one(window(2, active: true)))
        #expect(try LaunchWindow.choose(among: [window(1), window(2)], named: nil, of: browser) == .any([window(1), window(2)]))
    }

    @Test func aNamedWindowMustBeTheOneTheTabGoesIn() throws {
        #expect(try LaunchWindow.choose(among: [window(1), window(2, active: true)], named: 2, of: browser) == .one(window(2, active: true)))
        for windows in [[window(1), window(2, active: true)], [window(1, "One"), window(2, "Two")]] {
            let error = #expect(throws: RPCError.self) { try LaunchWindow.choose(among: windows, named: 1, of: browser) }
            #expect(error?.message.contains("window activate") == true)
        }
        let error = #expect(throws: RPCError.self) { try LaunchWindow.choose(among: [window(1)], named: 9, of: browser) }
        #expect(error?.code == RPCErrorCode.notFound)
    }

    @Test func windowsOfOneTitleCantBeToldApart() {
        let same = #expect(throws: RPCError.self) { try LaunchWindow.choose(among: [window(1, "Inbox"), window(2, "Inbox")], named: 1, of: browser) }
        #expect(same?.message.contains("several of its windows are called “Inbox”") == true)
        let other = #expect(throws: RPCError.self) { try LaunchWindow.choose(among: [window(1, "Inbox"), window(2, "Inbox"), window(3, "News", active: true)], named: 1, of: browser) }
        #expect(other?.message.contains("window activate") == true)
    }

    @Test func theCompositorSaysWhichWindowIsActive() {
        let windows = [window(1, "One - Browser - Work", active: true), window(2, "Two - Browser"), window(3, "Two - Browser")]
        #expect(LaunchWindow.activated(windows, by: [placed("Two - Browser", focused: false), placed("One - Browser", focused: true)]).map(\.isActive) == [true, false, false])
        #expect(!LaunchWindow.activated(windows, by: [placed("Two - Browser", focused: true)]).contains { $0.isActive })
        #expect(!LaunchWindow.activated(windows, by: []).contains { $0.isActive })
    }

    @Test func whatChangedSaysWhereItOpened() {
        let before = [window(1, "One"), window(2, "Two")]
        #expect(LaunchWindow.landed(before: before, after: [window(1, "One"), window(2, "New")])?.id == 2)
        #expect(LaunchWindow.landed(before: before, after: [window(1, "Other"), window(2, "Two"), window(3, "New")])?.id == 3)
        #expect(LaunchWindow.landed(before: before, after: [window(1, "Other"), window(2, "New")]) == nil)
        #expect(LaunchWindow.landed(before: before, after: before) == nil)
        #expect(LaunchWindow.landed(before: [window(1, tabs: 2), window(2, tabs: 1)], after: [window(1, "Other", tabs: 2), window(2, tabs: 2)])?.id == 2)
    }

    @Test func dialogsAndPopupsTakeNoTabs() {
        func item(_ name: String, role: UInt32, active: Bool = false) -> ATSPIItem {
            ATSPIItem(
                path: "/\(name)", parent: ATSPI.root, index: 0, childCount: 0, interfaces: [], name: name, role: role, description: "",
                states: ATSPIStates(words: [active ? 2 : 0]), children: nil
            )
        }
        let windows = LaunchWindow.windows([item("Page", role: 23, active: true), item("Save?", role: 16), item("", role: 23)], bus: ":1.1")
        #expect(windows == [LaunchWindow(id: LinuxDesktop.windowID(bus: ":1.1", path: "/Page"), title: "Page", isActive: true)])
    }

    @Test func aWindowWithAProfileInItsTitleIsTheOneWithTheRestOfIt() {
        let windows = [placed("Mail - Browser", focused: true), placed("News - Browser", focused: false)]
        #expect(Compositors.match(windows, pid: 7, title: "News - Browser - Work")?.title == "News - Browser")
        #expect(Compositors.match(windows, pid: 7, title: "News - Browser (Private)")?.title == "News - Browser")
        #expect(Compositors.match(windows, pid: 7, title: "Other")?.title == "Mail - Browser")
    }
}

struct LaunchTargetTests {
    private let processes = LinuxProcesses()

    private func app(_ name: String, pid: pid_t) -> ATSPIApp {
        ATSPIApp(bus: ":1.\(pid)", name: name, pid: pid)
    }

    @Test func anAppIsKnownByThePathOfItsProgram() throws {
        let program = try #require(processes.program(of: getpid()))
        let mine = app("mine", pid: getpid())
        #expect(try LaunchTarget.pick(program, from: [app("other", pid: 1), mine]) == mine)
        #expect(throws: RPCError.self) { try LaunchTarget.pick("/usr/bin/something-else", from: [mine]) }
        #expect(try LaunchTarget.pick(" \(getpid()) ", from: [mine]) == mine)
        #expect(throws: RPCError.self) { try LaunchTarget.pick("999999999", from: [app("App 999999999", pid: getpid())]) }
        #expect(LaunchTarget.copies(of: mine, among: [mine, app("mine", pid: 1), app("other", pid: getpid())]) == [getpid()])
    }

    @Test func aRunningAppIsStartedAgainByWhatLeadsToIt() throws {
        let program = try #require(processes.program(of: getpid()))
        let mine = app("mine", pid: getpid())
        func command(_ found: [String: LinuxApps.Command]) -> LinuxApps.Command? { LaunchTarget.command(for: mine, named: "Mine", find: { found[$0] }) }
        let itself = LinuxApps.Command(executable: program, arguments: ["--quiet"])
        let other = LinuxApps.Command(executable: "/bin/true", arguments: [])
        #expect(command(["Mine": other, "mine": itself]) == itself)
        #expect(command(["Mine": other]) == LinuxApps.Command(executable: program, arguments: []))
        let sandboxed = LinuxApps.Command(executable: "/usr/bin/env", arguments: ["x"])
        #expect(command(["Mine": sandboxed]) == sandboxed)
    }

    @Test func aFileIsNeverGivenToAnInterpreter() {
        for name in ["python3.12", "node", "gjs-console", "/usr/bin/bash", "electron37"] { #expect(LaunchTarget.isInterpreter(name)) }
        for name in ["gnome-text-editor", "shotwell", "nodes", "/usr/bin/javaws-editor"] { #expect(!LaunchTarget.isInterpreter(name)) }
    }
}

struct LinuxDeparturesTests {
    @Test func anAppAskedToQuitCountsAsClosingForAWhile() {
        let departures = LinuxDepartures()
        let now = Date()
        departures.note(77, at: now)
        #expect(departures.isAsked(77, now: now.addingTimeInterval(1)) && !departures.isAsked(78, now: now))
        #expect(!departures.isAsked(77, now: now.addingTimeInterval(LinuxDepartures.memory + 1)))
    }

    @Test func anAppThatEndedHasLeftAndOneThatRunsHasNot() async throws {
        let departures = LinuxDepartures()
        #expect(try await departures.hasLeft(999_999_999, context: .unattended))
        #expect(try await !departures.hasLeft(getpid(), context: .unattended))
        departures.note(getpid())
        #expect(try await !departures.hasLeft(getpid(), patience: 0.1, context: .unattended))
        let stopped = ActionContext(owner: "a#1", ownerName: "A") { true }
        await #expect(throws: RPCError.self) { try await departures.hasLeft(getpid(), context: stopped) }
    }

    @Test func aProcessThatEndedIsRememberedWithWhatStartsIt() {
        let departures = LinuxDepartures()
        let app = AppRef(name: "Browser", bundleIdentifier: nil, pid: 999_999_998)
        let command = LinuxApps.Command(executable: "/usr/bin/browser", arguments: ["--profile", "/p"])
        departures.remember(app, command: command)
        departures.remember(app)
        departures.remember(AppRef(name: ":1.4", bundleIdentifier: nil, pid: app.pid))
        #expect(departures.past(app.pid) == LinuxDepartures.Past(app: app, command: command))
        #expect(departures.past(999_999_997) == nil)
    }

    @Test func optionsThatDoNothingAreSaid() {
        let dark = LaunchMethod.Params(app: "Notes", activate: true, appearance: "dark", locale: "fr_FR")
        #expect(LinuxApps.notApplied(dark, isRunning: false).map(\.message) == ["appearance, locale do nothing on Linux; apps go by their own settings or what env= gives them."])
        #expect(LinuxApps.notApplied(dark, isRunning: true).count == 2)
        #expect(LinuxApps.notApplied(LaunchMethod.Params(app: "Notes"), isRunning: true).isEmpty)
    }
}

struct SpawnedProcessTests {
    @Test func tellsWhatAProcessEndedWith() async throws {
        let failed = try Spawn.app("/bin/sh", arguments: ["-c", "exit 3"], environment: [:])
        #expect(await failed.wait(timeout: .seconds(5)) && failed.exitCode == 3)
        let ended = try Spawn.app("/bin/sh", arguments: ["-c", "sleep 60 & wait"], environment: ["PATH": "/usr/bin:/bin"])
        #expect(ended.exitCode == nil)
        await ended.end()
        #expect(ended.exitCode == 128 + SIGTERM)
    }
}
