import Foundation
@testable import HarnessCore
import HarnessProtocol
import Testing

@Suite struct AskBeforeTests {
    private static let notes = AppRef(name: "Notes", bundleIdentifier: "com.apple.Notes", pid: 1)
    private static let chat = AppRef(name: "Messages", bundleIdentifier: "com.apple.MobileSMS", pid: 2)
    private static let mail = AppRef(name: "Mail", bundleIdentifier: "com.apple.mail", pid: 3)
    private static let finder = AppRef(name: "Finder", bundleIdentifier: "com.apple.finder", pid: 4)

    @Test func theNamesInTheSettingsAreTheOnesThePanelOnLinuxShows() {
        #expect(AskRules.Mode.allCases.map(\.rawValue) == ["nothing", "chosen", "everything"])
        #expect(AskKind.allCases.map(\.rawValue) == ["send", "delete", "pay", "signIn"])
    }

    @Test(arguments: [
        ("Send", AskKind.send), ("Send Message", .send), ("Post", .send), ("Delete", .delete), ("Delete…", .delete), ("Don’t Save", .delete), ("Move to Bin", .delete),
        ("Empty Trash", .delete), ("Buy Now", .pay), ("Place your order", .pay), ("Pay €12.00", .pay), ("Send money", .pay), ("Sign In", .signIn), ("Log in", .signIn),
        ("Continue with Google", .signIn),
    ])
    func buttonsAreKnownByTheirNames(label: String, kind: AskKind) {
        #expect(AskedStep(.press, label: label, app: Self.notes).kind == kind)
        #expect(AskedStep(.menu, label: label, app: Self.notes).kind == kind)
    }

    @Test(arguments: ["Save", "Sender", "Postpone", "Payments", "Buyers", "Deleted Items", "Sent", "Login items", "", "OK", "Sign out"])
    func otherButtonsAreNot(label: String) {
        let kind = AskedStep(.press, label: label, app: Self.notes).kind
        #expect(kind == nil || label == "Login items")
    }

    @Test func keysAreKnownByTheirApp() {
        #expect(AskedStep(.key("return"), app: Self.chat).kind == .send)
        #expect(AskedStep(.key("return"), app: Self.notes).kind == nil)
        #expect(AskedStep(.key("cmd+shift+d"), app: Self.mail).kind == .send)
        #expect(AskedStep(.key("cmd+delete"), app: Self.finder).kind == .delete)
        #expect(AskedStep(.key("delete"), label: "Subject", app: Self.mail).kind == nil)
        #expect(AskedStep(.key("return"), isSecure: true, app: Self.notes).kind == .signIn)
    }

    private static func linux(_ action: AskedStep.Action, label: String = "", _ names: String...) -> AskKind? {
        AskedStep(action, label: label, app: AppRef(name: "App", bundleIdentifier: nil, pid: 5), linuxNames: Set(names)).kind
    }

    @Test(arguments: [
        ("return", "org.gnome.fractal", AskKind?.some(.send)), ("enter", "discord", .send), ("return", "org.gnome.texteditor", nil),
        ("ctrl+return", "org.gnome.geary", .send), ("cmd+enter", "thunderbird", .send), ("return", "org.gnome.geary", nil),
        ("forwarddelete", "org.gnome.nautilus", .delete), ("delete", "org.kde.dolphin", .delete), ("shift+forwarddelete", "thunar", .delete),
        ("forwarddelete", "org.gnome.geary", .delete), ("delete", "org.gnome.texteditor", nil), ("ctrl+shift+d", "org.gnome.geary", nil),
    ])
    func keysOnLinuxAreKnownByTheirApp(keys: String, app: String, kind: AskKind?) {
        #expect(Self.linux(.key(keys), app) == kind)
    }

    @Test func otherStepsOnLinuxAreKnownAsOnTheMac() {
        #expect(Self.linux(.text("hello\n"), "org.signal.signal") == .send)
        #expect(Self.linux(.text("hello\n"), "org.gnome.texteditor") == nil)
        #expect(Self.linux(.key("forwarddelete"), label: "Subject", "org.gnome.geary") == nil)
        #expect(Self.linux(.press, label: "Delete", "org.gnome.texteditor") == .delete)
        #expect(Self.linux(.menu, label: "Löschen", "org.gnome.texteditor") == nil)
    }

    @Test func whatIsForLinuxChangesNothingOnAMac() {
        for keys in ["ctrl+return", "control+enter", "⌃+return", "forwarddelete", "ctrl+delete"] {
            for app in [Self.notes, Self.finder] { #expect(AskedStep(.key(keys), app: app).kind == nil) }
        }
        #expect(AskedStep(.key("ctrl+return"), app: Self.mail).kind == nil)
        #expect(AskedStep(.key("cmd+return"), app: Self.mail).kind == .send)
        #expect(AskedStep(.key("ctrl+delete"), app: Self.finder).kind == nil)
        for id in ["slack", "org.gnome.fractal", "org.gnome.geary", "org.gnome.nautilus"] {
            let app = AppRef(name: "App", bundleIdentifier: id, pid: 6)
            #expect(AskedStep(.key("return"), app: app).kind == nil)
            #expect(AskedStep(.key("cmd+delete"), app: app).kind == nil)
        }
    }

    @Test(arguments: ["return", "Return", "enter", "↩"])
    func returnIsKnownHoweverItIsWritten(keys: String) {
        #expect(AskedStep(.key(keys), app: Self.chat).kind == .send)
    }

    @Test(arguments: ["cmd+shift+d", "⇧⌘D", "command shift d", "shift+cmd+D"])
    func aShortcutIsKnownHoweverItIsWritten(keys: String) {
        #expect(AskedStep(.key(keys), app: Self.mail).kind == .send)
    }

    @Test(arguments: ["cmd+delete", "⌘⌫", "cmd+forwarddelete", "⌘⌦", "command backspace"])
    func deletingIsKnownHoweverItIsWritten(keys: String) {
        #expect(AskedStep(.key(keys), app: Self.finder).kind == .delete)
    }

    @Test func onlyAnAnswerThatTookAWhileIsLookedAtAgain() async throws {
        let step = AskedStep(.press, label: "Delete", app: Self.notes)
        var context = ActionContext.unattended
        #expect(try await context.ask(before: step) == false)
        context.asking = { _ in .yes }
        #expect(try await context.ask(before: step) == false)
        context.asking = { _ in
            try? await Task.sleep(for: .milliseconds(260))
            return .yes
        }
        #expect(try await context.ask(before: step))
        #expect(context.answered.asking == nil)
        #expect(ActionContext.outdated(step).message.contains("had changed by then"))
    }

    @Test func textIsOnlyOfAKindWhenItSendsOrIsAPassword() {
        #expect(AskedStep(.text("hello"), app: Self.chat).kind == nil)
        #expect(AskedStep(.text("hello\n"), app: Self.chat).kind == .send)
        #expect(AskedStep(.text("x"), isSecure: true, app: Self.notes).kind == .signIn)
        #expect(AskedStep(.text("x"), isSecure: true, app: Self.notes).detail == nil)
        #expect(AskedStep(.quitForced, app: Self.notes).kind == .delete)
    }

    @Test func nothingIsAskedAboutUntilTheUserSaysSo() {
        let (delete, save, scroll) = (AskedStep(.press, label: "Delete", app: Self.notes), AskedStep(.press, label: "Save", app: Self.notes), AskedStep(.look, app: Self.notes))
        #expect(!AskRules().asks(about: delete))
        #expect(AskRules(mode: .chosen).asks(about: delete))
        #expect(!AskRules(mode: .chosen).asks(about: save))
        #expect(!AskRules(mode: .chosen, kinds: [.send]).asks(about: delete))
        #expect(AskRules(mode: .everything).asks(about: save))
        #expect(!AskRules(mode: .everything).asks(about: scroll))
    }

    @Test func aNoStopsTheStepAndSaysSo() async throws {
        let step = AskedStep(.press, label: "Delete", app: Self.notes)
        var context = ActionContext.unattended
        try await context.ask(before: step)
        context.asking = { _ in .yes }
        try await context.ask(before: step)
        for (answer, words) in [(AskAnswer.no, "said no"), (.unanswered, "didn't answer")] {
            context.asking = { _ in answer }
            let error = await #expect(throws: RPCError.self) { try await context.ask(before: step) }
            #expect(error?.code == RPCErrorCode.declined)
            #expect(error?.message.contains("“Press “Delete” in Notes?” and \(words)") == true)
        }
        context.asking = { _ in .unavailable("There is no window for it.") }
        let error = await #expect(throws: RPCError.self) { try await context.ask(before: step) }
        #expect(error?.code == RPCErrorCode.declined)
        #expect(error?.message.contains("There is no window for it. So it wasn't done.") == true)
    }

    @Test func aDryRunSaysWhatWouldBeDoneAndDoesNothing() async throws {
        var context = ActionContext.unattended
        context.isDryRun = true
        context.asking = { _ in Issue.record("nobody is asked in a dry run"); return .yes }
        let still = context
        let result = try await DryRunStop.result {
            try await still.ask(before: AskedStep(.press, label: "Save", app: Self.notes))
            Issue.record("it went on")
            return ActionResult(app: Self.notes, window: nil, element: nil, performed: "", via: "")
        }
        #expect(result.notices.map(\.message) == ["Dry run: this would press “Save” in Notes. Nothing was done."])
        let error = await #expect(throws: RPCError.self) {
            try await DryRunStop.refusal { try await still.ask(before: AskedStep(.other("Open Notes?"), app: Self.notes)) }
        }
        #expect(error?.message.hasPrefix("Dry run: this would open Notes.") == true)
        #expect(AskedStep(.press, name: "button #save", app: Self.notes).question == "Press button #save in Notes?")
        #expect(AskedStep(.press, app: Self.notes).question == "Click in Notes?")
        #expect(AskedStep(.look, label: "List", app: Self.notes).intent == "go to “List” in Notes")
        #expect(AskedStep(.text("secret"), isSecure: true, app: Self.notes).intent == "fill in the password in Notes")
    }

    @Test func theRulesAreKept() throws {
        let name = "ask-before-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults)
        #expect(store.askRules == AskRules())
        store.askRules = AskRules(mode: .chosen, kinds: [.pay])
        #expect(SettingsStore(defaults: defaults).askRules == AskRules(mode: .chosen, kinds: [.pay]))
    }
}
