import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

private func command(_ line: String) -> Lines.Command? {
    if case .command(let command) = Lines.parse(line) { return command }
    return nil
}

private func problem(_ line: String) -> String? {
    if case .problem(let message) = Lines.parse(line) { return message }
    return nil
}

private let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1)
private let window = WindowInfo(
    id: 7, app: app, title: "Fixture", frame: Rect(x: 0, y: 0, width: 400, height: 300), onScreen: true, minimized: false,
    focused: true, main: true, subrole: nil, hasSheet: false
)

private func text(_ ref: String, _ label: String) -> UINode {
    UINode(ref: ref, role: "AXStaticText", label: label)
}

private func changed(_ ref: String, from: String, to: String) -> UIChange {
    UIChange(kind: "changed", node: UINode(ref: ref, role: "AXStaticText", value: to), before: UINode(ref: ref, role: "AXStaticText", value: from))
}

private func action(changes: [UIChange] = [], more: Int = 0, notices: [Notice] = []) -> ActionResult {
    ActionResult(app: app, window: nil, element: nil, performed: "pressed", via: "AX", changes: changes, moreChanges: more, notices: notices)
}

private func snapshot(_ root: UINode, notices: [Notice] = []) -> SnapshotMethod.Result {
    SnapshotMethod.Result(window: window, root: root, notices: notices, shownCount: 0, readCount: 0, milliseconds: 1)
}

@Suite struct LineParsingTests {
    @Test func blankLinesAreBlank() {
        for line in ["", "   ", "\r", " \t \r"] {
            #expect(Lines.parse(line) == .blank)
        }
    }

    @Test func everyCommandForm() {
        #expect(command("look") == .look(nil))
        #expect(command("look e4") == .look(.ref("e4")))
        #expect(command("press e12") == .act(.press, element: .ref("e12"), text: nil))
        #expect(command("  PRESS \"Save\"\r") == .act(.press, element: .label("Save"), text: nil))
        #expect(command("select k7") == .act(.select, element: .ref("k7"), text: nil))
        #expect(command("set e3 hello world") == .act(.setValue, element: .ref("e3"), text: "hello world"))
        #expect(command("set \"Name\" Ada") == .act(.setValue, element: .label("Name"), text: "Ada"))
        #expect(command("set e3 \"\"") == .act(.setValue, element: .ref("e3"), text: ""))
        #expect(command("type hello") == .act(.type, element: nil, text: "hello"))
        #expect(command("key  cmd+s ") == .act(.key, element: nil, text: "cmd+s"))
        #expect(command("menu File > Save As…") == .menu(["File", "Save As…"]))
        #expect(command("read e9") == .read(.ref("e9")))
        #expect(command("read \"Notes\"") == .read(.label("Notes")))
        #expect(command("wait Saved") == .waitFor(.label("Saved")))
        #expect(command("wait") == .waitUntilSettled)
        #expect(command("Wait") == .waitUntilSettled)
    }

    @Test func anUnquotedElementThatIsntARefIsALabel() {
        #expect(command("press Increment") == .act(.press, element: .label("Increment"), text: nil))
        #expect(command("press  Save As…  ") == .act(.press, element: .label("Save As…"), text: nil))
        #expect(command("select Row 3") == .act(.select, element: .label("Row 3"), text: nil))
        #expect(command("read Body text") == .read(.label("Body text")))
    }

    @Test func labelsUnescapeQuotesAndBackslashes() {
        #expect(command(#"press "Say \"hi\"""#) == .act(.press, element: .label(#"Say "hi""#), text: nil))
        #expect(command(#"press "a\\b\n""#) == .act(.press, element: .label(#"a\b\n"#), text: nil))
    }

    @Test func theTextRules() {
        #expect(command("type  two spaces") == .act(.type, element: nil, text: " two spaces"))
        #expect(command("type trailing ") == .act(.type, element: nil, text: "trailing "))
        #expect(command(#"type " padded ""#) == .act(.type, element: nil, text: " padded "))
        #expect(command(#"type "line\nnext\tcell""#) == .act(.type, element: nil, text: "line\nnext\tcell"))
        #expect(command(#"type "say \"hi\" \\ done""#) == .act(.type, element: nil, text: #"say "hi" \ done"#))
        #expect(command(#"type C:\path\x"#) == .act(.type, element: nil, text: #"C:\path\x"#))
        #expect(command(#"type "\"""#) == .act(.type, element: nil, text: "\""))
        #expect(command(#"set e3 "a\nb""#) == .act(.setValue, element: .ref("e3"), text: "a\nb"))
        #expect(command(#"wait "Saved ""#) == .waitFor(.label("Saved ")))
    }

    @Test func aTextWhoseQuoteNothingClosesIsRefused() {
        for line in [
            #"type "Dear all,"#, #"paste "Dear all,"#, #"set "Name" "Ada"#, #"set e3 "Ada"#, #"select "Size" "La"#, #"choose-file "~/a.txt"#, #"find "To"#, #"find ocr "To"#,
            #"type real "Dear"#, #"device pasteboard set "Dear"#, #"type ""#,
        ] {
            #expect(problem(line)?.contains(#"write a line break inside the quotes as \n, and a quote that belongs to the text as \""#) == true, "\(line)")
        }
        #expect(command("paste \"Dear all,\nquit\nthanks\"") == .act(.paste, element: nil, text: "Dear all,\nquit\nthanks"))
        #expect(command(#"type 5" pipe"#) == .act(.type, element: nil, text: #"5" pipe"#))
        #expect(command(#"type "a" and "b""#) == .act(.type, element: nil, text: #""a" and "b""#))
    }

    @Test func everyProblem() {
        #expect(problem("press") == "press needs an element: \(Lines.elementNeeded)")
        #expect(problem("select   ") == "select needs an element: \(Lines.elementNeeded)")
        #expect(problem("read") == "read needs an element: \(Lines.elementNeeded)")
        #expect(problem("press \"Save") == "press needs a closing double quote after the label")
        #expect(problem("press \"Save\" now") == "press takes one element; nothing goes after the label's closing quote")
        #expect(problem("press e12 now") == "press takes one element; nothing goes after e12")
        #expect(problem("set e3") == "set needs a value after the element, like set \"Name\" hello or set \"Wi-Fi\" on, or set \"Name\" \"\" to empty it")
        #expect(problem("set e3 ") == "set needs a value after the element, like set \"Name\" hello or set \"Wi-Fi\" on, or set \"Name\" \"\" to empty it")
        #expect(problem("set Name Ada") == "set needs an element first, \(Lines.elementNeeded), then the value")
        #expect(problem("set") == "set needs an element first, \(Lines.elementNeeded), then the value")
        #expect(problem("set \"Name") == "set needs a closing double quote after the label")
        #expect(problem("type") == "type needs the text to type, like type hello")
        #expect(problem("type ") == "type needs the text to type, like type hello")
        #expect(problem("key")?.hasPrefix("key needs a key or shortcut, like return or ") == true)
        #expect(problem("menu") == "menu needs menu titles separated by >, like menu File > Save; a title that holds > goes in double quotes")
        #expect(problem("menu File >") == "menu needs menu titles separated by >, like menu File > Save; a title that holds > goes in double quotes")
        #expect(problem("menu > Save") == "menu needs menu titles separated by >, like menu File > Save; a title that holds > goes in double quotes")
        #expect(problem("wait \"\"") == "wait needs the text to wait for, like wait Saved")
    }

    @Test func aKeyAfterPressIsAPressOfAKey() {
        for word in ["tab", "Return", "ENTER", "escape", "esc", "cmd+s", "Ctrl+Shift+T"] {
            #expect(command("press \(word)") == .pressKey(word))
        }
        #expect(Lines.keyRefusal("tab") == "tab is a key: write key tab, or press \"tab\" for an element with that label")
        #expect(problem("press y2747 return") == "press takes one element; nothing goes after y2747")
        #expect(command("press Delete") == .act(.press, element: .label("Delete"), text: nil))
        #expect(command("press \"tab\"") == .act(.press, element: .label("tab"), text: nil))
        #expect(command("press C++") == .act(.press, element: .label("C++"), text: nil))
        #expect(command("select tab") == .act(.select, element: .label("tab"), text: nil))
    }

    @Test func angleBracketsAreForgiven() {
        #expect(command("menu <Format>") == .menu(["Format"]))
        #expect(command("menu <Format > Make Plain Text>") == .menu(["Format", "Make Plain Text"]))
        #expect(problem("menu <>") == "menu needs menu titles separated by >, like menu File > Save; a title that holds > goes in double quotes")
        #expect(command("press <e12>") == .act(.press, element: .ref("e12"), text: nil))
        #expect(command(#"press <"Save">"#) == .act(.press, element: .label("Save"), text: nil))
        #expect(command("press <Back>") == .act(.press, element: .label("<Back>"), text: nil))
        #expect(command("select <r2>") == .act(.select, element: .ref("r2"), text: nil))
        #expect(command(#"read <"Notes">"#) == .read(.label("Notes")))
        #expect(command("look <e4>") == .look(.ref("e4")))
        #expect(command("set <e3> Ada") == .act(.setValue, element: .ref("e3"), text: "Ada"))
        #expect(command(#"set <"Name"> Ada"#) == .act(.setValue, element: .label("Name"), text: "Ada"))
    }

    @Test func selectTakesAnOptionAfterAnElement() {
        #expect(command("select \"Size\" Large") == .choose(.label("Size"), option: "Large"))
        #expect(command("select popup \"Size\"  Extra large ") == .choose(.named(role: "popup", label: "Size"), option: "Extra large"))
        #expect(command("select #size \" Large\"") == .choose(.identifier("size"), option: " Large"))
        #expect(command("select k3 k4") == .choose(.ref("k3"), option: "k4"))
        #expect(command("select <\"Size\"> Large") == .choose(.label("Size"), option: "Large"))
        #expect(command("select \"notes.txt\" ") == .act(.select, element: .label("notes.txt"), text: nil))
        #expect(command("select My notes") == .act(.select, element: .label("My notes"), text: nil))
        #expect(problem("select \"Size") == "select needs a closing double quote after the label")
    }

    @Test func chooseFileTakesThePathToTheEndOfTheLine() {
        #expect(command("choose-file ~/Pictures/my photo.png ") == .chooseFile("~/Pictures/my photo.png"))
        #expect(command("choose-file \"/tmp/a b.txt\"") == .chooseFile("/tmp/a b.txt"))
        #expect(problem("choose-file") == "choose-file needs the file's whole path, like choose-file ~/Pictures/photo.png")
    }

    @Test func anUnknownWordListsTheCommands() {
        let message = problem("I will now press the button")
        #expect(message == "\"I\" isn't a command; the commands are look, find, see, read, wait, expect, press, select, set, focus, type, key, paste, choose-file, scroll-to, click, hover, long-press, scroll, swipe, drag, menu, menus, windows, window, tabs, tab, close-tab, reload, launch, quit, clipboard, device, build, record and help")
        #expect(problem("hoover e3")?.hasPrefix("\"hoover\" isn't a command") == true)
    }

    @Test func targetsBecomeSelectors() {
        #expect(Lines.Target.ref("e1").selector == ElementSelector(ref: "e1"))
        #expect(Lines.Target.label("Save").selector == ElementSelector(text: "Save"))
    }
}

@Suite struct LineWritingTests {
    @Test func aLineIsAlwaysOneLine() {
        #expect(Lines.line(.reply, "ok") == "= ok")
        #expect(Lines.line(.later, "a\nb\r\nc\rd") == #"~ a\nb\nc\nd"#)
        #expect(Lines.line(.failure, "x") == "! x")
    }

    @Test func aLeanElementHasNoClickPointActionsOrURL() {
        let button = UINode(
            ref: "e4", role: "AXButton", label: "Increment", identifier: "increment-button", url: "https://example.com", enabled: false,
            actions: ["AXPress", "AXShowMenu"], hit: Point(x: 69, y: 105)
        )
        #expect(Lines.element(button) == #"e4 button "Increment" disabled"#)
        let bare = UINode(ref: "e5", role: "AXButton", identifier: "close", hit: Point(x: 1, y: 2))
        #expect(Lines.element(bare) == "e5 button #close")
        #expect(Render.node(button) == #"e4 button "Increment" id=increment-button url=https://example.com disabled actions: showmenu @69,105"#)
    }

    @Test func aListingLeavesOutBareContainers() {
        let root = UINode(ref: "e1", role: "AXWindow", label: "Fixture", children: [
            UINode(ref: "e2", role: "AXGroup", children: [text("e3", "Count"), UINode(ref: "e4", role: "AXButton", label: "Add")]),
            UINode(ref: "e5", role: "AXGroup"),
        ])
        #expect(Lines.listing(snapshot(root)) == #"e1 window "Fixture" | e3 text "Count" | e4 button "Add" | e5 group"#)
    }

    @Test func aListingIsCappedAndCarriesNotices() {
        let root = UINode(ref: "e0", role: "AXGroup", children: (1...205).map { text("e\($0)", "\($0)") })
        let notices = [Notice(kind: "notFrontmost", message: "Not in front."), Notice(kind: "sheet", message: "A sheet is open.")]
        let listing = Lines.listing(snapshot(root, notices: notices))
        let parts = listing.components(separatedBy: " | ")
        #expect(parts.count == 202)
        #expect(parts[0] == #"e1 text "1""#)
        #expect(parts[199] == #"e200 text "200""#)
        #expect(parts[200] == "(+5 more; look <el> lists inside one element)")
        #expect(parts[201] == "(note: A sheet is open.)")
        #expect(!listing.contains("Not in front"))
        #expect(Lines.listing(snapshot(UINode(ref: "e0", role: "AXGroup", children: [UINode(ref: "e1", role: "AXGroup", children: [UINode(ref: "e2", role: "AXGroup", label: "x")])]))) == #"e2 group "x""#)
    }

    @Test func theThreeKindsOfChange() {
        let added = UIChange(kind: "added", node: UINode(ref: "e45", role: "AXSheet", label: "Save", hit: Point(x: 3, y: 4)))
        let removed = UIChange(kind: "removed", node: UINode(ref: "e12", role: "AXButton", label: "OK", identifier: "ok"))
        #expect(Lines.change(changed("e7", from: "0", to: "1")) == #"e7 text "0" → "1""#)
        #expect(Lines.change(added) == #"+ e45 sheet "Save""#)
        #expect(Lines.change(removed) == #"- e12 button "OK""#)
        #expect(Lines.changes([changed("e7", from: "0", to: "1"), added], more: 0) == #"e7 text "0" → "1"; + e45 sheet "Save""#)
        #expect(Lines.changes([], more: 0) == nil)
    }

    @Test func changesAreCappedCountingMoreChanges() {
        let many = (1...15).map { changed("e\($0)", from: "0", to: "1") }
        let text = Lines.changes(many, more: 4) ?? ""
        #expect(text.components(separatedBy: " → ").count == 13)
        #expect(text.hasSuffix(#"e12 text "0" → "1" (+7 more; look)"#))
        #expect(Lines.changes([], more: 2) == "(+2 more; look)")
    }

    @Test func anActionThatAnsweredOnceGivesItsVerdict() {
        var once = action()
        once.effect = "noChange"
        once.suggestion = "Try again."
        #expect(Lines.reply(once) == "no change seen in the window")
        once.effect = "unverifiable"
        #expect(Lines.reply(once) == "no change seen in the window; it may still have worked")
        once.effect = "confirmed"
        #expect(Lines.reply(once) == "ok")
        once.effect = nil
        #expect(Lines.reply(once) == "ok")
        var early = action()
        early.effect = "unverifiable"
        early.following = true
        #expect(Lines.reply(early) == "sent; nothing has shown yet")
        early.notices = [Notice(kind: "focusUnknown", message: "Unknown.")]
        #expect(Lines.reply(early).hasSuffix("; sent; nothing has shown yet"))
        early.changes = [changed("e7", from: "0", to: "1")]
        early.effect = "confirmed"
        #expect(!Lines.reply(early).contains("nothing has shown yet"))
        early.changes = []
        early.notices = []
        early.effect = "confirmed"
        #expect(Lines.reply(early) == "ok")
        var changedOnce = action(changes: [changed("e7", from: "0", to: "1")])
        changedOnce.effect = "unverifiable"
        #expect(Lines.reply(changedOnce) == #"e7 text "0" → "1""#)
    }

    @Test func theHelpersAdviceTakesTheLinesWording() {
        let none = RPCError(code: RPCErrorCode.notFound, message: "Nothing matches “No Such Button”. \(SelectorAdvice.nothingMatches)")
        #expect(Lines.failure(of: none) == "Nothing matches “No Such Button”. look lists what is there.")
        let several = RPCError(code: RPCErrorCode.ambiguous, message: "2 elements match “Save”: e3; e9. \(SelectorAdvice.severalMatch)")
        #expect(Lines.failure(of: several) == "2 elements match “Save”: e3; e9. Use one of these refs.")
        let other = RPCError(code: RPCErrorCode.failed, message: "The button refused the action. Try `find` first.")
        #expect(Lines.failure(of: other) == "The button refused the action. Try find first.")
    }

    @Test func anActionsReply() {
        #expect(Lines.reply(action()) == "ok")
        #expect(Lines.reply(action(notices: [Notice(kind: "notFrontmost", message: "Behind.")])) == "ok")
        let reply = action(changes: [changed("e7", from: "0", to: "1")], notices: [Notice(kind: "sheet", message: "A sheet opened.")])
        #expect(Lines.reply(reply) == #"e7 text "0" → "1"; A sheet opened."#)
        #expect(Lines.reports(reply))
        #expect(!Lines.reports(action()))
    }

    @Test func laterLines() {
        let line = LaterChanges(request: 1, changes: [changed("e7", from: "1", to: "2")], notices: [Notice(kind: "x", message: "Late.")], milliseconds: 300)
        #expect(Lines.later(line, reported: true) == #"e7 text "1" → "2"; Late."#)
        #expect(Lines.reports(line))
        let quiet = LaterChanges(request: 1, milliseconds: 300)
        #expect(Lines.later(quiet, reported: false) == nil)
        #expect(!Lines.reports(quiet))
    }

    @Test func theVerdictOnlyWhenNothingWasReportedAndTheWaitWasntCut() {
        let noChange = LaterChanges(request: 1, milliseconds: 900, done: true, effect: "noChange", suggestion: "Try again.")
        #expect(Lines.later(noChange, reported: false) == "no change seen in the window")
        #expect(Lines.later(noChange, reported: true) == nil)
        var cut = noChange
        cut.cut = true
        #expect(Lines.later(cut, reported: false) == nil)
        let unverifiable = LaterChanges(request: 1, milliseconds: 900, done: true, effect: "unverifiable")
        #expect(Lines.later(unverifiable, reported: false) == "no change seen in the window; it may still have worked")
        #expect(Lines.later(LaterChanges(request: 1, milliseconds: 900, done: true), reported: false) == "no change seen in the window")
        #expect(Lines.later(LaterChanges(request: 1, milliseconds: 900, done: true, suggestion: "Look."), reported: false) == "no change seen in the window")
        #expect(Lines.later(LaterChanges(request: 1, milliseconds: 900, done: true, effect: "confirmed"), reported: false) == nil)
        let done = LaterChanges(request: 1, milliseconds: 900, done: true, effect: "confirmed")
        #expect(Lines.later(done, reported: true, unconfirmed: true) == "it took effect")
        #expect(Lines.later(done, reported: true, unconfirmed: false) == nil)
        let failed = LaterChanges(request: 1, notices: [Notice(kind: "failed", message: "Gone.")], milliseconds: 900, done: true, effect: "noChange")
        #expect(Lines.later(failed, reported: false) == "Gone.")
    }

    @Test func readGivesTextThenTableThenElement() {
        let element = UINode(ref: "e3", role: "AXTextArea", label: "Notes", hit: Point(x: 1, y: 1))
        let withText = ReadMethod.Result(app: app, window: window, element: element, text: "one\ntwo", links: [], notices: [])
        #expect(Lines.read(withText) == "one\ntwo")
        let table = ReadMethod.Table(columns: ["Name", "Size"], rows: [["a", "1"], ["b", "2"]], first: 0, total: 2)
        let withTable = ReadMethod.Result(app: app, window: window, element: element, text: nil, links: [], table: table, notices: [])
        #expect(Lines.read(withTable) == "Name | Size; a | 1; b | 2")
        let labelled = ReadMethod.Result(app: app, window: window, element: element, text: nil, links: [], notices: [])
        #expect(Lines.read(labelled) == "Notes")
        let both = ReadMethod.Result(app: app, window: window, element: element, text: "a | 1\nb | 2", links: [], table: table, notices: [])
        #expect(Lines.read(both) == "Name | Size; a | 1; b | 2")
        let long = String(repeating: "word ", count: 100)
        let field = UINode(ref: "e4", role: "AXTextField", label: "Body", value: long)
        #expect(Lines.read(ReadMethod.Result(app: app, window: window, element: field, text: nil, links: [], notices: [])) == long)
        let bare = UINode(ref: "e6", role: "AXButton", identifier: "close", hit: Point(x: 1, y: 1))
        #expect(Lines.read(ReadMethod.Result(app: app, window: window, element: bare, text: nil, links: [], notices: [])) == "e6 button #close")
    }

    @Test func aWholeValueIsCutToo() {
        let field = UINode(ref: "e4", role: "AXTextArea", value: String(repeating: "z", count: 20_010))
        let result = ReadMethod.Result(app: app, window: window, element: field, text: nil, links: [], notices: [])
        #expect(Lines.read(result) == String(repeating: "z", count: 20_000) + "…(+10 more characters)")
    }

    @Test func readIsCut() {
        let long = String(repeating: "x", count: 20_050)
        let result = ReadMethod.Result(app: app, window: window, element: text("e1", "t"), text: long, links: [], notices: [])
        #expect(Lines.read(result) == String(repeating: "x", count: 20_000) + "…(+50 more characters)")
    }

    @Test func waitFoundAndNotFound() {
        let found = WaitMethod.Result(satisfied: true, node: text("e8", "Saved"), window: nil, milliseconds: 400)
        #expect(Lines.wait(found, for: .label("Saved")) == (false, #"e8 text "Saved""#))
        let bare = WaitMethod.Result(satisfied: true, node: nil, window: nil, milliseconds: 400)
        #expect(Lines.wait(bare, for: .label("Saved")) == (false, "found"))
        let missing = WaitMethod.Result(satisfied: false, node: nil, window: nil, milliseconds: 10_020)
        #expect(Lines.wait(missing, for: .label("Saved")) == (true, #""Saved" didn't show in 10 s"#))
    }

    @Test func aFailureIsOneShortLine() {
        let error = RPCError(code: RPCErrorCode.ambiguous, message: "Two match:\ne3 button \"Save\"\r\ne9 button \"Save\"")
        #expect(Lines.failure(of: error) == #"Two match: e3 button "Save" e9 button "Save""#)
        let long = Lines.failure(message: String(repeating: "y", count: 500))
        #expect(long.count == 400)
        #expect(long.hasSuffix("…"))
    }

    @Test func theDescriptionNamesEveryCommand() {
        let text = MCPTools.grammar(pictures: false)
        for word in Lines.commandWords where word != "see" {
            #expect(text.contains("\n\(word) "), "\(word)")
        }
        #expect(MCPTools.grammar(pictures: true).contains("\nsee "))
        #expect(text.contains("key <keys>        send a key or shortcut: return, tab, escape, \(Lines.exampleShortcut)"))
        #expect(text.hasPrefix("Run commands in an app's window, one per line. Each line gets one line back.\n"))
        #expect(!text.hasSuffix("\n"))
        #expect(text.contains("\nmenu <path>       choose a menu bar command, written like: menu File > Save\n"))
        #expect(text.contains("copied from a listing exactly as it is written there"))
        #expect(text.hasSuffix("\n" + Lines.replySentence))
        #expect(text.contains("\nselect <el>       select a row or item, such as a file in a list by its name\n"))
    }

    @Test func helpSaysWhatTheListSays() {
        let short = Lines.help(nil)
        for verb in Lines.verbs {
            let whole = Lines.help(verb.word)
            for form in verb.forms {
                #expect(short.contains("\(form.form): \(form.meaning)"))
                #expect(whole.contains("\(form.form): \(form.meaning)"))
            }
            #expect(whole.hasSuffix("example: " + verb.examples.joined(separator: ", or ")))
            #expect(verb.forms.allSatisfy { $0.form.prefix { $0 != " " } == verb.word })
        }
        #expect(Set(Lines.commandWords).count == Lines.commandWords.count)
    }

    @Test func everyExampleAndEveryWordIsACommand() {
        for verb in Lines.verbs {
            for example in verb.examples {
                guard case .command = Lines.parse(example) else {
                    Issue.record("\(example) isn't a command")
                    continue
                }
                #expect(example.prefix { $0 != " " } == verb.word)
            }
        }
        for word in Lines.commandWords {
            guard case .problem(let message) = Lines.parse(word) else { continue }
            #expect(!message.contains("isn't a command"), "\(word)")
        }
    }
}

private let editor = FocusMove(element: UINode(ref: "e122", role: "AXTextField", value: "notes.txt", hit: Point(x: 1, y: 1)), selectedText: "notes")

@Suite struct LineHonestyTests {
    @Test func theFocusItemComesAfterTheChanges() {
        let outline = UIChange(
            kind: "changed", node: UINode(ref: "e54", role: "AXOutline", label: "list view", focused: false),
            before: UINode(ref: "e54", role: "AXOutline", label: "list view", focused: true)
        )
        let removed = UIChange(kind: "removed", node: UINode(ref: "e68", role: "AXTextField", value: "notes.txt"))
        var result = action(changes: [outline, removed], notices: [Notice(kind: "sheet", message: "A sheet opened.")])
        result.focus = editor
        #expect(Lines.reply(result) == #"e54 outline "list view" lost focus; - e68 textfield "notes.txt"; focus is now in e122 textfield "notes.txt", with "notes" selected; A sheet opened."#)
    }

    @Test func aFocusAloneIsReported() {
        var result = action()
        result.effect = "noChange"
        result.focus = FocusMove(element: UINode(ref: "e9", role: "AXTextField", label: "Name"))
        #expect(Lines.reply(result) == #"focus is now in e9 textfield "Name""#)
        #expect(Lines.reports(result))
        result.focus?.selectedText = ""
        #expect(Lines.reply(result) == #"focus is now in e9 textfield "Name""#)
        let later = LaterChanges(request: 1, milliseconds: 300, done: true, effect: "noChange", focus: editor)
        #expect(Lines.later(later, reported: false) == #"focus is now in e122 textfield "notes.txt", with "notes" selected"#)
        #expect(Lines.reports(later))
    }

    @Test func longSelectedTextIsClippedAndFlattened() {
        let long = FocusMove(element: UINode(ref: "e3", role: "AXTextArea"), selectedText: "one\n" + String(repeating: "x", count: 60))
        let item = Lines.reply({ var result = action(); result.focus = long; return result }())
        #expect(item == "focus is now in e3 textarea, with \"one ⏎ \(String(repeating: "x", count: 34))…\" selected")
    }

    @Test func noticesTakeTheLinesWording() {
        let wording = [
            "editing": "nothing else in the window took it: if it should show elsewhere, key tab or key return ends the editing",
            "fieldHoldsText": "nothing else changed, but the field now holds the text",
            "fieldUnreadable": "the field's value can't be read",
            "unconfirmed": "the app didn't confirm it; it may be showing a dialog",
            "changedOutOfView": "elements out of view changed",
            "pixelsOnly": "only the window's pixels changed",
            "focusUnknown": "it isn't known what has the focus, so the keys went to the window",
        ]
        for (kind, words) in wording {
            #expect(Lines.reply(action(notices: [Notice(kind: kind, message: "The helper's long message naming `snapshot`.")])) == words)
            let later = LaterChanges(request: 1, notices: [Notice(kind: kind, message: "Long.")], milliseconds: 300)
            #expect(Lines.later(later, reported: true) == words)
        }
        #expect(Lines.reply(action(notices: [Notice(kind: "windowOpened", message: "A window opened: \"Save\".")])) == #"A window opened: "Save"."#)
        #expect(Lines.reply(action(notices: [Notice(kind: "notFrontmost", message: "Behind.")])) == "ok")
    }

    @Test func aReplySaysWhatASetElementHolds() {
        var result = action()
        result.performed = "set textfield “Phone” (e5) to “12345”" + HeldValue.addition("123-45")
        result.following = true
        #expect(Lines.reply(result) == "it now holds “123-45”")
        #expect(Lines.reports(result))
        result.effect = "unverifiable"
        #expect(Lines.reply(result) == "it now holds “123-45”, not what was asked: check it")
    }

    @Test func aValuePutBackIsSaidInTheLastLine() {
        let notice = Notice(kind: "valueReverted", message: "The element took the value, then held “off” again. `press` or `click` it to change it.")
        let later = LaterChanges(request: 1, notices: [notice], milliseconds: 300, done: true, effect: "noChange")
        #expect(Lines.later(later, reported: true)
            == "The element took the value, then held “off” again. press or click it to change it.")
    }

    @Test func aTextOutsideTheTreeIsLeftOut() {
        let outside = Notice(kind: "outsideTree", message: "The text went into a field outside the window's tree.")
        #expect(Lines.reply(action(notices: [outside])) == "ok")
        #expect(!Lines.reports(action(notices: [outside])))
        let later = LaterChanges(request: 1, notices: [outside], milliseconds: 300)
        #expect(Lines.later(later, reported: true) == nil)
        #expect(!Lines.reports(later))
        #expect(Lines.listing(snapshot(text("e1", "x"), notices: [outside])) == #"e1 text "x""#)
        var typed = action(changes: [changed("e122", from: "notes.txt", to: "ideas.txt")], notices: [outside])
        typed.focus = editor
        #expect(!Lines.reply(typed).contains("outside"))
    }

    @Test func aListingsNotesTakeTheLinesWording() {
        let notices = [
            Notice(kind: "offscreen", message: "12 elements are scrolled or clipped out of view; `find` still searches them."),
            Notice(kind: "rowsOutOfView", message: "Tables show only their rows on screen; 30 more are scrolled out of view. `read` on a table gives its columns and every row, and `collect` with item row returns each row once."),
            Notice(kind: "editing", message: "Long."),
            Notice(kind: "panel", message: "A panel is open."),
        ]
        #expect(Lines.listing(snapshot(text("e1", "x"), notices: notices)) == [
            #"e1 text "x""#,
            "(note: 12 elements are scrolled or clipped out of view; a label still finds them)",
            "(note: Tables show only their rows on screen; 30 more are scrolled out of view. read <ref> on the table gives every row.)",
            "(note: nothing else in the window took it: if it should show elsewhere, key tab or key return ends the editing)",
            "(note: A panel is open.)",
        ].joined(separator: " | "))
    }

    @Test func theRefMessagesSayLookAgain() {
        #expect(Lines.failure(message: RefAdvice.unknown("e12", for: "Fixture")) == "Unknown ref e12: look again for the refs there are now.")
        #expect(Lines.failure(message: RefAdvice.unknown("a4", for: "Pixel 8", device: true)) == "Unknown ref a4: look again for the refs there are now.")
        #expect(Lines.failure(message: RefAdvice.stale("e12", of: "Text Editor")) == "e12 is from before the helper restarted: look again.")
        #expect(Lines.failure(message: RefAdvice.gone("e12", in: "Fixture")) == "e12 no longer exists: look again.")
        let mention = "e12 is a button; take a new snapshot."
        #expect(Lines.failure(message: mention) == "e12 is a button; look again.")
        let wrapped = "Couldn't press: \(RefAdvice.gone("e12", in: "Fixture"))"
        #expect(Lines.failure(message: wrapped) == "Couldn't press: e12 no longer exists in Fixture; look again.")
    }

    @Test func aSelectedRowIsListed() {
        let root = UINode(ref: "e1", role: "AXOutline", label: "list view", children: [
            UINode(ref: "e64", role: "AXRow", children: [UINode(ref: "e66", role: "AXTextField", value: "ideas.txt")]),
            UINode(ref: "e65", role: "AXRow", selected: true, children: [UINode(ref: "e68", role: "AXTextField", value: "notes.txt")]),
            UINode(ref: "e70", role: "AXGroup", selected: true, children: [text("e71", "x")]),
        ])
        #expect(Lines.listing(snapshot(root)) == #"e1 outline "list view" | e66 textfield "ideas.txt" | e65 row selected | e68 textfield "notes.txt" | e71 text "x""#)
    }
}

private func at(_ ref: String) -> Lines.PointerTarget {
    .element(.ref(ref))
}

private func labelled(_ label: String) -> Lines.PointerTarget {
    .element(.label(label))
}

private func point(_ x: Double, _ y: Double) -> Lines.PointerTarget {
    .point(Point(x: x, y: y))
}

private let targetsTaken = Lines.pointerTargets

@Suite struct LinePointerParsingTests {
    @Test func eachWordAfterClick() {
        #expect(command("click e5") == .click(.click, at("e5"), real: false))
        #expect(command("click twice e5") == .click(.doubleClick, at("e5"), real: false))
        #expect(command("click right e5") == .click(.rightClick, at("e5"), real: false))
        #expect(command("click real e5") == .click(.click, at("e5"), real: true))
        #expect(command("CLICK Twice  e5 ") == .click(.doubleClick, at("e5"), real: false))
    }

    @Test func twoWordsInEitherOrder() {
        #expect(command("click twice real e5") == .click(.doubleClick, at("e5"), real: true))
        #expect(command("click real twice e5") == .click(.doubleClick, at("e5"), real: true))
        #expect(command("click right real e5") == .click(.rightClick, at("e5"), real: true))
        #expect(command("click real right e5") == .click(.rightClick, at("e5"), real: true))
        #expect(problem("click twice right e5") == "click takes twice or right, not both: a right-click is one click")
        #expect(problem("click right twice e5") == "click takes twice or right, not both: a right-click is one click")
        #expect(problem("click real real e5") == "click takes real once")
    }

    @Test func clickTargets() {
        #expect(command("click 120,45") == .click(.click, point(120, 45), real: false))
        #expect(command("click 120.5, 45") == .click(.click, point(120.5, 45), real: false))
        #expect(command("click real 10 , 20.25") == .click(.click, point(10, 20.25), real: true))
        #expect(command(#"click "Real time""#) == .click(.click, labelled("Real time"), real: false))
        #expect(command(#"click right "Save as to disk""#) == .click(.rightClick, labelled("Save as to disk"), real: false))
        #expect(command("click <e5>") == .click(.click, at("e5"), real: false))
        #expect(command(#"click twice <"Row 1">"#) == .click(.doubleClick, labelled("Row 1"), real: false))
    }

    @Test func clickProblems() {
        #expect(problem("click Save") == "click takes \(targetsTaken)")
        #expect(problem("click Real time") == "click takes \(targetsTaken)")
        #expect(problem("click 120") == "click takes \(targetsTaken)")
        #expect(problem("click 120,") == "click takes \(targetsTaken)")
        #expect(problem("click <Back>") == "click takes \(targetsTaken)")
        #expect(problem(#"click "Save"#) == "click takes \(targetsTaken)")
        #expect(problem("click") == "click needs a target: \(targetsTaken)")
        #expect(problem("click  ") == "click needs a target: \(targetsTaken)")
        #expect(problem("click real") == "click needs a target: \(targetsTaken)")
        #expect(problem("click e5 now") == "click takes one target; nothing goes after it")
        #expect(problem(#"click "Save" e5"#) == "click takes one target; nothing goes after it")
    }

    @Test func scrollDirectionsAndAmounts() {
        #expect(command("scroll e12 down") == .scroll(at("e12"), dx: 0, dy: -300))
        #expect(command("scroll e12 up") == .scroll(at("e12"), dx: 0, dy: 300))
        #expect(command("scroll e12 left 100") == .scroll(at("e12"), dx: 100, dy: 0))
        #expect(command("scroll e12 RIGHT 50.5") == .scroll(at("e12"), dx: -50.5, dy: 0))
        #expect(command(#"scroll "List" Down 20"#) == .scroll(labelled("List"), dx: 0, dy: -20))
        #expect(command("scroll 200, 150 up") == .scroll(point(200, 150), dx: 0, dy: 300))
        #expect(command("scroll <e3> down") == .scroll(at("e3"), dx: 0, dy: -300))
        #expect(Lines.scrollAmount == 300)
    }

    @Test func theScrollMatchesTheCommandLine() {
        let down = 300.0, up = 0.0, left = 100.0, right = 0.0
        #expect(command("scroll e1 down") == .scroll(at("e1"), dx: 0, dy: up - down))
        #expect(command("scroll e1 left 100") == .scroll(at("e1"), dx: left - right, dy: 0))
    }

    @Test func scrollProblems() {
        #expect(problem("scroll down") == "scroll needs a target before the direction, like scroll \"Notes\" down")
        #expect(problem("scroll Up 30") == "scroll needs a target before the direction, like scroll \"Notes\" down")
        #expect(problem("scroll") == "scroll needs a target, then a direction, like scroll \"Notes\" down")
        #expect(problem("scroll List down") == "scroll takes \(targetsTaken)")
        #expect(problem("scroll e12") == "scroll needs a direction after the target: up, down, left or right")
        #expect(problem("scroll e12 sideways") == "scroll's direction is up, down, left or right")
        #expect(problem("scroll e12 down 0") == "scroll's amount is a positive number of points, like scroll \"Notes\" down 300")
        #expect(problem("scroll e12 down -40") == "scroll's amount is a positive number of points, like scroll \"Notes\" down 300")
        #expect(problem("scroll e12 down lots") == "scroll's amount is a positive number of points, like scroll \"Notes\" down 300")
        #expect(problem("scroll e12 down 30 more") == "scroll takes a target, a direction and an amount; nothing goes after the amount")
    }

    @Test func dragForms() {
        #expect(command("drag e1 to e2") == .drag(at("e1"), to: at("e2")))
        #expect(command(#"drag 30,40 to "Trash""#) == .drag(point(30, 40), to: labelled("Trash")))
        #expect(command(#"drag "Move to Trash" to e9"#) == .drag(labelled("Move to Trash"), to: at("e9")))
        #expect(command(#"drag "a to b" TO "c to d""#) == .drag(labelled("a to b"), to: labelled("c to d")))
        #expect(command("drag <e1> to 30, 40") == .drag(at("e1"), to: point(30, 40)))
    }

    @Test func dragProblems() {
        #expect(problem("drag e1 e2") == "drag needs to between its two targets, like drag \"Report\" to \"Trash\"")
        #expect(problem(#"drag "a"to e2"#) == "drag needs to between its two targets, like drag \"Report\" to \"Trash\"")
        #expect(problem("drag e1 to") == "drag needs a target after to, like drag \"Report\" to \"Trash\"")
        #expect(problem("drag e1 to  ") == "drag needs a target after to, like drag \"Report\" to \"Trash\"")
        #expect(problem("drag e1") == "drag needs to between its two targets, like drag \"Report\" to \"Trash\"")
        #expect(problem("drag") == "drag needs two targets, like drag \"Report\" to \"Trash\"")
        #expect(problem("drag Icon to e2") == "drag takes \(targetsTaken)")
        #expect(problem("drag e1 to Trash") == "drag takes \(targetsTaken)")
        #expect(problem("drag e1 to e2 now")?.hasPrefix("drag takes two targets; after the second goes only hold and") == true)
        #expect(problem("drag e1 to e2 hold")?.hasPrefix("drag takes two targets") == true && problem("drag e1 to e2 hold 61")?.hasPrefix("drag takes two targets") == true)
    }

    @Test func pointerTargetsBecomeSelectorsOrPoints() {
        #expect(at("e1").selector == ElementSelector(ref: "e1") && at("e1").point == nil)
        #expect(labelled("Save").selector == ElementSelector(text: "Save"))
        #expect(point(3, 4).point == Point(x: 3, y: 4) && point(3, 4).selector == nil)
    }
}

@Suite struct LinePointerWritingTests {
    @Test func theDescriptionHasThePointerLines() {
        let text = MCPTools.grammar(pictures: false)
        #expect(text.contains("\nclick <el>        click it with the mouse when press can't reach it; click twice <el>; click right <el> opens a menu whose items come back to press\nhover <el> "))
        #expect(text.contains("\nscroll <el> <dir> scroll over it: up, down, left or right\n"))
        #expect(text.contains("\ndrag <el> to <el> drag one thing onto another\nmenu <path>"))
        #expect(!text.contains("real"))
        #expect(!text.contains("120,45"))
    }

    @Test func theBackgroundNoticesTakeTheLinesWording() {
        let wording = [
            "backgroundUnconfirmed": "nothing visible changed after the background click; it may still have worked. If it didn't, click real uses the real mouse",
            "backgroundNoEffect": "the real mouse was used",
            "backgroundOff": "the real mouse was used: background clicks are turned off",
        ]
        for (kind, words) in wording {
            #expect(Lines.reply(action(notices: [Notice(kind: kind, message: "The helper's message naming --real.")])) == words)
            let later = LaterChanges(request: 1, notices: [Notice(kind: kind, message: "Long.")], milliseconds: 300)
            #expect(Lines.later(later, reported: true) == words)
        }
        let scroll = Notice(kind: "backgroundUnconfirmed", message: "The scroll went to the window in the background, but nothing visible changed.")
        #expect(Lines.message(scroll) == "nothing visible changed after the background scroll; it may still have worked. If it didn't, scroll real uses the real mouse")
        let waited = Notice(kind: "waitedForInput", message: "Waited 2 s for you to stop typing.")
        #expect(Lines.reply(action(notices: [waited])) == "Waited 2 s for you to stop typing.")
        let modifiers = Notice(kind: "modifiers", message: "Released cmd first.")
        #expect(Lines.reply(action(notices: [modifiers])) == "Released cmd first.")
    }

    @Test func aSkippedBackgroundSaysWhy() {
        let fields = Notice(kind: "backgroundSkipped", message: "Text fields and text views don't take clicks in the background, so the real mouse was used.")
        #expect(Lines.reply(action(notices: [fields])) == "the real mouse was used, as text fields don't take background clicks; set <el> <text> puts text in one without a click")
        let sheets = Notice(kind: "backgroundSkipped", message: "Sheets don't take clicks in the background, so the real mouse was used.")
        #expect(Lines.reply(action(notices: [sheets])) == "the real mouse was used, as sheets don't take background clicks")
        #expect(Lines.later(LaterChanges(request: 1, notices: [sheets], milliseconds: 300), reported: true) == "the real mouse was used, as sheets don't take background clicks")
    }

    @Test func theFrontAndTheCursorAreLeftOut() {
        for kind in ["frontRestored", "cursor"] {
            let notice = Notice(kind: kind, message: "Gave the front back.")
            #expect(Lines.reply(action(notices: [notice])) == "ok")
            #expect(!Lines.reports(action(notices: [notice])))
            #expect(Lines.later(LaterChanges(request: 1, notices: [notice], milliseconds: 300), reported: true) == nil)
        }
    }

    @Test func realInputStoppedByTheUserSaysToWait() {
        for message in [
            "The user moved the mouse, so the action stopped partway.",
            "The user typed, so the action stopped partway.",
            "Fixture stopped being frontmost, so the action stopped partway.",
        ] {
            #expect(Lines.failure(of: RPCError(code: RPCErrorCode.failed, message: message)) == message + " Wait a moment before writing it again.")
        }
        let other = "The point 10,20 is covered by another app's window."
        #expect(Lines.failure(message: other) == other)
        let middle = "The action stopped partway. Try again."
        #expect(Lines.failure(message: middle) == middle)
    }

    @Test func whatADropChangedElsewhereIsWritten() {
        var dropped = action()
        dropped.destination = ActionResult.Destination(window: window, changes: [changed("e2", from: "a", to: "b")])
        #expect(Lines.reply(dropped) == #"in window 7 "Fixture": e2 text "a" → "b""#)
        #expect(Lines.reports(dropped))
    }
}

@Suite struct LinePictureTests {
    private func picture(scale: Double = 1, crop: Rect? = nil, notices: [Notice] = []) -> ScreenshotMethod.Result {
        ScreenshotMethod.Result(window: window, pngBase64: "iVBORw0KGgo=", width: 420, height: 628, scale: scale, crop: crop, labeledRefs: [], notices: notices)
    }

    @Test func seeTakesNothingOrARef() {
        #expect(command("see") == .see(nil))
        #expect(command("see e12") == .see(.ref("e12")))
        #expect(command("see <e12>") == .see(.ref("e12")))
        #expect(command("  SEE  ") == .see(nil))
        #expect(command(#"see "Save""#) == .see(.label("Save")))
        #expect(command(#"see <"Click canvas">"#) == .see(.label("Click canvas")))
        #expect(command(#"see "Say \"hi\"""#) == .see(.label(#"Say "hi""#)))
        #expect(command("see Save") == .see(.label("Save")))
        #expect(command("see Click canvas") == .see(.label("Click canvas")))
        #expect(command("see <Save>") == .see(.label("<Save>")))
        #expect(command("read <Save>") == .read(.label("<Save>")))
        #expect(problem(#"see "a" "b""#) == "see takes one element; nothing goes after the label's closing quote")
        #expect(problem(#"see "open"#) == "see needs a closing double quote after the label")
        #expect(problem("see e12 extra") == "see takes one element; nothing goes after e12")
        #expect(Lines.commandWords.prefix(3) == ["look", "find", "see"])
    }

    private func measure(_ horizontal: Double, _ vertical: Double, corner: Point = Point(x: 0, y: 0)) -> Lines.PictureMeasure {
        Lines.PictureMeasure(horizontal: horizontal, vertical: vertical, corner: corner)
    }

    @Test func atOnePixelAPointAPointMovesHalfAPointToItsPixelsMiddle() {
        #expect(measure(1, 1).windowPoint(Point(x: 120, y: 45)) == Point(x: 120.5, y: 45.5))
        #expect(measure(1, 1).windowPoint(Point(x: 0, y: 0)) == Point(x: 0.5, y: 0.5))
    }

    @Test func aPointInAPictureBecomesTheMiddleOfItsPixelInTheWindow() {
        #expect(measure(0.5, 0.5).windowPoint(Point(x: 120, y: 45)) == Point(x: 241, y: 91))
        #expect(measure(1, 1, corner: Point(x: 10, y: 20)).windowPoint(Point(x: 120, y: 45)) == Point(x: 130.5, y: 65.5))
        #expect(measure(0.5, 0.5, corner: Point(x: 10, y: 20)).windowPoint(Point(x: 100, y: 50)) == Point(x: 211, y: 121))
        #expect(measure(2, 2, corner: Point(x: 5, y: 5)).windowPoint(Point(x: 30, y: 60)) == Point(x: 20.25, y: 35.25))
        #expect(measure(1, 0.5).windowPoint(Point(x: 9.5, y: 9.5)) == Point(x: 10, y: 20))
    }

    private func shot(_ width: Int, _ height: Int, scale: Double, frame: Rect = Rect(x: 0, y: 0, width: 400, height: 300), crop: Rect? = nil) -> ScreenshotMethod.Result {
        var shown = window
        shown.frame = frame
        return ScreenshotMethod.Result(window: shown, pngBase64: "", width: width, height: height, scale: scale, crop: crop, labeledRefs: [], notices: [])
    }

    @Test func aPicturesMeasureComesFromItsSizeNotTheRoundedScale() {
        let whole = Lines.PictureMeasure(shot(768, 480, scale: 0.533, frame: Rect(x: 50, y: 60, width: 1440, height: 900)))
        #expect(whole == measure(768.0 / 1440, 480.0 / 900))
        let element = Lines.PictureMeasure(shot(50, 40, scale: 0.5, crop: Rect(x: 10, y: 20, width: 100, height: 80)))
        #expect(element == measure(0.5, 0.5, corner: Point(x: 10, y: 20)))
        let flat = Lines.PictureMeasure(shot(1, 465, scale: 0.741, crop: Rect(x: 3, y: 4, width: 0, height: 628)))
        #expect(flat == measure(0.741, 465.0 / 628, corner: Point(x: 3, y: 4)))
    }

    @Test func aThinPicturesOwnRatioIsKeptWithinATenthOfTheScale() {
        let thin = Lines.PictureMeasure(shot(768, 8, scale: 0.768, crop: Rect(x: 0, y: 5, width: 1000, height: 10)))
        #expect(thin == measure(0.768, 0.8, corner: Point(x: 0, y: 5)))
    }

    @Test func aFrameThatIsntThePicturesSpaceFallsBackToTheScale() {
        let device = Lines.PictureMeasure(shot(400, 300, scale: 1, frame: Rect(x: 0, y: 0, width: 800, height: 600)))
        #expect(device == measure(1, 1))
        let unscaled = Lines.PictureMeasure(shot(400, 300, scale: 0, frame: Rect(x: 0, y: 0, width: 800, height: 600)))
        #expect(unscaled == measure(0.5, 0.5))
    }

    @Test func aRefusedCropKeepsTheHelpersMessage() {
        let message = "e12 isn't visible in the window, so there's nothing to crop to."
        #expect(Lines.failure(of: RPCError(code: RPCErrorCode.failed, message: message)) == message)
    }

    @Test func theDescriptionHasThePictureLinesOnlyWithPictures() {
        let plain = MCPTools.grammar(pictures: false)
        let pictures = MCPTools.grammar(pictures: true)
        let lines = [
            "see [<el>]        a picture of the window, or of one element",
            "click <x>,<y>     click a point as it is in the last picture; the lines below take one too",
        ]
        for line in lines {
            #expect(pictures.contains("\n\(line)\n"))
            #expect(!plain.contains(line))
        }
        #expect(!plain.contains("see") && !plain.contains("picture"))
        let withoutThem = pictures.split(separator: "\n", omittingEmptySubsequences: false).filter { !lines.contains(String($0)) }.joined(separator: "\n")
        #expect(withoutThem == plain)
    }

    @Test func thePictureReplyGivesItsSize() {
        #expect(Lines.line(.reply, Lines.picture(picture())) == "= picture 420x628")
    }

    @Test func thePictureReplyLeavesOutTheScaleAndTheFrontButNotOtherNotes() {
        let scaled = Notice(kind: "scaled", message: "The window is larger than max_size, so the image has 0.5 px per point.")
        let front = Notice(kind: "notFrontmost", message: "Fixture isn't frontmost.")
        let blank = Notice(kind: "blank", message: "The image is blank: the window is minimized or on another Space.")
        #expect(Lines.picture(picture(scale: 0.5, notices: [scaled, front])) == "picture 420x628")
        #expect(Lines.picture(picture(notices: [scaled, blank])) == "picture 420x628; The image is blank: the window is minimized or on another Space.")
    }
}

@Suite struct LineForgivingTests {
    @Test func aColonBeforeACommandWordIsDropped() {
        #expect(Lines.parse(": press x12") == Lines.parse("press x12"))
        #expect(Lines.parse("  :look") == .command(.look(nil)))
        #expect(Lines.parse(":  Read \"Notes\"") == Lines.parse("read \"Notes\""))
        guard case .problem(let message) = Lines.parse(": hello there") else {
            Issue.record("a colon before another word should stay a problem")
            return
        }
        #expect(message.hasPrefix(#"":" isn't a command"#))
        guard case .problem = Lines.parse(":") else {
            Issue.record("a colon alone should stay a problem")
            return
        }
    }

    @Test func aStaleRefWithAnotherLetterSaysWhatRefsStartWith() {
        let stale = RPCError(code: RPCErrorCode.notFound, message: RefAdvice.stale("e1714", of: "Text Editor"))
        #expect(Lines.failure(stale, refLetters: "x") == "e1714 isn't a ref here: refs start with x now. look lists them.")
        #expect(Lines.failure(stale, refLetters: "e") == "e1714 is from before the helper restarted: look again.")
        #expect(Lines.failure(stale, refLetters: nil) == "e1714 is from before the helper restarted: look again.")
        let other = RPCError(code: RPCErrorCode.notFound, message: "Nothing matches “e1714”. \(SelectorAdvice.nothingMatches)")
        #expect(Lines.failure(other, refLetters: "x") == Lines.failure(of: other))
        #expect(Lines.refLetters("x1714") == "x" && Lines.refLetters("Save") == nil)
    }

    @Test func aWaitForANumberIsAPause() {
        for (line, seconds) in [("wait 1", 1), ("wait 2s", 2), ("wait 500ms", 0.5), ("wait 1.5", 1.5), ("wait 3 seconds", 3), ("wait  2 s", 2), ("wait 30", 30)] {
            #expect(command(line) == .pause(seconds), "\(line)")
        }
        #expect(problem("wait 31")?.hasPrefix("wait pauses for at most 30 seconds") == true)
        #expect(command(#"wait "1""#) == .waitFor(.label("1")))
        #expect(command("wait 1 item") == .waitFor(.label("1 item")))
        #expect(command("wait 2024 report") == .waitFor(.label("2024 report")))
    }

    @Test func noRefusalShowsAMadeUpRef() {
        let lines = ["press", "look Save", "set Name Ada", "set \"Name\"", "scroll", "scroll down", "scroll \"Notes\" down 0", "click", "drag", "read", "see \"", "select"]
        for line in lines {
            guard case .problem(let message) = Lines.parse(line) else { continue }
            #expect(message.range(of: #"\b[a-z]+[0-9]+\b"#, options: .regularExpression) == nil, "\(message)")
        }
    }

    @Test func adviceToRunTheAppsCommandIsDropped() {
        #expect(Lines.failure(message: "No running app matches \"Harness Fixture\". Run `otto apps` to see what's running.") == #"No running app matches "Harness Fixture"."#)
        #expect(Lines.failure(message: "No running app matches \"Notes\". Run `otto-dev apps` to see what's running. Then retry.") == #"No running app matches "Notes". Then retry."#)
        #expect(Lines.failure(message: "No running app matches \"Nots\". Did you mean Notes?") == #"No running app matches "Nots". Did you mean Notes?"#)
        #expect(Lines.failure(message: "Screen Recording is off. Run `otto permissions` to fix it.") == "Screen Recording is off. Run `otto permissions` to fix it.")
    }

    @Test func whatIsAddedFitsInTheLimit() {
        let long = RPCError(code: RPCErrorCode.failed, message: String(repeating: "y", count: 500))
        let added = Lines.failure(long, refLetters: nil, adding: " Start it.")
        #expect(added.count == Lines.failureLimit)
        #expect(added.hasSuffix("y… Start it."))
        let short = RPCError(code: RPCErrorCode.failed, message: "No.")
        #expect(Lines.failure(short, refLetters: nil, adding: " Start it.") == "No. Start it.")
    }

    @Test func onlyReadingCommandsSayTheyOnlyRead() {
        let reads = ["look", "see", #"read "Notes""#, "wait Saved", "wait", "wait ocr Total"]
        let acts = ["press e1", "type hi", #"type real "hi""#, "menu real extras > Timer", "click 3,4", "scroll e1 down", "drag e1 to e2", "menu File > Save"]
        for line in reads {
            guard case .command(let command) = Lines.parse(line) else { continue }
            #expect(command.onlyReads, "\(line)")
        }
        for line in acts {
            guard case .command(let command) = Lines.parse(line) else { continue }
            #expect(!command.onlyReads, "\(line)")
        }
    }
}
