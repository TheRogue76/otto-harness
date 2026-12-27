import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

struct LinuxAskingTests {
    private static let app = AppRef(name: "Notes", bundleIdentifier: "org.example.Notes", pid: 0)
    private static let save = AskedStep(.press, label: "Save", app: app)
    private static let delete = AskedStep(.press, label: "Delete", app: app)

    private final class Count: Sendable {
        private let count = Mutex(0)
        var now: Int { count.withLock { $0 } }
        @discardableResult func add() -> Int { count.withLock { $0 += 1; return $0 } }
    }

    private static func context(after wait: Duration = .zero, _ answer: AskAnswer = .yes) -> ActionContext {
        var context = ActionContext.unattended
        context.asking = { _ in
            try? await Task.sleep(for: wait)
            return answer
        }
        return context
    }

    @Test func aQuickYesGoesOnFromWhatWasFound() async throws {
        let runs = Count()
        let done = try await LinuxAsking.freshly(Self.context(), trusted: .seconds(5)) { context in
            runs.add()
            try await context.ask(before: Self.save)
            return true
        }
        #expect(done && runs.now == 1)
    }

    @Test func aLateYesHasWhatItWasAboutFoundAgain() async throws {
        let runs = Count(), done = Count()
        try await LinuxAsking.freshly(Self.context(after: .milliseconds(40)), trusted: .milliseconds(1)) { context in
            runs.add()
            try await context.ask(before: Self.save)
            done.add()
        }
        #expect(runs.now == 2)
        #expect(done.now == 1)
    }

    @Test func aLateYesIsForNoOtherStep() async {
        let runs = Count(), done = Count()
        let error = await #expect(throws: RPCError.self) {
            try await LinuxAsking.freshly(Self.context(after: .milliseconds(40)), trusted: .milliseconds(1)) { context in
                try await context.ask(before: runs.add() == 1 ? Self.save : Self.delete)
                done.add()
            }
        }
        #expect(error?.message.contains("had changed by then") == true)
        #expect(done.now == 0)
    }

    @Test func aNoEndsItHoweverLateItIs() async {
        let runs = Count()
        let error = await #expect(throws: RPCError.self) {
            try await LinuxAsking.freshly(Self.context(after: .milliseconds(40), .no), trusted: .milliseconds(1)) { context in
                runs.add()
                try await context.ask(before: Self.save)
            }
        }
        #expect(error?.code == RPCErrorCode.declined)
        #expect(runs.now == 1)
    }

    @Test func chordsAreWrittenOneWay() throws {
        for (said, written) in [
            ("ctrl+return", "ctrl+enter"), ("cmd+return", "ctrl+enter"), ("shift+enter", "shift+enter"), ("delete", "backspace"), ("backspace", "backspace"),
            ("forwarddelete", "delete"), ("ctrl+shift+s", "ctrl+shift+s"),
        ] {
            #expect(try LinuxDesktop.written(KeyChord.parse(said)) == written, "\(said)")
        }
    }

    @Test func aClickIsOnTheControlDrawnLastThere() {
        let button = RawNode(role: "AXButton", title: "Send", actions: ["AXPress"], frame: CGRect(x: 10, y: 10, width: 40, height: 20))
        let text = RawNode(role: "AXStaticText", value: "Send", frame: CGRect(x: 12, y: 12, width: 20, height: 10))
        let group = RawNode(role: "AXGroup", title: "Message", frame: CGRect(x: 0, y: 0, width: 200, height: 100), children: [button, text])
        let window = RawNode(role: "AXWindow", title: "Chat", frame: CGRect(x: 0, y: 0, width: 200, height: 100), children: [group])
        #expect(LinuxDesktop.control(at: CGPoint(x: 15, y: 15), in: window)?.title == "Send")
        #expect(LinuxDesktop.control(at: CGPoint(x: 150, y: 80), in: window)?.title == "Message")
        #expect(LinuxDesktop.control(at: CGPoint(x: 300, y: 80), in: window) == nil)
    }

    @Test func theInnermostElementWithTheFocusHasTheKeys() {
        var field = RawNode(role: "AXTextField", title: "To")
        field.focused = true
        var pane = RawNode(role: "AXGroup", title: "Pane", children: [RawNode(role: "AXTextField", title: "From"), field])
        pane.focused = true
        #expect(LinuxDesktop.deepestFocus(in: RawNode(role: "AXWindow", children: [pane]))?.title == "To")
        #expect(LinuxDesktop.deepestFocus(in: RawNode(role: "AXWindow")) == nil)
    }

    @Test func anAppGoesByItsIDAndItsWindowsInLowerCase() {
        let names = LinuxAsking.names(of: Self.app, windowID: "Org.Example.Window", installed: InstalledApps(environment: [:]))
        #expect(names == ["notes", "org.example.notes", "org.example.window"])
    }

    @Test func openingIsAskedAboutByWhatIsOpened() {
        #expect(LinuxOpening.question(opening: [], with: "Notes") == "Open Notes?")
        #expect(LinuxOpening.question(opening: ["a.txt"], with: "Notes") == "Open “a.txt” with Notes?")
        #expect(LinuxOpening.question(opening: ["a.txt", "b.txt", "c.txt"], with: "Notes") == "Open “a.txt” and 2 more with Notes?")
    }

    @Test func aMenuThatHasNoItemsYetHasToBePressedOpen() {
        let item = RawNode(role: "AXMenuItem", title: "New", actions: ["AXPress"])
        let full = RawNode(role: "AXMenu", title: "File", children: [item])
        #expect(!LinuxDesktop.opensOnlyWithAPress(.init(node: full, isButton: false)))
        #expect(LinuxDesktop.opensOnlyWithAPress(.init(node: RawNode(role: "AXMenu", title: "File"), isButton: false)))
        #expect(LinuxDesktop.opensOnlyWithAPress(.init(node: RawNode(role: "AXButton", title: "More"), isButton: true)))
    }

    @Test func aDryRunAsksTheDesktopForNothing() throws {
        try LinuxDryRun.check()
        LinuxDryRun.$isOn.withValue(true) {
            #expect(throws: RPCError.self) { try LinuxDryRun.check() }
        }
    }
}
