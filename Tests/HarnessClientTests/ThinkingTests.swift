import Foundation
@testable import HarnessClient
import HarnessProtocol
import Synchronization
import Testing

/// Answers with what it was given to say, a few letters at a time, and keeps what it was asked.
private final class ScriptedThinker: Thinker {
    let name = "Scripted"
    let takesPictures: Bool
    private let state: Mutex<(answers: [String], asked: [String], pictures: [String?])>
    var asked: [String] { state.withLock { $0.asked } }
    var pictures: [String?] { state.withLock { $0.pictures } }

    init(_ answers: [String], takesPictures: Bool = false) {
        self.takesPictures = takesPictures
        state = Mutex((answers, [], []))
    }

    func prepare() {}
    func cancel() {}
    func ask(_ message: String, picture: String?, startsAnew: Bool, hear: (String) throws -> Void) throws {
        let answer = state.withLock { state in
            state.asked.append(message)
            state.pictures.append(picture)
            return state.answers.isEmpty ? "done" : state.answers.removeFirst()
        }
        for start in stride(from: 0, to: answer.count, by: 5) {
            let from = answer.index(answer.startIndex, offsetBy: start)
            try hear(String(answer[from..<(answer.index(from, offsetBy: 5, limitedBy: answer.endIndex) ?? answer.endIndex)]))
        }
    }
}

/// A window with a counter, a field and a sheet, as far as the loop sees one.
private final class Window {
    var openApps: [String] = []
    var ran: [String] = []
    var forward: [String] = []
    var sheet = false
    var count = 0
    var name = ""

    func run(_ lines: [String], _ app: String) -> [AnswerPiece] {
        lines.map { line in
            if line == "look" {
                return .reply(#"w1 window "Test" | w2 text "\#(count)" #count | w3 button "Increment" | w4 textfield "Name" = "\#(name)" | w5 button "Show Sheet""# + (sheet ? #" | w6 sheet | w7 button "Done""# : ""), to: line)
            }
            ran.append("\(app): \(line)")
            switch line {
            case "press w3", #"press "Increment""#: count += 1
            case "press w5", #"press "Show Sheet""#:
                sheet = true
                return .reply(#"+ w6 sheet; + w7 button "Done""#, to: line)
            case "press w7", #"press "Done""#: sheet = false
            case let line where line.hasPrefix("set "): name = line.split(separator: " ").last.map { Lines.unquoted(String($0)) } ?? ""
            case "launch": break
            case #"press "Delete""#:
                let text = "The user was asked “Press “Delete” in Test?” and said no, so it wasn't done."
                return .failure(text, of: line, error: RPCError(code: RPCErrorCode.declined, message: text))
            default: return .failure("Nothing matches that.", of: line, error: LineProblem("Nothing matches that."))
            }
            return .reply("done", to: line)
        }
    }

    func work(_ request: String, _ thinker: any Thinker, inBackground: Bool = false, steps: (String) -> Void = { _ in }) throws -> TalkSession.Outcome {
        try withoutActuallyEscaping(steps) { steps in
            try ThinkingLoop(openApps: openApps, run: run, bringForward: inBackground ? nil : { self.forward.append($0) }, isCancelled: { false }, step: steps).work(request, app: "42", with: thinker)
        }
    }
}

@Suite struct ThinkingLoopTests {
    @Test func theLinesOfAnAnswerRunInOrder() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press w3\npress w3\ndone"]))
        var steps: [String] = []
        #expect(try window.work("press it twice", thinker) { steps.append($0) }.succeeded)
        #expect(window.ran == ["42: press w3", "42: press w3"])
        #expect(steps == ["press w3", "press w3"])
        #expect(thinker.asked.count == 1)
        #expect(thinker.asked[0].hasPrefix("Window of the app in front: w1 window"))
        #expect(thinker.asked[0].hasSuffix("\nThe user says now: press it twice\nThey have finished."))
    }

    @Test func doneWithSomethingNewOpenIsLookedAtOnce() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press \"Show Sheet\"\ndone", "press \"Done\"\ndone"]))
        #expect(try window.work("open the sheet and close it", thinker).succeeded)
        #expect(!window.sheet)
        #expect(thinker.asked[1].contains("w6 sheet"))
        let (other, stays) = (Window(), ScriptedThinker(["press w5\ndone", "done"]))
        #expect(try other.work("open the sheet", stays).succeeded)
        #expect(other.sheet)
        #expect(stays.asked.count == 2)
    }

    @Test func afterAFailureTheRestIsLeftAndTheWindowShownAgain() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press \"Nope\"\npress w3\ndone", "press w3\ndone"]))
        #expect(try window.work("add one", thinker).succeeded)
        #expect(window.count == 1)
        #expect(thinker.asked[1].contains("press \"Nope\" -> ! Nothing matches that."))
    }

    @Test func aSentenceAmongTheLinesIsSkipped() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["OBSERVATION: it shows 0.\npress w3\ndone"]))
        #expect(try window.work("add one", thinker).succeeded)
        #expect(window.count == 1)
        #expect(thinker.asked.count == 1)
    }

    @Test func theThinkerIsToldWhatWasDoneAndWhatIsOpen() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["done"]))
        window.openApps = ["Safari", "Notes"]
        _ = try ThinkingLoop(openApps: window.openApps, run: window.run, isCancelled: { false }, step: { _ in })
            .work("open Safari, no, Notes", done: ["open Safari: open Safari -> launched"], app: "a.safari", with: thinker)
        #expect(thinker.asked[0].hasPrefix("Open apps: Safari, Notes\nWindow of a.safari: "))
        #expect(thinker.asked[0].contains("\nThe user says now: open Safari, no, Notes\nThey have finished.\nAlready done of it:\nopen Safari: open Safari -> launched"))
    }

    @Test func theAppInFrontIsNamedAndOthersToo() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["app Safari\nlook", "done"]))
        _ = try ThinkingLoop(openApps: ["Firefox"], startingName: "Firefox", run: window.run, isCancelled: { false }, step: { _ in })
            .work("in Chrome, open the first one", app: "42", with: thinker)
        #expect(thinker.asked[0].contains("\nWindow of Firefox, the app in front: w1 window"))
        #expect(thinker.asked[1].contains("\nWindow of Safari: w1 window"))
    }

    @Test func theThinkerIsToldAllThatWasSaidAndDone() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press w3\nsay It is 1.\ndone", "ask Which one?", "listen", "done"]))
        let history = TalkHistory()
        let loop = ThinkingLoop(history: history, startingName: "Notes", run: window.run, isCancelled: { false }, step: { _ in })
        func ask(_ words: String) throws -> TalkSession.Outcome { try loop.work(words, number: history.said(words, in: "Notes"), app: "42", with: thinker) }
        history.said("Scroll up.", in: "Notes")
        history.ottoDid("scroll up", in: "Notes", reply: "scrolled")
        #expect(try ask("Add one.").reply == "It is 1.")
        #expect(thinker.asked[0].contains("“Scroll up.”\nOtto did by itself, in Notes: scroll up -> scrolled\n\nWindow of Notes, the app in front: "))
        #expect(!thinker.asked[0].contains("you were waiting for"))
        let asked = try ask("Press it.")
        #expect(asked.awaitsMore && asked.reply == "Which one?")
        #expect(try ask("Now write this.").awaitsMore)
        _ = try ask("Hello.")
        #expect(thinker.asked[3].contains("""
            The user said, with Notes in front: “Add one.”
            You did, in Notes: press w3 -> = done
            You told the user: It is 1.
            The user said, with Notes in front: “Press it.”
            You asked the user: Which one?
            The user said, with Notes in front: “Now write this.”
            You waited for what the user says next.

            Window of
            """))
        #expect(thinker.asked[3].contains("\nThe user says now: Hello.\nThis is what you were waiting for:"))
        #expect(!thinker.asked[3].contains("“Hello.”"))
    }

    @Test func onlyTheNewestIsToldAndTheRestCanBeLookedUp() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["earlier trail 7", "done"]))
        let history = TalkHistory()
        for number in 0..<(TalkHistory.mostTold + 20) { history.said("trail \(number)", in: nil) }
        _ = try ThinkingLoop(history: history, run: window.run, isCancelled: { false }, step: { _ in }).work("which was it?", app: "42", with: thinker)
        #expect(thinker.asked[0].contains("(20 older ones are left out"))
        #expect(!thinker.asked[0].contains("“trail 7”") && thinker.asked[0].contains("“trail 20”"))
        #expect(thinker.asked[1].contains("The user said: “trail 7”"))
        #expect(history.find("nothing like it") == nil)
        let long = TalkHistory()
        for _ in 0..<20 { long.said(String(repeating: "a", count: 3_900), in: nil) }
        #expect((long.told(before: .max)?.count ?? .max) < TalkHistory.mostCharacters + 1_000)
    }

    @Test func itCanStartWithNoAppInFront() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press w3", "app Notes\npress w3\ndone"]))
        let outcome = try ThinkingLoop(run: window.run, bringForward: { window.forward.append($0) }, isCancelled: { false }, step: { _ in }).work("open Notes and add one", app: nil, with: thinker)
        #expect(outcome.succeeded && outcome.app == "Notes")
        #expect(window.ran == ["Notes: launch", "Notes: press w3"])
        #expect(thinker.asked[0].hasPrefix("No app is in front that you can work in"))
        #expect(thinker.asked[1].contains("press w3 -> ! no app is in front"))
        #expect(thinker.pictures == [nil, nil])
    }

    @Test func anAppWithoutAWindowIsNamedAsSuch() throws {
        let thinker = ScriptedThinker(["say It has no window.\ndone"])
        let run: ([String], String) -> [AnswerPiece] = { lines, _ in lines.map { .failure("Trailchat has no windows open.", of: $0, error: RPCError(code: RPCErrorCode.notFound, message: "Trailchat has no windows open.")) } }
        _ = try ThinkingLoop(startingName: "Trailchat", run: run, isCancelled: { false }, step: { _ in }).work("scroll up", app: "42", with: thinker)
        #expect(thinker.asked[0].contains("Trailchat has no windows open.\nSo nothing can be scrolled"))
    }

    @Test func whatIsNotMeantForItIsLeftAlone() throws {
        let window = Window()
        let outcome = try window.work("are you coming to lunch?", ScriptedThinker(["ignore\npress w3"]))
        #expect(outcome.wasIgnored && outcome.succeeded)
        #expect(window.ran.isEmpty)
    }

    /// The lines that were run.
    private final class Ran {
        var lines: [String] = []
    }

    /// Runs lines in a window whose listing is `listing`, and pictures it.
    private func pictured(_ listing: String, _ ran: Ran) -> ([String], String) -> [AnswerPiece] {
        { lines, _ in
            lines.map { line in
                if line == "look" { return .reply(listing, to: line) }
                ran.lines.append(line)
                var piece = AnswerPiece.reply("picture 10x10", to: line)
                guard line == "see" else { return piece }
                let app = AppRef(name: "Trails", bundleIdentifier: nil, pid: 1)
                let window = WindowInfo(
                    id: 7, app: app, title: "Trails", frame: Rect(x: 0, y: 0, width: 10, height: 10), onScreen: true, minimized: false, focused: true, main: true, subrole: nil, hasSheet: false
                )
                piece.picture = ScreenshotMethod.Result(window: window, pngBase64: "UE5H", width: 10, height: 10, scale: 1, crop: nil, notices: [])
                return piece
            }
        }
    }

    private static let full = "w1 window \"Trails\" | " + (2...12).map { "w\($0) button \"Trail \($0)\"" }.joined(separator: " | ")

    @Test func aWindowThatTellsNothingIsShownAsAPicture() throws {
        let ran = Ran()
        let thinker = ScriptedThinker(["click 40,20\nlook", "done"], takesPictures: true)
        let loop = ThinkingLoop(run: pictured("w1 window \"Trails\" | w2 group", ran), isCancelled: { false }, step: { _ in })
        #expect(try loop.work("open the first one", app: "42", with: thinker).succeeded)
        #expect(thinker.pictures == ["UE5H", "UE5H"])
        #expect(ran.lines == ["see", "click 40,20", "see"])
    }

    @Test func aPictureIsGivenWhenItIsAskedFor() throws {
        let ran = Ran()
        let thinker = ScriptedThinker(["see\npress w2", "click 40,20\ndone"], takesPictures: true)
        let loop = ThinkingLoop(run: pictured(Self.full, ran), isCancelled: { false }, step: { _ in })
        #expect(try loop.work("click the cat", app: "42", with: thinker).succeeded)
        #expect(thinker.pictures == [nil, "UE5H"])
        #expect(ran.lines == ["see", "click 40,20"])
    }

    @Test func oneThatTakesNoPicturesIsSentNone() throws {
        let ran = Ran()
        let thinker = ScriptedThinker(["done"])
        let loop = ThinkingLoop(run: pictured("w1 window \"Trails\"", ran), isCancelled: { false }, step: { _ in })
        _ = try loop.work("open the first one", app: "42", with: thinker)
        #expect(thinker.pictures == [nil])
        #expect(ran.lines.isEmpty)
    }

    @Test func aPictureHasTheFormOfItsServer() {
        #expect(ModelThinker.image("UE5H", isAnthropic: true)["source"]?["data"]?.stringValue == "UE5H")
        #expect(ModelThinker.image("UE5H", isAnthropic: false)["image_url"]?["url"]?.stringValue == "data:image/png;base64,UE5H")
        #expect(ModelThinker.problem(status: 400, body: Data(), name: "x").mayBePicture)
        #expect(!ModelThinker.problem(status: 401, body: Data(), name: "x").mayBePicture)
    }

    @Test func aPageThatIsReadIsPassedOnWhole() {
        let page = "= " + String(repeating: "word ", count: 2_000) + "the last comment"
        #expect(ThinkingLoop.shown(page, of: "read page") == page)
        #expect(ThinkingLoop.shown(page, of: "press w3").count == ThinkingLoop.mostOfReply)
        let book = String(repeating: "a", count: ThinkingLoop.mostRead + 5)
        #expect(ThinkingLoop.shown(book, of: "read w7").hasSuffix("(cut here, 5 characters are left: read one element, or find a text)"))
    }

    @Test func aNoFromTheUserEndsIt() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press \"Delete\"\npress w3", "press w3\ndone"]))
        let outcome = try window.work("delete it", thinker)
        #expect(outcome.wasDeclined)
        #expect(outcome.reply == "You said no, so it stopped there.")
        #expect(thinker.asked.count == 1)
        #expect(window.count == 0)
    }

    /// Works out “add two” while the user says `words` after the first line has run.
    private func interrupted(by words: String, _ thinker: ScriptedThinker, _ window: Window) throws -> (outcome: TalkSession.Outcome, unheard: [String]) {
        let meanwhile = SaidMeanwhile()
        let run: ([String], String) -> [AnswerPiece] = { lines, app in
            if lines != ["look"], window.ran.isEmpty { meanwhile.add(words) }
            return window.run(lines, app)
        }
        let outcome = try ThinkingLoop(run: run, isCancelled: { false }, step: { _ in }).work("add two", meanwhile: meanwhile, app: "42", with: thinker)
        return (outcome, meanwhile.close())
    }

    @Test func whatIsSaidMeanwhileComesWithTheNextMessageAndStopsNothing() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press w3\npress w3\nlook", "set w4 Ada\ndone"]))
        let (outcome, unheard) = try interrupted(by: "Put Ada in too.", thinker, window)
        #expect(outcome.succeeded && unheard.isEmpty)
        #expect(window.count == 2 && window.name == "Ada")
        #expect(thinker.asked[1].contains("\nMeanwhile the user said: Put Ada in too.\nGo on"))
    }

    /// Works out `first`, which ends at a comma, while the user goes on with `more`.
    private func goingOn(_ first: String, _ more: [String], _ thinker: ScriptedThinker, _ window: Window) throws -> TalkSession.Outcome {
        let meanwhile = SaidMeanwhile(isSpeaking: true)
        Thread {
            for words in more {
                Thread.sleep(forTimeInterval: 0.03)
                meanwhile.add(words, isSpeaking: true)
            }
            Thread.sleep(forTimeInterval: 0.03)
            meanwhile.pause()
        }.start()
        return try ThinkingLoop(run: window.run, isCancelled: { false }, step: { _ in }).work(first, meanwhile: meanwhile, app: "42", with: thinker)
    }

    @Test func aSentenceThatGoesOnStaysOneRequest() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["listen", "listen", "set w4 Ada\ndone"]))
        #expect(try goingOn("Put the name Ada,", ["or no,", "just Ada in."], thinker, window).succeeded)
        #expect(window.name == "Ada")
        #expect(thinker.asked.last?.contains("The user went on. All of it now: Put the name Ada, or no, just Ada in.\n") == true)
    }

    @Test func whoeverPausesInTheMiddleIsWaitedForAsBefore() throws {
        let outcome = try goingOn("Now write this,", [], ScriptedThinker(["listen"]), Window())
        #expect(outcome.awaitsMore)
    }

    @Test func whatIsSaidAsARequestEndsGoesOnInTheSameConversation() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press w3\npress w3\ndone", "set w4 Ada\ndone"]))
        let (outcome, unheard) = try interrupted(by: "Then put Ada in.", thinker, window)
        #expect(outcome.succeeded && unheard.isEmpty && window.count == 2 && window.name == "Ada")
        #expect(thinker.asked[1].hasSuffix("\nThe user went on: Then put Ada in.\nThey have finished."))
    }

    @Test func anAnswerIsShownBeforeWhatComesAfterIt() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press w3\nsay It is 1.\ndone"]))
        let (outcome, unheard) = try interrupted(by: "Then close it.", thinker, window)
        #expect(outcome.reply == "It is 1." && unheard == ["Then close it."])
        #expect(thinker.asked.count == 1)
    }

    @Test func whatIsSaidMeanwhileToSomebodyElseEndsNothing() throws {
        let (window, thinker) = (Window(), ScriptedThinker(["press w3\nlook", "ignore\npress w3\ndone"]))
        #expect(try interrupted(by: "I'll call you back.", thinker, window).outcome.succeeded)
        #expect(window.count == 2)
    }

    @Test func aRequestThatHasEndedTakesNoMoreWords() {
        let meanwhile = SaidMeanwhile()
        #expect(meanwhile.add("one"))
        #expect(meanwhile.take() == ["one"])
        #expect(meanwhile.add("two"))
        #expect(meanwhile.close() == ["two"])
        #expect(!meanwhile.add("three") && meanwhile.close().isEmpty)
    }

    @Test func aLongerAnswerHasPoints() throws {
        let outcome = try Window().work("what is open?", ScriptedThinker(["say Two things are open.\nitem \"Notes\"\nitem Trails, with a sheet\ndone"]))
        #expect(outcome.reply == "Two things are open.")
        #expect(outcome.points == ["Notes", "Trails, with a sheet"])
    }

    @Test func whatIsSaidIsTheReply() throws {
        #expect(try Window().work("what is the count?", ScriptedThinker(["say \"It is 0.\"\ndone"])).reply == "It is 0.")
        #expect(try Window().work("what is the count?", ScriptedThinker(["say It is 0."])).reply == "It is 0.")
    }

    @Test func linesCanGoToAnotherApp() throws {
        let window = Window()
        #expect(try window.work("add one in Notes", ScriptedThinker(["app Notes\npress w3\ndone"])).succeeded)
        #expect(window.ran == ["Notes: launch", "Notes: press w3"])
        #expect(window.forward == ["Notes"])
        #expect(try window.work("add one in Notes", ScriptedThinker(["app Notes\ndone"])).app == "Notes")
        window.forward = ["Notes"]
        let behind = ScriptedThinker(["app Notes\npress w3\ndone"])
        #expect(try window.work("add one in Notes", behind, inBackground: true).succeeded)
        #expect(window.forward == ["Notes"])
        #expect(behind.asked[0].contains("Done in the background"))
    }

    @Test func itStopsWhenItRepeatsItselfAndSaysHowThingsStand() throws {
        let thinker = ScriptedThinker(["press w3\npress \"Nope\"", "press \"Nope\"", "press \"Nope\"", "press \"Nope\"", "press w3\nsay \"One was added; Nope isn't there.\""])
        let window = Window()
        #expect(try window.work("add one and press Nope", thinker) == .init(succeeded: false, reply: "One was added; Nope isn't there."))
        #expect(window.count == 1)
        #expect(thinker.asked.count == 5)
        #expect(thinker.asked[4].contains("Stop here"))
    }

    @Test func aLongRequestGoesOnAndEndsAtTheLimit() throws {
        let long = ScriptedThinker((0..<20).map { "set \"Name\" n\($0)\nlook" } + ["done"])
        #expect(try Window().work("try twenty names", long).succeeded)
        let endless = ScriptedThinker((0..<99).map { "set \"Name\" n\($0)\nlook" })
        #expect(try Window().work("try names", endless) == .init(succeeded: false, reply: "Scripted got stuck, so it was left where it is."))
        #expect(endless.asked.count == ThinkingLoop.mostTurns + 1)
    }

    @Test func marksAroundALineAreTakenOff() {
        #expect(ThinkingLoop.cleaned("= press w3") == "press w3")
        #expect(ThinkingLoop.cleaned("- `press w3`") == "press w3")
        #expect(ThinkingLoop.cleaned("```") == "")
        #expect(ThinkingLoop.cleaned("type: See you: at ten.") == "type See you: at ten.")
        #expect(ThinkingLoop.cleaned("say: Done.") == "say Done.")
        #expect(ThinkingLoop.cleaned("note: this is all") == "note: this is all")
        #expect(ThinkingLoop.cleaned("press #17", listing: #"w1 window "Test" | w17 button "Show""#) == "press w17")
        #expect(ThinkingLoop.cleaned("set #17 on", listing: "w1 window | w17 switch off") == "set w17 on")
        #expect(ThinkingLoop.cleaned("press #17", listing: #"w1 window | w3 button #17"#) == "press #17")
        #expect(ThinkingLoop.cleaned("press #save", listing: "w1 window") == "press #save")
    }

    @Test func aServersAnswerIsShownWithoutTheKeyItWasSent() {
        let body = Data(#"{"error":{"message":"Bad header Bearer sk-trail-1"}}"#.utf8)
        let shown = ModelThinker.problem(status: 500, body: body, name: "example.com", key: "sk-trail-1").localizedDescription
        #expect(shown.contains("Bad header Bearer …"))
        #expect(!shown.contains("sk-trail-1"))
        #expect(ModelThinker.hiding("", in: "nothing to hide") == "nothing to hide")
    }

    @Test func aModelsKeyGoesOnlyWhereItIsSafe() throws {
        for near in ["localhost", "127.0.0.1", "192.168.1.20", "10.0.0.2", "172.16.0.1", "studio.local"] { #expect(ModelThinker.isNear(near), "\(near)") }
        for far in ["api.openai.com", "172.32.0.1", "8.8.8.8", "127.0.0.1.example.com", "local"] { #expect(!ModelThinker.isNear(far), "\(far)") }
        #expect(throws: ThinkerProblem.self) { try ModelThinker(address: "http://api.example.com/v1", key: "k", model: "m") }
        #expect(throws: ThinkerProblem.self) { try ModelThinker(address: "https://api.example.com/v1", key: "k", model: "") }
        let claude = try ModelThinker(address: "https://api.anthropic.com/v1", key: "k", model: "m").request([])
        #expect(claude.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(claude.value(forHTTPHeaderField: "x-api-key") == "k")
        let other = try ModelThinker(address: "api.example.com/v1", key: "k", model: "m").request([])
        #expect(other.url?.absoluteString == "https://api.example.com/v1/chat/completions")
        #expect(other.value(forHTTPHeaderField: "Authorization") == "Bearer k")
    }

    @Test func claudeCodeGetsNothingButTheLines() {
        let arguments = CodingAgentThinker.arguments(model: "haiku")
        for (option, value) in [("--tools", ""), ("--setting-sources", "")] {
            #expect(arguments.firstIndex(of: option).map { arguments[$0 + 1] } == value)
        }
        #expect(arguments.contains("--strict-mcp-config"))
    }

    /// Works out four requests in the made-up window with the model `OTTO_TEST_MODEL` names at
    /// `OTTO_TEST_MODEL_ADDRESS`, with the key in `OTTO_TEST_MODEL_KEY`; skipped without them.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OTTO_TEST_MODEL_ADDRESS"] != nil))
    func aRealModelWorksItOut() throws {
        let given = ProcessInfo.processInfo.environment
        let model = try ModelThinker(address: given["OTTO_TEST_MODEL_ADDRESS"] ?? "", key: given["OTTO_TEST_MODEL_KEY"] ?? "", model: given["OTTO_TEST_MODEL"] ?? "")
        model.prepare()
        let window = Window()
        let clock = ContinuousClock()
        for (request, isRight) in [
            ("So, some press the increment button twice", { window.count == 2 }), ("could you put Grace in as the name", { window.name == "Grace" }),
            ("open the sheet, then close it again", { !window.sheet }), ("what does the counter say", { true }),
        ] as [(String, () -> Bool)] {
            var outcome: TalkSession.Outcome?
            window.ran = []
            let took = try clock.measure { outcome = try window.work(request, model) }
            print("\(request) | \(took) | \(window.ran) | \(outcome?.reply ?? "")")
            #expect(outcome?.succeeded == true && isRight(), "\(request)")
        }
    }
}
