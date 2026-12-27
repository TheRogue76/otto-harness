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

private typealias Expected = HarnessClient.Expectation

private let save = Lines.Target.named(role: "button", label: "Save")
private let named = Lines.Target.identifier("save-button")

@Suite struct LineElementFormTests {
    @Test func everyLineThatTakesAnElementTakesEveryForm() {
        let forms: [(String, Lines.Target)] = [
            ("k12", .ref("k12")), (#""Save""#, .label("Save")), (#"button "Save""#, save), ("#save-button", named),
            ("textfield #name", .identifier("name", role: "textfield")), (#"<button "Save">"#, save), ("<#save-button>", named),
            (##"#"my id""##, .identifier("my id")),
        ]
        for (text, target) in forms {
            #expect(command("look \(text)") == .look(target), "\(text)")
            #expect(command("see \(text)") == .see(target))
            #expect(command("read \(text)") == .read(target))
            #expect(command("press \(text)") == .act(.press, element: target, text: nil))
            #expect(command("select \(text)") == .act(.select, element: target, text: nil))
            #expect(command("focus \(text)") == .act(.focus, element: target, text: nil))
            #expect(command("scroll-to \(text)") == .act(.scrollTo, element: target, text: nil))
            #expect(command("point \(text)") == .act(.point, element: target, text: nil))
            #expect(command(#"point \#(text) "it's this one""#) == .act(.point, element: target, text: "it's this one"))
            #expect(command("set \(text) two words") == .act(.setValue, element: target, text: "two words"))
            #expect(command("expect \(text) on") == .expect(target, Expected(checked: true)))
            #expect(command("tab \(text)") == .tab(target))
            #expect(command("close-tab \(text)") == .closeTab(target))
            #expect(command("click \(text)") == .click(.click, .element(target), real: false))
            #expect(command("hover \(text)") == .hold(.hover, .element(target), seconds: 1.2))
            #expect(command("long-press \(text)") == .hold(.longPress, .element(target), seconds: 1))
            #expect(command("scroll \(text) down") == .scroll(.element(target), dx: 0, dy: -300))
            #expect(command("swipe \(text) up") == .swipe(.element(target), dx: 0, dy: -300))
            #expect(command("drag \(text) to \(text)") == .drag(.element(target), to: .element(target)))
        }
    }

    @Test func theFormsBecomeSelectors() {
        #expect(save.selector == ElementSelector(text: "Save", role: "button"))
        #expect(named.selector == ElementSelector(identifier: "save-button"))
        #expect(Lines.Target.identifier("name", role: "textfield").selector == ElementSelector(role: "textfield", identifier: "name"))
        #expect(Lines.Target.named(role: "securefield", label: "PIN").selector == ElementSelector(text: "PIN", role: "AXSecureTextField"))
        #expect(Lines.Target.named(role: "screen", label: "Home").selector == ElementSelector(text: "Home"))
    }

    @Test func whatAListingPrintsNamesTheElement() {
        for node in [
            UINode(ref: "e1", role: "AXWebArea", label: "To do"), UINode(ref: "e2", role: "AXCheckBox", subrole: "AXSwitch", label: "Wi-Fi"),
            UINode(ref: "e3", role: "AXButton", identifier: "close"), UINode(ref: "e4", role: "AXTextField", identifier: "first name"),
        ] {
            let printed = String(Lines.element(node).dropFirst(node.ref.count + 1))
            guard case .act(.press, let target?, nil)? = command("press \(printed)") else {
                Issue.record("\(printed) names nothing")
                continue
            }
            #expect(target.written == printed)
            #expect(target.selector.identifier == node.identifier && target.selector.text == node.label)
        }
    }

    @Test func aWordInFrontOfAQuoteIsARoleOnlyWhenItCanBe() {
        #expect(command(#"press Button "Save""#) == .act(.press, element: .named(role: "Button", label: "Save"), text: nil))
        #expect(command(#"press the "hi""#) == .act(.press, element: .label(#"the "hi""#), text: nil))
        #expect(command(#"press Say "hi""#) == .act(.press, element: .label(#"Say "hi""#), text: nil))
        #expect(problem(#"set Name "Ada""#)?.hasPrefix("set needs an element first") == true)
        #expect(problem(#"scroll down "Notes""#) == #"scroll needs a target before the direction, like scroll "Notes" down"#)
        #expect(problem(#"press button "Save"#) == "press needs a closing double quote after the label")
        #expect(problem(#"press button "Save" now"#) == "press takes one element; nothing goes after the label's closing quote")
        #expect(problem("press #save now") == "press takes one element; nothing goes after #save")
        #expect(command("press #") == .act(.press, element: .label("#"), text: nil))
    }
}

@Suite struct LineOptionParsingTests {
    @Test func find() {
        #expect(command("find Keyword 173") == .find(.label("Keyword 173")))
        #expect(command(#"find "Save as""#) == .find(.label("Save as")))
        #expect(command("find e12") == .find(.label("e12")))
        #expect(command(#"find button "Save""#) == .find(save))
        #expect(command("find #save-button") == .find(named))
        #expect(problem("find") == "find needs the text to find, like find Total")
    }

    @Test func readAListOrAPage() {
        #expect(command("read page") == .readPage())
        #expect(command(#"read "page""#) == .read(.label("page")))
        #expect(command("read page until Total max 20") == .readPage(until: "Total", max: 20))
        #expect(command("read page numbers") == .read(.label("page numbers")))
        #expect(command(#"read "Orders" until March 3"#) == .read(.label("Orders"), until: "March 3"))
        #expect(command(#"read k3 until "max 5" max 7"#) == .read(.ref("k3"), until: "max 5", max: 7))
        #expect(command("read k3 max 7 until the end") == .read(.ref("k3"), until: "the end", max: 7))
        #expect(command("read #orders max 7") == .read(.identifier("orders"), max: 7))
        #expect(problem("read k3 max lots") == #"read's max takes a whole number, like read "Orders" max 50"#)
        #expect(problem("read k3 max 0") == #"read's max takes a whole number, like read "Orders" max 50"#)
        #expect(problem("read k3 until") == #"read's until takes the text to stop at, like read "Orders" until Total"#)
        #expect(problem(#"read k3 until "Total"#) == "read needs a closing double quote after until")
        #expect(problem("read k3 now") == "read takes one element; nothing goes after k3")
    }

    @Test func wait() {
        #expect(command("wait gone Loading") == .waitFor(.label("Loading"), gone: true))
        #expect(command(#"wait "gone fishing""#) == .waitFor(.label("gone fishing")))
        #expect(command(#"wait gone "Loading" within 60"#) == .waitFor(.label("Loading"), gone: true, timeout: 60))
        #expect(command(#"wait "Saved" within 2.5s"#) == .waitFor(.label("Saved"), timeout: 2.5))
        #expect(command(#"wait button "Done""#) == .waitFor(.named(role: "button", label: "Done")))
        #expect(command("wait gone #sheet within 3") == .waitFor(.identifier("sheet"), gone: true, timeout: 3))
    }

    @Test func aWaitTakesARefAndATimeWithoutQuotes() {
        #expect(command("wait e12") == .waitFor(.ref("e12")))
        #expect(command("wait gone k12") == .waitFor(.ref("k12"), gone: true))
        #expect(command("wait gone k12 within 3") == .waitFor(.ref("k12"), gone: true, timeout: 3))
        #expect(command(#"wait "e12""#) == .waitFor(.label("e12")))
        #expect(command("wait gone Loading data within 60") == .waitFor(.label("Loading data"), gone: true, timeout: 60))
        #expect(command("wait Saved within 60") == .waitFor(.label("Saved"), timeout: 60))
        #expect(command(#"wait "Saved within 60""#) == .waitFor(.label("Saved within 60")))
        #expect(command("wait Saved within reason") == .waitFor(.label("Saved within reason")))
    }

    @Test func aWaitForWhatNoOneMeantIsRefused() {
        for line in [#"wait gone "Loading" 60"#, #"wait "Loading" 60"#, "wait gone k12 60", "wait gone #spinner now", #"wait gone button "Done" within"#] {
            #expect(problem(line)?.contains("takes within <seconds> and nothing else after") == true, "\(line)")
        }
        for line in [#"wait gone the "Loading""#, #"wait gone "Loading"#, #"wait say "hi" now"#] {
            #expect(problem(line)?.hasPrefix("wait takes a text in double quotes from the first word to the last") == true, "\(line)")
        }
        #expect(problem("wait gone") == #"wait gone needs the text that should go, like wait gone "Loading" within 60"#)
    }

    @Test func expectStates() {
        let states: [(String, Expected)] = [
            ("on", Expected(checked: true)), ("OFF", Expected(checked: false)), ("enabled", Expected(enabled: true)),
            ("disabled", Expected(enabled: false)), ("focused", Expected(focused: true)), ("not  focused", Expected(focused: false)),
            ("selected", Expected(selected: true)), ("not selected", Expected(selected: false)), ("visible", Expected(visible: true)),
            ("not visible", Expected(visible: false)), ("gone", Expected(gone: true)), ("count 3", Expected(count: 3)),
            (#""Ada""#, Expected(value: "Ada")), (#""""#, Expected(value: "")), (#""on""#, Expected(value: "on")),
        ]
        for (word, expectation) in states {
            #expect(command(#"expect "Name" "# + word) == .expect(.label("Name"), expectation), "\(word)")
            #expect(command(#"expect "Name" "# + word + " within 9") == .expect(.label("Name"), expectation, timeout: 9), "\(word)")
        }
    }

    @Test func expectProblems() {
        #expect(problem("expect")?.hasPrefix("expect needs an element first") == true)
        #expect(problem("expect Name on")?.hasPrefix("expect needs an element first") == true)
        #expect(problem(#"expect "Name" holds"#)?.hasPrefix("expect takes a state (on, off, enabled") == true)
        #expect(problem(#"expect "Name" "Ada" now"#)?.hasPrefix("expect needs a closing double quote after the text") == true)
        #expect(problem("expect items lots") == "expect items takes how many items the last read gave, like expect items 40")
        #expect(problem("expect first item Milk")?.hasPrefix("expect first item takes a text the item holds in double quotes") == true)
        #expect(problem(#"expect "Name" Ada"#)?.hasPrefix("expect takes a state (on, off, enabled") == true)
        #expect(problem(#"expect "Name" "Ada"#) == "expect needs a closing double quote after the text, and nothing after that but within <seconds>")
        #expect(problem(#"expect "Name"#) == "expect needs a closing double quote after the label")
    }

    @Test func expectWhatIsThereAndWhatAListHeld() {
        #expect(command(#"expect button "Save""#) == .expect(save, Expected()))
        #expect(command("expect #save-button within 9") == .expect(named, Expected(), timeout: 9))
        #expect(command("expect link") == .expect(.kind("link"), Expected()))
        #expect(command("expect Row count 3 within 2") == .expect(.kind("Row"), Expected(count: 3), timeout: 2))
        #expect(command(#"expect text "408""#) == .expect(.named(role: "text", label: "408"), Expected()))
        #expect(command(#"expect #save-button holds "Clicked at" within 1"#) == .expect(named, Expected(holds: "Clicked at"), timeout: 1))
        #expect(command(#"expect ocr "Count 1""#) == .expect(.drawn("Count 1"), Expected()))
        #expect(command(#"expect ocr "landmark" gone"#) == .expect(.drawn("landmark"), Expected(gone: true)))
        #expect(command("expect items 40") == .expectItems(.count(40)))
        #expect(command(#"expect first item "Milk | 2""#) == .expectItems(.first("Milk | 2")))
        #expect(command(#"expect Last item "Eggs""#) == .expectItems(.last("Eggs")))
        #expect(Lines.Target.kind("article").selector == ElementSelector(role: "article") && Lines.Target.drawn("a").selector == ElementSelector(text: "a", ocr: true))
    }

    @Test func whatAnExpectationSaysIsWrong() {
        let status = UINode(ref: "k1", role: "AXStaticText", label: "Status", value: "\u{200E}Clicked at 12,30", hit: Point(x: 1, y: 1))
        #expect(Expected(holds: "clicked AT").problem(with: [status]) == nil)
        #expect(Expected(holds: "Dropped").problem(with: [status])?.contains("doesn't hold “Dropped”") == true)
        #expect(Expected(value: "Clicked at 12,30").problem(with: [status]) == nil)
        let heading = UINode(ref: "k2", role: "AXHeading", label: "Page 1", value: "1")
        #expect(Expected(value: "Page 1").problem(with: [heading]) == nil && Expected(value: "1").problem(with: [heading]) != nil)
        #expect(Expected().problem(with: []) == "nothing matches" && Expected().problem(with: [status]) == nil)
        #expect(ItemsExpectation.count(2).problem(with: ["a"]) == "the last read gave 1 item, not 2")
        #expect(ItemsExpectation.last("B").problem(with: ["a", "b"]) == nil)
        #expect(ItemsExpectation.first("b").problem(with: ["a", "b"]) == "the first item was “a”, which doesn't hold “b”")
        #expect(ItemsExpectation.first("b").problem(with: []) == "the first item was nothing, which doesn't hold “b”")
    }

    @Test func readEveryElementThatMatches() {
        #expect(command("read every article max 60") == .readEvery(.kind("article"), max: 60))
        #expect(command(#"read every button "Item " more until "Item 9""#) == .readEvery(.named(role: "button", label: "Item "), until: "Item 9", more: true))
        #expect(command("read every day") == .read(.label("every day")))
        #expect(Lines.ItemList(every: .named(role: "button", label: "Item ")).item("button") == ElementSelector(text: "Item ", role: "button"))
        let any = Lines.ItemList(every: .label("Item "))
        #expect(any.item(any.roles[0]) == ElementSelector(text: "Item "))
    }

    @Test func exactlyIsThisLabelAndNoLongerOne() {
        let delete = Lines.Target.exactly("Delete")
        let item = Lines.Target.exactly("Delete", role: "menuitem")
        for (text, target) in [(#"exactly "Delete""#, delete), (#"menuitem exactly "Delete""#, item), (#"<menuitem Exactly "Delete">"#, item)] {
            #expect(command("press \(text)") == .act(.press, element: target, text: nil), "\(text)")
            #expect(command("wait gone \(text) within 3") == .waitFor(target, gone: true, timeout: 3))
            #expect(command("find \(text)") == .find(target))
            #expect(command("expect \(text) gone") == .expect(target, Expected(gone: true)))
            #expect(command("click right \(text)") == .click(.rightClick, .element(target), real: false))
            #expect(command("set \(text) on") == .act(.setValue, element: target, text: "on"))
            #expect(command("read every \(text)") == .readEvery(target))
        }
        #expect(item.selector == ElementSelector(text: "Delete", role: "menuitem", exact: true) && item.written == #"menuitem exactly "Delete""#)
        #expect(Lines.ItemList(every: item).item("menuitem") == ElementSelector(text: "Delete", role: "menuitem", exact: true))
        #expect(command("press exactly this") == .act(.press, element: .label("exactly this"), text: nil))
        #expect(problem(#"press exactly "Delete"#) == "press needs a closing double quote after the label")
        #expect(problem(#"press exactly "Delete" now"#) == "press takes one element; nothing goes after the label's closing quote")
        #expect(Lines.elementSentence.contains(#"exactly "Save""#))
    }

    @Test func typeRealTakesOneQuotedText() {
        #expect(command(#"type real "a \"b\" \\ c" "#) == .real(.type, #"a "b" \ c"#))
        for line in [#"type real "a "b" c""#, #"type real "a" b"#] {
            #expect(problem(line)?.hasPrefix("type real takes its text in double quotes and nothing after") == true, "\(line)")
        }
        #expect(command("type real thing") == .act(.type, element: nil, text: "real thing"))
    }

    @Test func pasteAndPointer() {
        #expect(command(#"click right ocr "Total" "#) == .click(.rightClick, .element(.drawn("Total")), real: false))

        #expect(command(#"paste "a\nb""#) == .act(.paste, element: nil, text: "a\nb"))
        #expect(problem("paste") == "paste needs the text to paste, like paste hello")
        #expect(command("hover 12,40 3") == .hold(.hover, .point(Point(x: 12, y: 40)), seconds: 3))
        #expect(command(#"long-press "Photo" 2s"#) == .hold(.longPress, .element(.label("Photo")), seconds: 2))
        #expect(problem("hover") == "hover needs a target: \(Lines.pointerTargets)")
        #expect(problem("hover Help") == "hover takes \(Lines.pointerTargets)")
        #expect(problem("long-press e1 long") == "long-press takes one target, and after it only how many seconds to hold, up to 60")
        #expect(command("swipe 10,20 LEFT 50") == .swipe(.point(Point(x: 10, y: 20)), dx: -50, dy: 0))
        #expect(command("swipe e1 right") == .swipe(.element(.ref("e1")), dx: 300, dy: 0))
        #expect(command("swipe e1 down") == .swipe(.element(.ref("e1")), dx: 0, dy: 300))
        #expect(problem("swipe up") == #"swipe needs a target before the direction, like swipe "Notes" down"#)
        #expect(problem("swipe e1") == "swipe needs a direction after the target: up, down, left or right")
        #expect(command("scroll real e1 up 10") == .scroll(.element(.ref("e1")), dx: 0, dy: 10, real: true))
        #expect(command("click cmd e1") == .click(.click, .element(.ref("e1")), real: false, modifiers: ["cmd"]))
        #expect(command("click real Option+shift twice e1") == .click(.doubleClick, .element(.ref("e1")), real: true, modifiers: ["opt", "shift"]))
        #expect(command(#"drag alt "a" to "b""#) == .drag(.element(.label("a")), to: .element(.label("b")), modifiers: ["opt"]))
    }

    @Test func menusAndWindows() {
        #expect(command("menus") == .menus([]))
        #expect(command("menus File > Open Recent") == .menus(["File", "Open Recent"]))
        #expect(command("menus <File>") == .menus(["File"]))
        #expect(problem("menus File >")?.hasPrefix("menus takes nothing, or menu titles separated by >, like menus File > Open Recent") == true)
        #expect(command("windows") == .windows)
        #expect(problem("windows Notes") == "windows takes nothing after it")
        for action in ["activate", "minimize", "restore", "fullscreen", "exit-fullscreen", "close"] {
            #expect(command("window \(action)") == WindowActionMethod.Action(rawValue: action).map { .window($0) })
            #expect(problem("window \(action) now") == "window \(action) takes nothing after it")
        }
        #expect(command("window move -100, 80") == .window(.move, -100, 80))
        #expect(command("window resize 800x600") == .window(.resize, 800, 600))
        #expect(problem("window")?.hasPrefix("window takes what to do with the window: activate, move, resize") == true)
        #expect(problem("window hide")?.hasPrefix("window takes what to do with the window") == true)
        #expect(problem("window move") == "window move takes the window's new top-left corner on the screen, like window move 100,80")
        #expect(problem("window resize 0,600") == "window resize takes the window's new width and height, like window resize 800,600")
    }

    @Test func quotedMenuTitles() {
        #expect(command(#"menu "File" > "Save""#) == .menu(["File", "Save"]))
        #expect(command(#"menu Go > "A > B" > Next"#) == .menu(["Go", "A > B", "Next"]))
        #expect(command(#"menu "File > Save""#) == .menu(["File", "Save"]))
        #expect(command("menu extras > Wi-Fi") == .menu(["Wi-Fi"], extras: true))
        #expect(command(#"menu "Extras" > Optionen"#) == .menu(["Extras", "Optionen"]))
        #expect(command("menu Extras > Optionen") == .menu(["Extras", "Optionen"]))
        #expect(command(#"menus "extras""#) == .menus(["extras"]))
        #expect(command("menus extras") == .menus([], extras: true))
        #expect(problem(#"menu "File" Save"#)?.hasPrefix("menu needs menu titles") == true)
    }

    @Test func textIsAsWritten() {
        #expect(command(#"type C:\temp\new"#) == .act(.type, element: nil, text: #"C:\temp\new"#))
        #expect(command(#"paste a\nb"#) == .act(.paste, element: nil, text: #"a\nb"#))
        #expect(command(#"type "yes" or "no""#) == .act(.type, element: nil, text: #""yes" or "no""#))
        #expect(command(#"set "Name" "Ada" "#) == .act(.setValue, element: .label("Name"), text: "Ada"))
        #expect(command(#"set "Name"  "Ada""#) == .act(.setValue, element: .label("Name"), text: "Ada"))
        #expect(command(#"set "Name"  Ada "#) == .act(.setValue, element: .label("Name"), text: " Ada "))
        #expect(command(#"wait "Saved" "#) == .waitFor(.label("Saved")))
        #expect(command(#"find "Total" "#) == .find(.label("Total")))
        #expect(command(#"find "a" or "b""#) == .find(.label(#""a" or "b""#)))
    }

    @Test func aLabelCopiedFromAListingIsTaken() {
        let long = String(repeating: "word ", count: 30)
        for label in [#"Say "hi""#, #"a\b"#, "one\ntwo", long, String(repeating: "x", count: 79) + "\nmore"] {
            let node = UINode(ref: "e1", role: "AXButton", label: label)
            let printed = Lines.element(node).dropFirst(3)
            guard case .act(_, let target?, _)? = command("press \(printed)"), case .named(role: "button", _) = target else {
                Issue.record("\(printed) isn't taken")
                continue
            }
            #expect(label.contains(target.selector.text ?? "?"), "\(printed)")
            #expect((target.selector.text ?? "").count >= min(label.count, 79))
        }
        #expect(Lines.Target.label("Save As…").selector.text == "Save As…")
        #expect(Render.node(UINode(ref: "e1", role: "AXButton", label: #"Say "hi""#)) == #"e1 button "Say "hi"""#)
    }

    @Test func theLinesTheOldToolsOwed() {
        #expect(command("find ocr Total 4") == .findDrawn("Total 4"))
        #expect(command(#"find "ocr x""#) == .find(.label("ocr x")))
        #expect(command("find ocr") == .find(.label("ocr")))
        #expect(command("key real cmd+s") == .real(.key, "cmd+s"))
        #expect(command(#"drag "a" to "b" in Inbox"#) == .drag(.element(.label("a")), to: .element(.label("b")), place: "Inbox"))
        #expect(command(#"drag e1 to 5,6 in "My notes""#) == .drag(.element(.ref("e1")), to: .point(Point(x: 5, y: 6)), place: "My notes"))
        #expect(command("drag e1 to e2 hold 1.5") == .drag(.element(.ref("e1")), to: .element(.ref("e2")), hold: 1.5))
        for line in ["drag e1 to e2 hold 2 in My notes", "drag e1 to e2 in My notes hold 2s"] {
            #expect(command(line) == .drag(.element(.ref("e1")), to: .element(.ref("e2")), hold: 2, place: "My notes"))
        }
        #expect(command("read #feed more") == .read(.identifier("feed"), more: true))
        #expect(command("read page more max 5") == .readPage(max: 5, more: true))
        #expect(command("read \"Orders\" until \"x\" more") == .read(.label("Orders"), until: "x", more: true))
        #expect(problem("drag e1 to e2 in")?.hasPrefix("drag takes two targets") == true)
    }

    @Test func withNoPicturesThereIsNoSee() {
        #expect(Lines.parse("see", pictures: false) == .problem("see isn't offered here: pictures are turned off"))
        #expect(!Lines.help(nil, pictures: false).contains("see [") && !Lines.help(nil, pictures: false).contains("click <x>"))
        #expect(!Lines.help("click", pictures: false).contains("click <x>") && Lines.help("click").contains("click <x>"))
        #expect(!Lines.unknown("x", pictures: false).contains("see"))
        for word in Lines.commandWords where word != "see" {
            let help = Lines.help(word, pictures: false)
            #expect(help.range(of: #"\bsee\b|picture"#, options: .regularExpression) == nil, "\(help)")
        }
    }

    @Test func tabsAndTheRest() {
        #expect(command("tabs") == .tabs)
        #expect(command("tab Inbox") == .tab(.label("Inbox")))
        #expect(command("tab next") == .tabBeside(after: true))
        #expect(command("tab Previous") == .tabBeside(after: false))
        #expect(command(#"tab "next""#) == .tab(.label("next")))
        #expect(command("reload") == .reload)
        #expect(command("clipboard") == .clipboard)
        #expect(command("quit") == .quit(force: false))
        #expect(command("quit Force") == .quit(force: true))
        #expect(problem("quit Notes")?.hasPrefix("quit takes nothing, or force") == true)
        #expect(problem("reload now") == "reload takes nothing after it")
        #expect(problem("tab")?.hasPrefix("tab needs an element") == true)
        #expect(command("help") == .help(nil))
        #expect(command("help Launch") == .help("launch"))
        #expect(command("help window move") == .help("window"))
        #expect(problem("help dance")?.hasPrefix(#""dance" isn't a command; the commands are look, "#) == true)
    }

    @Test func launch() {
        #expect(command("launch") == .launch(LaunchLine()))
        var line = LaunchLine()
        line.open = ["~/a b.txt", "https://example.com/?q=1"]
        line.arguments = ["--tables", "a b"]
        line.environment = ["DEBUG": "1", "PATHS": "a=b"]
        (line.newInstance, line.activate, line.allowIdle) = (true, true, true)
        (line.appearance, line.language, line.locale, line.timeout) = ("dark", "fr", "fr_FR", 30)
        #expect(command(
            #"launch "~/a b.txt" https://example.com/?q=1 new activate idle appearance=dark language=fr locale=fr_FR arg=--tables arg="a b" env=DEBUG=1 env=PATHS=a=b timeout=30"#
        ) == .launch(line))
        #expect(problem("launch Notes")?.hasPrefix("launch starts the app the lines are for; Notes is no file or address") == true)
        #expect(command(#"launch "new""#).map { if case .launch(let line) = $0 { line.open } else { [] } } == ["new"])
        #expect(problem("launch apearance=dark") == "launch has no option apearance=; its options are appearance=, language=, locale=, arg=, env=, timeout=")
        #expect(problem("launch appearance=blue") == "launch's appearance= takes light or dark")
        #expect(problem("launch timeout=soon") == "launch's timeout= takes a number from 1 to 600")
        #expect(problem("launch env=DEBUG") == "launch's env= takes a name and a value, like env=DEBUG=1")
        #expect(problem(#"launch "~/a"#) == "launch needs a closing double quote")
    }

    @Test func buildAndRecord() throws {
        var line = try BuildLine(LineWords("", for: "build", options: []))
        #expect(command("build") == .build(line))
        (line.scheme, line.run, line.mac, line.configuration, line.directory) = ("My App", true, true, "Release", "~/Code")
        #expect(command(#"build "My App" run mac configuration=Release directory=~/Code"#) == .build(line))
        #expect(line.request(for: Target(app: "sim:booted")).device == nil && line.request(for: Target(app: "X")).directory.hasPrefix("/"))
        line.mac = false
        #expect(line.request(for: Target(app: "sim:iPhone 18")).device == "iPhone 18" && line.request(for: Target(app: "MyApp")).device == nil)
        #expect(command("build status build-1") == .buildStatus("build-1"))
        #expect(problem("build status") == "build status takes the ID that build gave, like build status build-1")
        #expect(problem("build My App") == "build takes one scheme, and App is a second; put a scheme's name with spaces in double quotes")
        #expect(command("record start") == .recordStart(nil))
        #expect(command(#"record start "~/a b.mov" max=60"#) == .recordStart("~/a b.mov", seconds: 60))
        #expect(command("record stop") == .recordStop(nil))
        #expect(command("record stop rec-1") == .recordStop("rec-1"))
        #expect(command(#"record frames "~/a b.mov" every=2.5 folder=~/stills"#) == .recordFrames("~/a b.mov", every: 2.5, folder: "~/stills"))
        #expect(command("record frames a.mov") == .recordFrames("a.mov"))
        #expect(problem("record stop max=3") == "record stop has no option max=")
        for bad in ["record", "record frames", "record start a b", "record pause"] {
            #expect(problem(bad)?.hasPrefix("write record start [<file>] [max=<seconds>], record stop [<id>], or record frames <file>") == true, "\(bad)")
        }
    }

    @Test func goAndOpen() {
        #expect(command("go example.com") == .go("https://example.com", in: nil))
        #expect(command(#"go "file:///tmp/My page.html" in "Order list""#) == .go("file:///tmp/My%20page.html", in: .label("Order list")))
        #expect(command("go https://example.com/a?in=b in t3") == .go("https://example.com/a?in=b", in: .ref("t3")))
        #expect(command("go <https://example.com> IN tab \"A\"") == .go("https://example.com", in: .named(role: "tab", label: "A")))
        #expect(command("open localhost:8080/x") == .open("http://localhost:8080/x"))
        #expect(problem("go javascript:alert(1)")?.hasPrefix("go: javascript: isn't opened") == true)
        #expect(problem("open data:text/html,x")?.hasPrefix("open: data: isn't opened") == true)
        #expect(problem("go") == "go needs a web address, like go https://example.com")
        #expect(problem("open") == "open needs a web address, like open https://example.com")
        #expect(problem("go cats")?.contains("isn't an address") == true)
        #expect(problem("go example.com and more")?.hasPrefix("go takes one address, and after it only in") == true)
        #expect(problem("open example.com in t3")?.hasPrefix("open takes one address and nothing after it") == true)
        #expect(problem("go example.com in")?.hasPrefix("go … in needs an element") == true)
        #expect(problem(#"go "example.com"#)?.contains("closing double quote") == true)
    }

    @Test func whatOnlyReads() {
        let reading = ["look", "find x", "see", "read page", "read e1", "wait x", "wait", "expect e1 on", "menus", "windows", "tabs", "clipboard", "help", "device list", "build status b"]
        let acting = [
            "press e1", "press tab", "set e1 x", "focus e1", "paste x", "click e1", "hover e1", "swipe e1 up", "drag e1 to e2", "menu File", "window close", "tab x",
            "close-tab x", "reload", "go example.com", "open example.com", "launch", "quit", "device boot", "build", "record start", "record stop",
        ]
        #expect(reading.allSatisfy { command($0)?.onlyReads == true })
        #expect(acting.allSatisfy { command($0)?.onlyReads == false })
    }
}

@Suite struct LineDeviceLineTests {
    private func simulator(_ line: String) throws -> SimulatorMethod.Params {
        guard case .device(let device)? = command("device " + line) else { throw LineProblem(problem("device " + line) ?? "") }
        guard case .simulator(let params) = try device.request(for: Target(app: "sim:iPhone 18")) else { throw LineProblem("not a simulator") }
        return params
    }

    private func android(_ line: String) throws -> AndroidMethod.Params {
        guard case .device(let device)? = command("device " + line) else { throw LineProblem(problem("device " + line) ?? "") }
        guard case .android(let params) = try device.request(for: Target(app: "android:booted")) else { throw LineProblem("not Android") }
        return params
    }

    @Test func aSimulatorsRequests() throws {
        let device = "iPhone 18"
        #expect(try simulator("list") == .init(action: .list))
        #expect(try simulator("boot") == .init(action: .boot, device: device))
        #expect(try simulator("install /tmp/A.app") == .init(action: .install, device: device, path: "/tmp/A.app"))
        #expect(try simulator("uninstall com.a") == .init(action: .uninstall, device: device, bundleIdentifier: "com.a"))
        #expect(try simulator("launch com.a arg=-x env=A=1") == .init(action: .launch, device: device, bundleIdentifier: "com.a", arguments: ["-x"], environment: ["A": "1"]))
        #expect(try simulator("quit com.a") == .init(action: .terminate, device: device, bundleIdentifier: "com.a"))
        #expect(try simulator("open https://a.com/?b=c") == .init(action: .openURL, device: device, url: "https://a.com/?b=c"))
        #expect(try simulator("button home") == .init(action: .button, device: device, button: .home))
        #expect(try simulator("rotate left") == .init(action: .button, device: device, button: .rotateLeft))
        #expect(try simulator("permission grant photos com.a") == .init(action: .privacy, device: device, bundleIdentifier: "com.a", operation: "grant", service: "photos"))
        #expect(try simulator("permission reset photos") == .init(action: .privacy, device: device, operation: "reset", service: "photos"))
        #expect(try simulator("location 37.33, -122.03") == .init(action: .location, device: device, operation: "set", latitude: 37.33, longitude: -122.03))
        #expect(try simulator("location clear") == .init(action: .location, device: device, operation: "clear"))
        #expect(try simulator("appearance Dark") == .init(action: .appearance, device: device, appearance: "dark"))
        #expect(try simulator(#"status-bar time=9:41 battery=80 battery-state=charged carrier="My Net""#) == .init(
            action: .statusBar, device: device, operation: "override",
            statusBar: StatusBarOverrides(time: "9:41", batteryLevel: 80, batteryState: "charged", operatorName: "My Net")
        ))
        #expect(try simulator("status-bar clear") == .init(action: .statusBar, device: device, operation: "clear"))
        #expect(try simulator(#"push com.a {"aps": {"alert": "Hi there"}}"#) == .init(action: .push, device: device, bundleIdentifier: "com.a", payload: #"{"aps": {"alert": "Hi there"}}"#))
        #expect(try simulator("pasteboard") == .init(action: .pasteboard, device: device, operation: "get"))
        #expect(try simulator("pasteboard set two words") == .init(action: .pasteboard, device: device, operation: "set", text: "two words"))
    }

    @Test func anAndroidDevicesRequests() throws {
        let device = "booted"
        #expect(try android("list") == .init(action: .list))
        #expect(try android("boot headless") == .init(action: .boot, device: device, headless: true))
        #expect(try android("launch com.a") == .init(action: .launch, device: device, package: "com.a"))
        #expect(try android("open https://a.com in=com.a") == .init(action: .openURL, device: device, package: "com.a", url: "https://a.com"))
        #expect(try android("button back") == .init(action: .button, device: device, button: .back))
        #expect(try android("permission revoke camera com.a") == .init(action: .permission, device: device, package: "com.a", operation: "revoke", permission: "camera"))
        #expect(try android("permission reset com.a") == .init(action: .permission, device: device, package: "com.a", operation: "reset"))
        #expect(try android("rotate landscape") == .init(action: .rotate, device: device, orientation: "landscape"))
        #expect(try android("status-bar time=9:41") == .init(action: .statusBar, device: device, operation: "set", statusBar: StatusBarOverrides(time: "9:41")))
    }

    @Test func whatADeviceCantDoIsRefused() {
        #expect(throws: LineProblem("the buttons on a simulator are home, lock, siri, app-switcher, action, rotate-left, rotate-right")) { try simulator("button back") }
        #expect(throws: LineProblem("rotate takes left or right on a simulator")) { try simulator("rotate landscape") }
        #expect(throws: LineProblem("device push is for iOS Simulators; Android has none")) { try android("push com.a {}") }
        #expect(throws: LineProblem("headless is for Android emulators; write device boot")) { try simulator("boot headless") }
        #expect(throws: LineProblem.self) { try DeviceLine("list").request(for: Target(app: "Notes")) }
    }

    @Test func deviceProblems() {
        #expect(problem("device")?.hasPrefix("device needs an action; its actions are list, boot, ") == true)
        #expect(problem("device dance")?.hasPrefix("device has no action dance; its actions are list, boot, ") == true)
        #expect(problem("device install") == "write device install <path>")
        #expect(problem("device permission allow photos com.a") == "write device permission <grant|revoke|reset> <what> <app id>")
        #expect(problem("device location here") == "write device location <latitude>,<longitude>, or device location clear")
        #expect(problem("device status-bar")?.hasPrefix("write device status-bar <option=value …>") == true)
        #expect(problem("device status-bar battery=120") == "device status-bar's battery= takes a number from 0 to 100")
        #expect(problem("device pasteboard put x") == "write device pasteboard, or device pasteboard set <text>")
    }
}

private let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1)
private let window = WindowInfo(
    id: 7, app: app, title: "Fixture", frame: Rect(x: 10, y: 20, width: 400, height: 300), onScreen: true, minimized: false,
    focused: true, main: true, subrole: nil, hasSheet: false
)

@Suite struct LineListReplyTests {
    private func items(_ count: Int, length: Int = 1) -> [CollectMethod.Item] {
        (1...count).map { CollectMethod.Item(ref: "r\($0)", text: "Row \($0)" + String(repeating: "x", count: length)) }
    }

    private let stood = " (read from where the list stood, not from its top: scroll it up and read again for anything above)"

    @Test func aListSaysHowManyAndWhyItStopped() {
        let two = [CollectMethod.Item(ref: "r1", text: "a\n b"), CollectMethod.Item(ref: "r2", text: "c")]
        #expect(Lines.items(two, stopped: "end", columns: nil, role: "AXGroup", until: nil) == "2 items, to the end of the list\(stood): r1 a | b; r2 c")
        #expect(Lines.items(two, stopped: "until", columns: ["K", "V"], role: "row", until: "c") == "2 rows, the last one holding the text: K | V; r1 a | b; r2 c")
        #expect(Lines.items([two[1]], stopped: "end", columns: nil, role: "row", until: "z").hasPrefix(#"1 row, to the end of the list, and none holds "z""# + stood))
        #expect(Lines.items(two, stopped: "end", columns: nil, started: "top", role: "AXGroup", until: nil) == "2 items, to the end of the list: r1 a | b; r2 c")
        #expect(Lines.items(two, stopped: "end", columns: ["K"], started: "stood", role: "row", until: nil).hasPrefix("2 rows, to the end of the list\(stood): K; "))
        #expect(Lines.items([two[1]], stopped: "max", columns: nil, role: "row", until: nil, interrupted: "read-only").hasPrefix("1 row, until it couldn't be read on: read-only"))
    }

    @Test func aVeryLongItemIsCutNotDropped() {
        let long = [CollectMethod.Item(ref: "r1", text: String(repeating: "x", count: 30_000)), CollectMethod.Item(ref: "r2", text: "c")]
        let first = Lines.items(long, stopped: "end", columns: [], role: "row", until: nil)
        #expect(first.hasPrefix("2 rows, to the end of the list: r1 xxx") && first.contains("more characters)") && first.contains("(+1 more;"))
        #expect(Lines.items(Array(long.prefix(1)), stopped: "until", columns: [], role: "row", until: "x").contains(": r1 xxx"))
    }

    @Test func aLongListKeepsTheEndItWasReadFor() {
        let long = items(300, length: 100)
        let whole = Lines.items(long, stopped: "end", columns: nil, role: "row", until: nil)
        #expect(whole.contains(": r1 Row 1x") && whole.hasSuffix("more; read <el> more gives them)") && whole.count < Lines.readLimit + 200)
        let until = Lines.items(long, stopped: "until", columns: nil, role: "row", until: "Row 300")
        #expect(until.contains(" before these); r") && until.contains("; r300 Row 300x") && !until.contains("r1 Row 1x"))
    }

    @Test func theListInsideAnElement() {
        func group(_ ref: String, _ role: String = "AXGroup", _ children: [UINode] = []) -> UINode { UINode(ref: ref, role: role, children: children) }
        let web = group("w", "AXWebArea", [
            group("nav", "AXList", [group("a")]), group("ul", "AXList", [group("b"), group("c"), group("d", "AXLink")]),
        ])
        #expect(Lines.list(in: web) == Lines.ItemList(within: "ul", roles: ["AXGroup"]))
        #expect(Lines.list(in: group("s", "AXScrollArea", [group("a", "AXButton"), group("b", "AXButton")])) == Lines.ItemList(within: "s", roles: ["AXButton"]))
        #expect(Lines.list(in: group("s", "AXGroup", [group("a", "AXRow")])) == Lines.ItemList(within: "s", roles: ["row"]))
        #expect(Lines.list(in: UINode(ref: "s", role: "AXGroup", children: [UINode(ref: "x", role: "AXGroup", subrole: "AXDocumentArticle")])) == Lines.ItemList(within: "s", roles: ["article"]))
        let flattened = group("u", "AXList", [group("m", "AXListMarker"), group("a", "AXStaticText"), group("n", "AXListMarker"), group("b", "AXStaticText")])
        #expect(Lines.list(in: flattened) == Lines.ItemList(within: "u", roles: ["AXGroup", "AXStaticText"]))
        #expect(Lines.list(in: group("t", "AXTextArea")) == nil)
    }

    @Test func whenAPlainReadIsntAllOfAList() {
        func result(_ role: String, table: ReadMethod.Table? = nil, notices: [Notice] = []) -> ReadMethod.Result {
            ReadMethod.Result(app: app, window: window, element: UINode(ref: "e1", role: role), text: "x", table: table, notices: notices)
        }
        let partial = Notice(kind: "partialList", message: "This reads a scrolling list, which shows only the rows on screen; `collect` scrolls it.")
        #expect(Lines.showsPartOfList(result("AXScrollArea", notices: [partial])))
        #expect(!Lines.showsPartOfList(result("AXWindow", notices: [partial])))
        #expect(!Lines.showsPartOfList(result("AXList")))
        #expect(Lines.showsPartOfList(result("AXTable", table: .init(columns: [], rows: [["a"]], first: 0, total: 2))))
        #expect(!Lines.showsPartOfList(result("AXTable", table: .init(columns: [], rows: [["a"]], first: 0, total: 1))))
        #expect(Lines.read(result("AXWindow", notices: [partial])) == "x (note: it holds a list, and only part of its items; read the list itself to read it to its end)")
        let unsure = Notice(kind: "partialList", message: "This reads a scrolling list that may have more items.")
        #expect(Lines.message(unsure) == "it holds a list that may have more items; read the list itself to read it to its end")
    }

    @Test func aWindowActionWithNoEffectSaysSo() {
        var result = ActionResult(app: app, window: window, element: nil, performed: "resized", via: "AX", notices: [Notice(kind: "sheet", message: "A sheet is open.")])
        result.effect = "noChange"
        #expect(Lines.windowReply(result) == "A sheet is open.; no change seen in the window")
        result.effect = "confirmed"
        #expect(Lines.windowReply(result) == "A sheet is open.")
        result.notices = []
        #expect(Lines.windowReply(result) == "ok")
        result.effect = "unverifiable"
        result.following = true
        #expect(Lines.windowReply(result).hasSuffix("sent; nothing has shown yet"))
    }

    @Test func aScrollThatMovedNothingSaysSoAndNoMore() {
        var result = ActionResult(app: app, window: window, element: nil, performed: "scrolled", via: "AX", notices: [Notice(kind: ScrollNotice.atEnd, message: "Nothing moved: it is at the end already.")])
        (result.effect, result.following) = ("noChange", true)
        #expect(Lines.reply(result) == "Nothing moved: it is at the end already.")
        #expect(TalkSession.Outcome(unmoved: result) == {
            var outcome = TalkSession.Outcome(succeeded: false, reply: "Nothing moved: it is at the end already.")
            outcome.wasDeclined = true
            return outcome
        }())
        result.notices[0].kind = ScrollNotice.nothingMoved
        #expect(TalkSession.Outcome(unmoved: result)?.wasDeclined == false)
        result.notices = []
        #expect(TalkSession.Outcome(unmoved: result) == nil)
    }

    @Test func findSaysWhereEachIs() {
        let hidden = FindMethod.Match(node: UINode(ref: "e1", role: "AXButton", label: "Delete"), path: ["row \"eggs\""])
        let shown = FindMethod.Match(node: UINode(ref: "e2", role: "AXButton", label: "Delete", hit: Point(x: 1, y: 1)), path: [])
        #expect(Lines.found(.init(window: window, matches: [hidden, shown], notices: []), .label("Delete")) == #"e1 button "Delete" in row "eggs" (out of view) | e2 button "Delete""#)
        #expect(Lines.found(.init(window: window, matches: [], notices: []), save) == #"nothing matches button "Save""#)
    }

    @Test func menusWindowsTabsAndClipboard() {
        func item(_ title: String, enabled: Bool = true, shortcut: String? = nil, separator: Bool = false, submenu: Bool = false) -> MenuMethod.Item {
            MenuMethod.Item(title: title, enabled: enabled, shortcut: shortcut, mark: nil, isSeparator: separator, hasSubmenu: submenu)
        }
        let menu = MenuMethod.Result(app: app, items: [item("New", shortcut: "⌘N"), item("", separator: true), item("Open Recent", submenu: true), item("Save", enabled: false, shortcut: "⌘S")])
        #expect(Lines.menus(menu) == "New ⌘N | Open Recent › | Save ⌘S disabled")
        #expect(Lines.windows([window]) == #"7 "Fixture" 400x300 at 10,20 focused main"#)
        #expect(Lines.windows([]) == "no windows")
        let tabs = [UINode(ref: "t1", role: "AXRadioButton", label: "Inbox (3)", selected: true), UINode(ref: "t2", role: "AXRadioButton", label: "Inbox")]
        #expect(Lines.tabs(.init(window: window, tabs: tabs, url: "https://a.com")) == #"t1 tab "Inbox (3)" selected | t2 tab "Inbox" | showing https://a.com"#)
        #expect(Lines.clipboard(.init(types: [], text: nil, concealed: false, items: 0)) == "(empty)")
        #expect(Lines.clipboard(.init(types: ["public.png"], text: nil, concealed: false, items: 1)) == "(no text; it holds public.png)")
        #expect(Lines.clipboard(.init(types: [], text: "hi", concealed: false, items: 1)) == "hi")
    }

    @Test func aTabByItsTitle() throws {
        let tabs = [UINode(ref: "t1", role: "AXRadioButton", label: "Inbox (3)"), UINode(ref: "t2", role: "AXRadioButton", label: "Inbox")]
        #expect(try Lines.tab(titled: "inbox", in: tabs).ref == "t2")
        #expect(try Lines.tab(titled: "(3)", in: tabs).ref == "t1")
        #expect(throws: LineProblem(#"2 tabs match "Inb": t1 tab "Inbox (3)"; t2 tab "Inbox". Use one of these refs."#)) { try Lines.tab(titled: "Inb", in: tabs) }
        #expect(throws: LineProblem(#"no tab matches "z"; there are t1 tab "Inbox (3)"; t2 tab "Inbox""#)) { try Lines.tab(titled: "z", in: tabs) }
    }

    @Test func theTabBesideTheOneShowing() throws {
        func tabs(showing: Int?) -> [UINode] { ["t0", "t1", "t2"].enumerated().map { UINode(ref: $1, role: "AXRadioButton", label: $1, selected: $0 == showing) } }
        #expect(try Lines.tab(after: true, in: tabs(showing: 0)).ref == "t1")
        #expect(try Lines.tab(after: true, in: tabs(showing: 2)).ref == "t0")
        #expect(try Lines.tab(after: false, in: tabs(showing: 0)).ref == "t2")
        #expect(throws: LineProblem.self) { try Lines.tab(after: true, in: tabs(showing: nil)) }
        #expect(throws: LineProblem.self) { try Lines.tab(after: true, in: []) }
    }

    @Test func theCloseButtonOfATab() {
        let mute = UINode(ref: "b1", role: "AXButton", label: "Mute"), close = UINode(ref: "b2", role: "AXButton", label: "Close tab")
        func tab(_ children: [UINode]) -> UINode { UINode(ref: "t1", role: "AXRadioButton", label: "One", children: children) }
        #expect(Lines.closeButton(in: tab([mute, close]))?.ref == "b2")
        #expect(Lines.closeButton(in: tab([mute])) == nil)
        #expect(Lines.closeButton(in: tab([mute, UINode(ref: "b3", role: "AXButton", subrole: "AXCloseButton")]))?.ref == "b3")
        #expect(throws: LineProblem(#"k5 isn't a tab of this window; there are t1 tab "One""#)) { try Lines.tab("k5", in: [tab([])]) }
        #expect(Lines.closeButton(in: tab([])) == nil)
    }
}

@Suite struct LineCountTests {
    @Test func aCountIsSearchedForPastTheUsualLimit() {
        let nodes = (1...25).map { UINode(ref: "e\($0)", role: "AXRow") }
        #expect(Expected(count: 25).searchLimit == 26 && Expected(enabled: true).searchLimit == 20)
        #expect(Expected(count: 25).problem(with: nodes) == nil)
        #expect(Expected(count: 20).problem(with: Array(nodes.prefix(21))) == "found 21 or more matching, expected 20")
        #expect(Expected(count: 20).problem(with: Array(nodes.prefix(4))) == "found 4 matching, expected 20")
    }
}

@Suite struct LinePictureRecordTests {
    private func shown(_ id: UInt32) -> WindowInfo {
        var other = window
        other.id = id
        return other
    }

    @Test func aPictureStaysWithItsWindow() {
        let record = PictureRecord()
        #expect(record.last(of: Target(app: "Fixture")) == nil)
        let half = Lines.PictureMeasure(horizontal: 0.5, vertical: 0.5, corner: Point(x: 0, y: 0))
        record.keep(half, of: shown(7), asked: "fix", isWhole: true)
        record.keep(.window, of: shown(8), asked: "fix", isWhole: true)
        for name in ["fix", "Fixture", "1"] {
            #expect(record.last(of: Target(app: name))?.window == 8)
            #expect(record.last(of: Target(app: name, window: 7))?.measure == half)
        }
        #expect(record.last(of: Target(app: "fix", window: 9)) == nil && record.last(of: Target(app: "Other")) == nil)
    }

    @Test func aPointAndItsPixel() {
        let half = Lines.PictureMeasure(horizontal: 0.5, vertical: 0.5, corner: Point(x: 0, y: 0))
        #expect(half.pixel(Point(x: 201, y: 101)) == Point(x: 100, y: 50))
        #expect(half.windowPoint(half.pixel(Point(x: 201, y: 101))) == Point(x: 201, y: 101))
    }
}
