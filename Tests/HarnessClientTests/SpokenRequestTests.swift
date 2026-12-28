@testable import HarnessClient
import Testing

private func lines(_ said: String) -> [String]? { SpokenRequest.understood(said)?.lines }

private let shortcut = Lines.shortcutKey

@Suite struct SpokenRequestTests {
    @Test(arguments: [
        ("scroll down", "scroll down"), ("Scroll down.", "scroll down"), ("hey Otto, could you please scroll up a bit?", "scroll up 120"),
        ("scroll up more", "scroll up"), ("write see you in the morning", #"type "see you in the morning""#), ("Scroll down a bit more.", "scroll down 120"), ("scroll down two pages", "scroll down 1200"), ("page down", "scroll down 600"), ("Um, okay, so scroll down.", "scroll down"), ("okay Otto, can you go ahead and scroll up for me", "scroll up"),
        ("So, um, press OK", #"press "OK""#), ("type so well now", #"type "so well now""#), ("scroll to the top", "scroll up 100000"),
        ("go to the bottom of the page", "scroll down 100000"), ("next tab", "tab next"), ("go to the previous tab", "tab previous"), ("Undo that", "key \(shortcut)+z"),
        ("full screen", "window fullscreen"), ("reload the page please", "reload"),
        ("press Save", #"press "Save""#), ("Click on the Sign In button.", #"press "Sign In""#), (#"press "the button""#, #"press "the button""#),
        ("press Next", #"press "Next""#), ("press delete", #"press "delete""#), ("select Inbox", #"select "Inbox""#),
        ("double-click notes.txt", #"click twice "notes.txt""#), ("right click Report", #"click right "Report""#),
        ("press return", "key return"), ("hit the delete key", "key delete"), ("press command shift T", "key cmd+shift+t"), ("press the F5 key", "key f5"),
        ("press down arrow", "key down"),
        ("choose Export from the File menu", #"menu "File" > "Export""#),
        ("turn on Wi-Fi", #"set "Wi-Fi" on"#), ("switch the Bluetooth switch off", #"set "Bluetooth" off"#), ("uncheck Send updates", #"set "Send updates" off"#),
        ("set the volume to 50%", #"set "volume" "50""#), ("set Name to Ada Lovelace", #"set "Name" "Ada Lovelace""#), ("fill in City with Cupertino", #"set "City" "Cupertino""#),
        ("type hello", #"type "hello""#), ("type See you on Saturday, OK?", #"type "See you on Saturday, OK?""#), (#"type say "hi" to C:\temp"#, #"type "say \"hi\" to C:\\temp""#),
        ("type the plan is in the old barn", #"type "the plan is in the old barn""#),
        ("type Ada into the Name field", #"set "Name" "Ada""#), ("enter 95014 in the ZIP code field", #"set "ZIP code" "95014""#),
        ("put Ada in the name field", #"set "name" "Ada""#),
        ("go to example.com", "go example.com"), ("open https://example.com/a?b=c", "open https://example.com/a?b=c"),
    ])
    func aKnownRequestIsOneLine(said: String, line: String) {
        #expect(lines(said) == [line])
        #expect(SpokenRequest.understood(said)?.app == nil)
    }

    @Test(arguments: [
        ("In the background, open Safari", "open Safari"), ("open Safari in the background", "open Safari"), ("Hey, in background: open Safari", "open Safari"),
        ("open Safari, do it in the background please.", "open Safari"), ("okay, do this in the background, open Safari", "open Safari"),
    ])
    func theBackgroundCanBeAskedFor(said: String, request: String) {
        #expect(SpokenRequest.background(said).request == request)
        #expect(SpokenRequest.understood(said)?.inBackground == true)
        #expect(SpokenRequest.understood(said)?.lines == ["launch"])
        #expect(SpokenRequest.understood(request)?.inBackground == false)
    }

    @Test func aTextToTypeKeepsItsWords() {
        #expect(lines("type a dog barks in the background") == [#"type "a dog barks in the background""#])
        #expect(SpokenRequest.background("what is the background colour here").inBackground == false)
        #expect(SpokenRequest.background("In the background, type hello") == ("type hello", true))
    }

    @Test func whatWasHeardLosesOnlyItsFullStop() {
        #expect(SpokenRequest.asTyped("Type hello. ") == "Type hello")
        #expect(SpokenRequest.asTyped("Press, command, shift, T.") == "Press command shift T")
        #expect(SpokenRequest.asTyped("Type yes, thanks.") == "Type yes, thanks")
        #expect(SpokenRequest.asTyped("Type really?") == "Type really?")
        #expect(SpokenRequest.asTyped("Type wait...") == "Type wait...")
    }

    @Test func typingCanEndWithReturn() {
        #expect(lines("type hello and press return") == [#"type "hello""#, "key return"])
    }

    @Test func aRequestCanNameItsApp() {
        #expect(SpokenRequest.understood("open Safari") == SpokenRequest("launch", app: "Safari"))
        #expect(SpokenRequest.understood("launch the Google Chrome app.") == SpokenRequest("launch", app: "Google Chrome"))
        #expect(SpokenRequest.understood("quit Mail") == SpokenRequest("quit", app: "Mail"))
        #expect(SpokenRequest.understood("switch to Notes") == SpokenRequest("launch", "window activate", app: "Notes"))
        #if os(macOS)
        #expect(SpokenRequest.understood("open the Downloads folder") == SpokenRequest("launch ~/Downloads", app: "Finder"))
        #expect(SpokenRequest.understood("open settings") == SpokenRequest("launch", app: "System Settings"))
        #endif
    }

    @Test(arguments: [
        "", "   ", "please", "what's on my screen?", "press it", "click that", "click the first result", "press Save then close the window",
        "open the file I saved yesterday", "open Safari and go to example.com", "find the cheapest flight", "check if the build passed", "check my email",
        "scroll until you see the total", "scroll the sidebar down", "go to the settings page", "close the second tab", "email Sam the report", "press command", "enter the building",
        "set", "turn it on", "summarize this page", "put the kettle on", "put it in the cart", "press Save\nquit",
    ])
    func anythingElseIsLeftAlone(said: String) {
        #expect(lines(said) == nil)
    }

    @Test func everyLineMadeCanBeRead() {
        let requests = SpokenRequest.examples + [
            "zoom in", "zoom out", "reset zoom", "copy", "paste", "back", "forward", "minimize", "exit full screen", "close window", "bring to front", "quit",
            "hover over Help", "scroll to Privacy", "new window", "print", "scroll left a lot", "press page down key",
        ]
        for request in requests {
            guard let known = lines(request) else { Issue.record("\(request) isn't known"); continue }
            for line in known {
                guard case .command = Lines.parse(line) else { Issue.record("\(request) gives \(line), which can't be read"); continue }
            }
        }
    }

    @Test(arguments: ["write this in that app", "Write this in the Claude desktop app.", "type that", "write it down", "write what I just said", "write hello in the Claude app", "type good morning to the team chat"])
    func aTextForSomewhereElseIsNotTypedAsItIs(said: String) {
        #expect(SpokenRequest.understood(said) == nil)
    }
}
