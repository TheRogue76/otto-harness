import HarnessClient
import HarnessProtocol
import Testing

struct RenderTests {
    @Test func aTimedOutTextWaitSaysWhatItLastRead() {
        let read = WaitMethod.Result(satisfied: false, node: nil, window: nil, milliseconds: 19_400, lastRead: ["Access Temporarily Blocked", "Reference #12"])
        #expect(Render.wait(read, gone: false) == "Timed out after 19.4 s. It last read:\n  Access Temporarily Blocked\n  Reference #12")
        let nothing = WaitMethod.Result(satisfied: false, node: nil, window: nil, milliseconds: 5_000, lastRead: [])
        #expect(Render.wait(nothing, gone: false) == "Timed out after 5.0 s. Text recognition read nothing in the window.")
        let tree = WaitMethod.Result(satisfied: false, node: nil, window: nil, milliseconds: 5_000)
        #expect(Render.wait(tree, gone: false) == "Timed out after 5.0 s.")
        #expect(Render.lastRead((1...7).map { "line \($0)" }, limit: 5) == "It last read:\n  line 1\n  line 2\n  line 3\n  line 4\n  line 5\n  …")
    }

    @Test func rendersAButtonCompactly() {
        let node = UINode(
            ref: "e4", role: "AXButton", label: "Increment", identifier: "increment-button",
            actions: ["AXPress"], hit: Point(x: 69, y: 105)
        )
        #expect(Render.node(node) == #"e4 button "Increment" id=increment-button @69,105"#)
    }

    @Test func rendersTogglesAsOnOff() {
        let toggle = UINode(ref: "e9", role: "AXCheckBox", subrole: "AXSwitch", value: "0", identifier: "enabled-toggle")
        #expect(Render.node(toggle) == "e9 switch off id=enabled-toggle")
    }

    @Test func rendersStateAndExtraActions() {
        let node = UINode(
            ref: "e2", role: "AXButton", label: "London", value: "13°", enabled: false, selected: true,
            actions: ["AXPress", "Trash", "AXIncrement"], omitted: 3
        )
        #expect(Render.node(node) == #"e2 button "London" = "13°" disabled selected actions: Trash, increment (+3 more)"#)
    }

    @Test func flattensMultilineText() {
        let text = UINode(ref: "e7", role: "AXStaticText", value: "line one\nline two")
        #expect(Render.node(text) == #"e7 text "line one ⏎ line two""#)
    }

    @Test func aRightClickWithoutADiffStillListsItsMenu() {
        let chrome = AppRef(name: "Google Chrome", bundleIdentifier: "com.google.Chrome", pid: 30)
        let result = ActionResult(
            app: chrome, window: nil, element: nil, performed: "right-clicked text “Card 3” (m2)", via: "background click",
            changes: [UIChange(kind: "added", node: UINode(ref: "m9", role: "AXMenuItem", label: "Copy"))]
        )
        #expect(Render.action(result).split(separator: "\n").map(String.init) == [
            "right-clicked text “Card 3” (m2) via background click",
            "Changes:",
            #"  + m9 menuItem "Copy""#,
        ])
    }

    @Test func dragsListWhatChangedInTheWindowTheyEndedIn() {
        let finder = AppRef(name: "Finder", bundleIdentifier: "com.apple.finder", pid: 10)
        let textEdit = AppRef(name: "TextEdit", bundleIdentifier: "com.apple.TextEdit", pid: 20)
        let window = WindowInfo(
            id: 455, app: textEdit, title: "Untitled", frame: Rect(x: 0, y: 0, width: 400, height: 300), onScreen: true,
            minimized: false, focused: false, main: true, subrole: nil, hasSheet: false
        )
        var result = ActionResult(
            app: finder, window: nil, element: nil, performed: "dragged row “a.txt” (k3) to point (40, 60) in TextEdit window 455 “Untitled”",
            via: "real input", settledMilliseconds: 420,
            destination: .init(window: window, changes: [UIChange(kind: "added", node: UINode(ref: "t9", role: "AXImage", label: "a.txt"))])
        )
        #expect(Render.action(result).split(separator: "\n").map(String.init) == [
            "dragged row “a.txt” (k3) to point (40, 60) in TextEdit window 455 “Untitled” via real input · settled in 420 ms",
            "No visible change in the window (take a snapshot if you expected one).",
            "Changes in TextEdit window 455 “Untitled”:",
            #"  + t9 image "a.txt""#,
        ])
        result.destination?.changes = []
        #expect(Render.action(result).hasSuffix("No visible change in TextEdit window 455 “Untitled”."))
    }

    @Test func tabsShowRefsTheShowingTabAndHowToSwitch() {
        let window = WindowInfo(
            id: 9, app: AppRef(name: "Google Chrome", bundleIdentifier: nil, pid: 1), title: "DNS", frame: Rect(x: 0, y: 0, width: 800, height: 600),
            onScreen: true, minimized: false, focused: true, main: true, subrole: nil, hasSheet: false
        )
        let result = TabsMethod.Result(
            window: window,
            tabs: [UINode(ref: "k1", role: "AXRadioButton", label: "Inbox"), UINode(ref: "k2", role: "AXRadioButton", label: "DNS", selected: true)],
            url: "https://dash.example.com/dns"
        )
        let text = Render.tabs(result)
        #expect(text.contains("2 tabs"))
        #expect(text.contains("k2 “DNS”  (showing)"))
        #expect(text.contains("Showing: https://dash.example.com/dns"))
        #expect(text.contains("press <ref>"))
    }

    @Test func noChangeIsntClaimedWhenAWindowOpenedOrTheFocusMoved() {
        let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1)
        let noChange = "No visible change in the window (take a snapshot if you expected one)."
        var result = ActionResult(app: app, window: nil, element: nil, performed: "pressed button “Show Sheet” (b1)", via: "at-spi", changes: [], settledMilliseconds: 308)
        #expect(Render.action(result) == "pressed button “Show Sheet” (b1) via at-spi · settled in 308 ms\n" + noChange)
        result.notices = [Notice(kind: "windowOpened", message: "Opened window 497705578 “Sheet”.")]
        #expect(Render.action(result) == "pressed button “Show Sheet” (b1) via at-spi · settled in 308 ms\n! Opened window 497705578 “Sheet”.")
        result.notices = [Notice(kind: "windowClosed", message: "Closed window 497705578 “Sheet”.")]
        #expect(!Render.action(result).contains(noChange))
        result.notices = []
        result.focus = FocusMove(element: UINode(ref: "b7", role: "AXTextField", label: "Name"))
        #expect(Render.action(result) == "pressed button “Show Sheet” (b1) via at-spi · settled in 308 ms\nKeyboard focus is now in b7 textfield \"Name\"")
        result.effect = "noChange"
        #expect(Render.action(result).contains("No change seen."))
    }

    @Test func aWindowActionSaysWhenItsEffectWasNotSeen() {
        let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 9)
        var result = ActionResult(app: app, window: nil, element: nil, performed: "made window 3 full screen", via: "AX", effect: "confirmed")
        #expect(Render.windowAction(result) == "made window 3 full screen via AX")
        result.effect = "unverifiable"
        result.suggestion = "Take a screenshot."
        #expect(Render.windowAction(result) == "made window 3 full screen via AX\nCan't tell from the tree whether it worked. Take a screenshot.")
        result.effect = "noChange"
        result.suggestion = nil
        #expect(Render.windowAction(result) == "made window 3 full screen via AX\nNo change seen.")
        #expect(Render.action(result) == "made window 3 full screen via AX")
    }

    @Test func anActionWhoseWindowIsStillSettlingSaysWhatWasSeenAndWhen() {
        var result = ActionResult(
            app: AppRef(name: "Notes", bundleIdentifier: nil, pid: 9), window: nil, element: nil, performed: "sent ⌘S to Notes", via: "background keys",
            settledMilliseconds: 131, effect: "unverifiable", suggestion: "It was sent, and nothing has shown yet."
        )
        result.following = true
        #expect(Render.action(result) == "sent ⌘S to Notes via background keys · seen after 131 ms\nIt was sent, and nothing has shown yet.")
        result.effect = "confirmed"
        result.suggestion = nil
        result.notices = [Notice(kind: "windowOpened", message: "Opened window 3 “Save”.")]
        #expect(Render.action(result) == "sent ⌘S to Notes via background keys · seen after 131 ms\n! Opened window 3 “Save”.")
    }

    @Test func aSetThatLeftAnotherValueSaysToCheckIt() {
        let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 9)
        let performed = "set slider “Zoom” (k1) to “150”" + HeldValue.addition("100")
        var result = ActionResult(app: app, window: nil, element: nil, performed: performed, via: "AX", effect: "unverifiable", suggestion: "Check it.")
        #expect(Render.action(result) == performed + " via AX\nCheck it.")
        result.changes = [UIChange(kind: "changed", node: UINode(ref: "k1", role: "AXSlider", value: "100"))]
        result.settledMilliseconds = 300
        #expect(Render.action(result).hasSuffix("\nCheck it."))
    }

    @Test func anActionSaysWhereTheKeyboardFocusWent() {
        let finder = AppRef(name: "Finder", bundleIdentifier: "com.apple.finder", pid: 10)
        var result = ActionResult(
            app: finder, window: nil, element: nil, performed: "sent key return", via: "AX",
            changes: [UIChange(kind: "removed", node: UINode(ref: "e68", role: "AXTextField", value: "notes.txt"))], settledMilliseconds: 650
        )
        let before = Render.action(result)
        #expect(before == "sent key return via AX · settled in 650 ms\nChanges:\n  - e68 textfield \"notes.txt\"")
        result.focus = FocusMove(element: UINode(ref: "e122", role: "AXTextField", value: "notes.txt", hit: Point(x: 40, y: 12)), selectedText: "notes")
        #expect(Render.action(result) == before + "\nKeyboard focus is now in e122 textfield \"notes.txt\" @40,12 with “notes” selected.")
        result.focus?.selectedText = String(repeating: "n", count: 70)
        #expect(Render.action(result).hasSuffix(" with “\(String(repeating: "n", count: 60))…” selected."))
        result.focus?.selectedText = nil
        #expect(Render.action(result) == before + "\nKeyboard focus is now in e122 textfield \"notes.txt\" @40,12")
    }
}
