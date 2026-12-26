import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

private func command(_ line: String) -> LiveLines.Command? {
    if case .command(let command) = LiveLines.parse(line) { return command }
    return nil
}

private func problem(_ line: String) -> String? {
    if case .problem(let message) = LiveLines.parse(line) { return message }
    return nil
}

private typealias Expected = HarnessClient.Expectation

private let save = LiveLines.Target.named(role: "button", label: "Save")
private let named = LiveLines.Target.identifier("save-button")

@Suite struct LiveElementFormTests {
    @Test func everyLineThatTakesAnElementTakesEveryForm() {
        let forms: [(String, LiveLines.Target)] = [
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
        #expect(LiveLines.Target.identifier("name", role: "textfield").selector == ElementSelector(role: "textfield", identifier: "name"))
        #expect(LiveLines.Target.named(role: "securefield", label: "PIN").selector == ElementSelector(text: "PIN", role: "AXSecureTextField"))
        #expect(LiveLines.Target.named(role: "screen", label: "Home").selector == ElementSelector(text: "Home"))
    }

    @Test func whatAListingPrintsNamesTheElement() {
        for node in [
            UINode(ref: "e1", role: "AXWebArea", label: "To do"), UINode(ref: "e2", role: "AXCheckBox", subrole: "AXSwitch", label: "Wi-Fi"),
            UINode(ref: "e3", role: "AXButton", identifier: "close"), UINode(ref: "e4", role: "AXTextField", identifier: "first name"),
        ] {
            let printed = String(LiveLines.element(node).dropFirst(node.ref.count + 1))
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
        #expect(command(#"press Say "hi""#) == .act(.press, element: .label(#"Say "hi""#), text: nil))
        #expect(problem(#"set Name "Ada""#)?.hasPrefix("set needs an element first") == true)
        #expect(problem(#"scroll down "Notes""#) == #"scroll needs a target before the direction, like scroll "Notes" down"#)
        #expect(problem(#"press button "Save"#) == "press needs a closing double quote after the label")
        #expect(problem(#"press button "Save" now"#) == "press takes one element; nothing goes after the label's closing quote")
        #expect(problem("press #save now") == "press takes one element; nothing goes after #save")
        #expect(command("press #") == .act(.press, element: .label("#"), text: nil))
    }
}

@Suite struct LiveNewParsingTests {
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
        #expect(command("wait gone") == .waitFor(.label("gone")))
        #expect(command(#"wait "gone fishing""#) == .waitFor(.label("gone fishing")))
        #expect(command(#"wait gone "Loading" within 60"#) == .waitFor(.label("Loading"), gone: true, timeout: 60))
        #expect(command(#"wait "Saved" within 2.5s"#) == .waitFor(.label("Saved"), timeout: 2.5))
        #expect(command("wait Saved within 60") == .waitFor(.label("Saved within 60")))
        #expect(command(#"wait button "Done""#) == .waitFor(.named(role: "button", label: "Done")))
        #expect(command("wait gone #sheet within 3") == .waitFor(.identifier("sheet"), gone: true, timeout: 3))
        #expect(command("wait e12") == .waitFor(.label("e12")))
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
        #expect(problem(#"expect "Name""#)?.hasPrefix("expect needs how the element should be after it: a state (on, off, enabled") == true)
        #expect(problem(#"expect "Name" Ada"#)?.hasPrefix("expect takes a state (on, off, enabled") == true)
        #expect(problem(#"expect "Name" "Ada"#) == "expect needs a closing double quote after the text")
        #expect(problem(#"expect "Name"#) == "expect needs a closing double quote after the label")
    }

    @Test func pasteAndPointer() {
        #expect(command(#"paste a\nb"#) == .act(.paste, element: nil, text: "a\nb"))
        #expect(problem("paste") == "paste needs the text to paste, like paste hello")
        #expect(command("hover 12,40 3") == .hold(.hover, .point(Point(x: 12, y: 40)), seconds: 3))
        #expect(command(#"long-press "Photo" 2s"#) == .hold(.longPress, .element(.label("Photo")), seconds: 2))
        #expect(problem("hover") == "hover needs a target: \(LiveLines.pointerTargets)")
        #expect(problem("hover Help") == "hover takes \(LiveLines.pointerTargets)")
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
        #expect(problem("menus File >") == "menus takes nothing, or menu titles separated by >, like menus File > Open Recent")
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

    @Test func tabsAndTheRest() {
        #expect(command("tabs") == .tabs)
        #expect(command("tab Inbox") == .tab(.label("Inbox")))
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
        for bad in ["record", "record stop max=3", "record start a b", "record pause"] {
            #expect(problem(bad)?.hasPrefix("write record start [<file>] [max=<seconds>], or record stop [<id>]") == true, "\(bad)")
        }
    }

    @Test func whatOnlyReads() {
        let reading = ["look", "find x", "see", "read page", "read e1", "wait x", "wait", "expect e1 on", "menus", "windows", "tabs", "clipboard", "help", "device list", "build status b"]
        let acting = [
            "press e1", "press tab", "set e1 x", "focus e1", "paste x", "click e1", "hover e1", "swipe e1 up", "drag e1 to e2", "menu File", "window close", "tab x",
            "close-tab x", "reload", "launch", "quit", "device boot", "build", "record start", "record stop",
        ]
        #expect(reading.allSatisfy { command($0)?.onlyReads == true })
        #expect(acting.allSatisfy { command($0)?.onlyReads == false })
    }
}

@Suite struct LiveDeviceLineTests {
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

@Suite struct LiveNewReplyTests {
    private func items(_ count: Int, length: Int = 1) -> [CollectMethod.Item] {
        (1...count).map { CollectMethod.Item(ref: "r\($0)", text: "Row \($0)" + String(repeating: "x", count: length), links: []) }
    }

    @Test func aListSaysHowManyAndWhyItStopped() {
        let two = [CollectMethod.Item(ref: "r1", text: "a\n b", links: []), CollectMethod.Item(ref: "r2", text: "c", links: [])]
        #expect(LiveLines.items(two, stopped: "end", columns: nil, role: "AXGroup", until: nil) == "2 items, to the end of the list: r1 a | b; r2 c")
        #expect(LiveLines.items(two, stopped: "until", columns: ["K", "V"], role: "row", until: "c") == "2 rows, the last one holding the text: K | V; r1 a | b; r2 c")
        #expect(LiveLines.items([two[1]], stopped: "end", columns: nil, role: "row", until: "z").hasPrefix(#"1 row, to the end of the list, and none holds "z": "#))
    }

    @Test func aLongListKeepsTheEndItWasReadFor() {
        let long = items(300, length: 100)
        let whole = LiveLines.items(long, stopped: "end", columns: nil, role: "row", until: nil)
        #expect(whole.contains(": r1 Row 1x") && whole.hasSuffix("more; read until <text> or max <n> gives a part)") && whole.count < LiveLines.listReadLimit + 200)
        let until = LiveLines.items(long, stopped: "until", columns: nil, role: "row", until: "Row 300")
        #expect(until.contains(" before these); r") && until.contains("; r300 Row 300x") && !until.contains("r1 Row 1x"))
    }

    @Test func theListInsideAnElement() {
        func group(_ ref: String, _ role: String = "AXGroup", _ children: [UINode] = []) -> UINode { UINode(ref: ref, role: role, children: children) }
        let web = group("w", "AXWebArea", [
            group("nav", "AXList", [group("a")]), group("ul", "AXList", [group("b"), group("c"), group("d", "AXLink")]),
        ])
        #expect(LiveLines.list(in: web) == LiveLines.ItemList(within: "ul", roles: ["AXGroup"]))
        #expect(LiveLines.list(in: group("s", "AXScrollArea", [group("a", "AXButton"), group("b", "AXButton")])) == LiveLines.ItemList(within: "s", roles: ["AXButton"]))
        #expect(LiveLines.list(in: group("s", "AXGroup", [group("a", "AXRow")])) == LiveLines.ItemList(within: "s", roles: ["row"]))
        #expect(LiveLines.list(in: UINode(ref: "s", role: "AXGroup", children: [UINode(ref: "x", role: "AXGroup", subrole: "AXDocumentArticle")])) == LiveLines.ItemList(within: "s", roles: ["article"]))
        let flattened = group("u", "AXList", [group("m", "AXListMarker"), group("a", "AXStaticText"), group("n", "AXListMarker"), group("b", "AXStaticText")])
        #expect(LiveLines.list(in: flattened) == LiveLines.ItemList(within: "u", roles: ["AXGroup", "AXStaticText"]))
        #expect(LiveLines.list(in: group("t", "AXTextArea")) == nil)
    }

    @Test func whenAPlainReadIsntAllOfAList() {
        func result(_ role: String, table: ReadMethod.Table? = nil, notices: [Notice] = []) -> ReadMethod.Result {
            ReadMethod.Result(app: app, window: window, element: UINode(ref: "e1", role: role), text: "x", links: [], table: table, notices: notices)
        }
        let partial = Notice(kind: "partialList", message: "This reads a scrolling list, which shows only the rows on screen; `collect` scrolls it.")
        #expect(LiveLines.showsPartOfList(result("AXScrollArea", notices: [partial])))
        #expect(!LiveLines.showsPartOfList(result("AXWindow", notices: [partial])))
        #expect(!LiveLines.showsPartOfList(result("AXList")))
        #expect(LiveLines.showsPartOfList(result("AXTable", table: .init(columns: [], rows: [["a"]], first: 0, total: 2))))
        #expect(!LiveLines.showsPartOfList(result("AXTable", table: .init(columns: [], rows: [["a"]], first: 0, total: 1))))
        #expect(LiveLines.read(result("AXWindow", notices: [partial])) == "x (note: it holds a list that shows only its rows on screen; read the list itself to read it to its end)")
    }

    @Test func findSaysWhereEachIs() {
        let hidden = FindMethod.Match(node: UINode(ref: "e1", role: "AXButton", label: "Delete"), path: ["row \"eggs\""])
        let shown = FindMethod.Match(node: UINode(ref: "e2", role: "AXButton", label: "Delete", hit: Point(x: 1, y: 1)), path: [])
        #expect(LiveLines.found(.init(window: window, matches: [hidden, shown], notices: []), .label("Delete")) == #"e1 button "Delete" in row "eggs" (out of view) | e2 button "Delete""#)
        #expect(LiveLines.found(.init(window: window, matches: [], notices: []), save) == #"nothing matches button "Save""#)
    }

    @Test func menusWindowsTabsAndClipboard() {
        func item(_ title: String, enabled: Bool = true, shortcut: String? = nil, separator: Bool = false, submenu: Bool = false) -> MenuMethod.Item {
            MenuMethod.Item(title: title, enabled: enabled, shortcut: shortcut, mark: nil, isSeparator: separator, hasSubmenu: submenu, children: [])
        }
        let menu = MenuMethod.Result(app: app, items: [item("New", shortcut: "⌘N"), item("", separator: true), item("Open Recent", submenu: true), item("Save", enabled: false, shortcut: "⌘S")])
        #expect(LiveLines.menus(menu) == "New ⌘N | Open Recent › | Save ⌘S disabled")
        #expect(LiveLines.windows([window]) == #"7 "Fixture" 400x300 at 10,20 focused main"#)
        #expect(LiveLines.windows([]) == "no windows")
        let tabs = [UINode(ref: "t1", role: "AXRadioButton", label: "Inbox (3)", selected: true), UINode(ref: "t2", role: "AXRadioButton", label: "Inbox")]
        #expect(LiveLines.tabs(.init(window: window, tabs: tabs, url: "https://a.com")) == #"t1 tab "Inbox (3)" selected | t2 tab "Inbox" | showing https://a.com"#)
        #expect(LiveLines.clipboard(.init(types: [], text: nil, concealed: false, items: 0)) == "(empty)")
        #expect(LiveLines.clipboard(.init(types: ["public.png"], text: nil, concealed: false, items: 1)) == "(no text; it holds public.png)")
        #expect(LiveLines.clipboard(.init(types: [], text: "hi", concealed: false, items: 1)) == "hi")
    }

    @Test func aTabByItsTitle() throws {
        let tabs = [UINode(ref: "t1", role: "AXRadioButton", label: "Inbox (3)"), UINode(ref: "t2", role: "AXRadioButton", label: "Inbox")]
        #expect(try LiveLines.tab(titled: "inbox", in: tabs).ref == "t2")
        #expect(try LiveLines.tab(titled: "(3)", in: tabs).ref == "t1")
        #expect(throws: LineProblem(#"2 tabs match "Inb": t1 tab "Inbox (3)"; t2 tab "Inbox". Use one of these refs."#)) { try LiveLines.tab(titled: "Inb", in: tabs) }
        #expect(throws: LineProblem(#"no tab matches "z"; there are t1 tab "Inbox (3)"; t2 tab "Inbox""#)) { try LiveLines.tab(titled: "z", in: tabs) }
    }

    @Test func theCloseButtonOfATab() {
        let mute = UINode(ref: "b1", role: "AXButton", label: "Mute"), close = UINode(ref: "b2", role: "AXButton", label: "Close tab")
        func tab(_ children: [UINode]) -> UINode { UINode(ref: "t1", role: "AXRadioButton", label: "One", children: children) }
        #expect(LiveLines.closeButton(in: tab([mute, close]))?.ref == "b2")
        #expect(LiveLines.closeButton(in: tab([mute]))?.ref == "b1")
        #expect(LiveLines.closeButton(in: tab([])) == nil)
    }
}
