@testable import HarnessClient
import HarnessProtocol
import Synchronization
import Testing

/// The parts found in `said`, as what each comes to, each taken off before the next is looked for.
private func parts(_ said: String, isFinished: Bool = true) -> [String] {
    var words = said.split(separator: " ").map(String.init)[...]
    var found: [String] = []
    while let part = SpokenPart.first(of: words, isFinished: isFinished, after: nil) {
        words = words.dropFirst(part.count)
        switch part.meaning {
        case .known(let request): found.append((request.app.map { "\($0): " } ?? "") + request.lines.joined(separator: ", ") + (request.inBackground ? " behind" : ""))
        case .background: found.append("behind")
        case .unknown: found.append("? " + part.text)
        }
    }
    return found
}

@Suite struct SpokenPartTests {
    /// The scroll is under way before it is said how far, so only the rest is left to do.
    @Test func howFarToScrollCanComeAfterTheScroll() {
        for (said, line) in [("two pages", "scroll down 900"), ("to the bottom", "scroll down 99700"), ("to the top.", "scroll up 100000")] {
            #expect(SpokenRequest.understood(said, after: SpokenRequest("scroll down"))?.lines == [line], "\(said)")
        }
        for said in ["a bit", "half a page"] { #expect(SpokenRequest.understood(said, after: SpokenRequest("scroll down"))?.lines == [], "\(said)") }
        for said in ["two", "two pages of notes", ""] { #expect(SpokenRequest.understood(said, after: SpokenRequest("scroll down")) == nil, "\(said)") }
        #expect(SpokenRequest.understood("two pages", after: SpokenRequest("scroll down 600")) == nil)
        #expect(SpokenRequest.understood("two pages", after: SpokenRequest("next tab")) == nil)
    }

    @Test func aSentenceEndsOnceTheNextHasBegun() {
        func count(_ said: String) -> Int { SpokenPart.handable(in: said.split(separator: " ").map(String.init)[...], after: nil) }
        #expect(count("Open Safari. Go") == 0)
        #expect(count("Open Safari. Go to") == 2)
        #expect(count("Open Safari. Go to example.com. Then find") == 5)
        #expect(count("Open Safari, go to") == 2)
        #expect(count("Press the button twice, then turn") == 4)
        #expect(count("No wait, keep that one") == 0)
        #expect(count("Dear Marta, thank you for the offer") == 0)
        #expect(count("Open Safari and go to example.com") == 0)
        #expect(count("Is Dr. Keller in") == 0)
        #expect(count("“Is it?” she asked") == 2)
        let later = "One two. Three four. Five six".split(separator: " ").map(String.init).dropFirst(2)
        #expect(SpokenPart.handable(in: later, after: nil) == 2)
    }

    @Test func thePlaceIsFoundWhereTheWordsChanged() {
        func rest(_ all: String, _ before: String) -> String {
            SpokenPart.rest(of: all.split(separator: " ").map(String.init), after: before.split(separator: " ").map(String.init)).joined(separator: " ")
        }
        #expect(rest("Go on", "") == "Go on")
        #expect(rest("Open YouTube. Then find", "Open you tube.") == "Then find")
        #expect(rest("Press it 3 times. Go back", "Press it three times.") == "Go back")
        #expect(rest("Open Safari.", "Open Safari.") == "")
        #expect(rest("Open", "Open Safari.") == "")
        #expect(rest("Yes. Yes. Yes. No", "Yes. Yes.") == "Yes. No")
        #expect(rest("Set the colour to grey. Then close it. And open the map", "Set the color to gray. Then clothes it.") == "And open the map")
    }

    @Test func onlyWhatIsKnownThroughoutIsKnown() {
        func isKnown(_ said: String) -> Bool { SpokenPart.known(in: said.split(separator: " ").map(String.init)[...], after: nil) != nil }
        for said in ["Open Safari and scroll down.", "Next tab.", "Open Safari in the background.", "Close this tab.", "scroll down two pages"] { #expect(isKnown(said), "\(said)") }
        for said in ["Open Chrome. No, Safari.", "Close this tab and no wait not this one", "Write an email to Sam saying I'll be late.", "Type hello.", "Now write this."] { #expect(!isKnown(said), "\(said)") }
    }

    @Test(arguments: [
        ("Open Safari and scroll down.", ["Safari: launch", "scroll down"]), ("Open Safari, new tab, then go to example.com", ["Safari: launch", "key \(Lines.shortcutKey)+t", "go example.com"]),
        ("Open Safari. No, Notes.", ["Safari: launch", "? No, Notes."]), ("open Safari in the background and scroll down", ["Safari: launch behind", "scroll down"]),
        ("open Safari, in the background", ["Safari: launch behind"]), ("In the background, open Safari and find me a flight", ["behind", "Safari: launch", "? find me a flight"]),
        ("Press, command, shift, T.", ["key cmd+shift+t"]), ("scroll down two pages", ["scroll down 1200"]),
        ("type salt and pepper, please", [#"type "salt and pepper, please""#]), ("open Notes and type salt and pepper and press return", ["Notes: launch", #"type "salt and pepper", key return"#]),
        ("find a video about salt and pepper", ["? find a video about salt and pepper"]),
    ])
    func whatIsSaidComesApart(said: String, found: [String]) {
        #expect(parts(said).prefix(found.count) == found[...])
    }

    /// The recognizer puts stops in while the user speaks, and takes them back.
    @Test func aStopCountsOnceEnoughFollowsIt() {
        #expect(SpokenPart.first(of: ["press", "save.", "As"], isFinished: false, after: nil)?.text == "press save. As")
        #expect(SpokenPart.first(of: ["Open", "Safari.", "Scroll", "down"], isFinished: false, after: nil)?.text == "Open Safari.")
        #expect(SpokenPart.first(of: ["press", "save", "and"], isFinished: false, after: nil)?.text == "press save")
        #expect(parts("Open Safari. Reload.") == ["Safari: launch", "reload"])
    }

    @Test func aTextWaitsForItsEnd() {
        #expect(parts("type hello", isFinished: false).isEmpty)
        #expect(parts("open Notes and type hello and", isFinished: false) == ["Notes: launch"])
    }
}

@MainActor
@Suite struct WhileSpeakingTests {
    /// Keeps what was run and what was handed on to be worked out.
    private final class Kept: Sendable {
        let ran = Mutex<[String]>([])
        let tasks = Mutex<[ThinkingTask]>([])
        var lines: [String] { ran.withLock { $0 } }
    }

    private static let apps = [
        KnownApp(name: "Safari", id: "a.safari"), KnownApp(name: "Trails", id: "a.trails"), KnownApp(name: "Trails Dev", id: "a.dev"), KnownApp(name: "Google Chrome", id: "a.chrome"),
    ]

    private func model(_ kept: Kept, thinks: Bool = true, missing: String? = nil) -> TalkModel {
        let model = TalkModel { request, app, _ in
            let line = "\(app): " + request.lines.joined(separator: ", ") + (request.inBackground ? " behind" : "")
            kept.ran.withLock { $0.append(line) }
            if let missing, line.contains(missing) { return .init(succeeded: false, reply: "Nothing matches that.", foundNothing: true) }
            return .init(succeeded: true, reply: "launched")
        }
        model.apps = { Self.apps }
        if thinks {
            model.thinking = ("Claude Code", { task, _, _ in
                kept.tasks.withLock { $0.append(task) }
                task.history.told(task.words)
                return .init(succeeded: true, reply: task.words)
            }, {})
        }
        model.open(app: "42", named: "Notes")
        model.listen()
        return model
    }

    /// Lets what was started get as far as it can while the user is still speaking.
    private func settle(_ kept: Kept, until count: Int) async {
        for _ in 0..<2_000 where kept.lines.count < count { await Task.yield() }
        for _ in 0..<50 { await Task.yield() }
    }

    @Test func eachSentenceIsDoneWhileTheKeysAreStillHeld() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("Open Chrome. New")
        for _ in 0..<50 { await Task.yield() }
        #expect(kept.lines.isEmpty)
        model.hear("Open Chrome. New tab. Find me")
        await settle(kept, until: 1)
        #expect(kept.lines.first == "a.chrome: launch")
        await settle(kept, until: 2)
        #expect(kept.lines.count == 2)
        model.submit(heard: "Open Chrome. New tab. Find me a flight.")
        await model.finish()
        #expect(kept.tasks.withLock { $0.map(\.words) } == ["Find me a flight."])
    }

    @Test func onlyAScrollIsBegunBeforeASentenceEnds() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("Scroll down and")
        await settle(kept, until: 1)
        #expect(kept.lines == ["42: scroll down"])
        model.hear("Scroll down and close this tab and")
        for _ in 0..<50 { await Task.yield() }
        #expect(kept.lines.count == 1)
        #expect(model.phase == .listening("Scroll down and close this tab and"))
        model.submit(heard: "Scroll down and close this tab and open Chrome.")
        await model.finish()
        #expect(kept.lines.count == 3)
        #expect(kept.lines.last == "a.chrome: launch")
        #expect(kept.tasks.withLock { $0.isEmpty })
        guard case .done(let steps, _) = model.phase else { Issue.record("\(model.phase)"); return }
        #expect(steps.last == "open Google Chrome")
    }

    @Test func aScrollThatHasBegunGoesTheRestOfTheWay() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("Scroll down")
        await settle(kept, until: 1)
        model.hear("Scroll down two")
        model.submit(heard: "Scroll down two pages.")
        await model.finish()
        #expect(kept.lines.map { $0.split(separator: ":").last } == [" scroll down", " scroll down 900"])
        guard case .done = model.phase else { Issue.record("\(model.phase)"); return }
    }

    /// A scroll that fails while the keys are still held is worked out once, and what follows goes with it.
    @Test func whatFailsBeforeTheEndIsGivenOnce() async {
        for (final, more) in [("Scroll up.", []), ("Scroll up, and then find me a flight.", ["and then find me a flight."])] {
            let given = Mutex<[String]>([])
            let model = TalkModel { _, _, _ in .init(succeeded: false, reply: "Nothing moved.") }
            model.thinking = ("Claude Code", { task, _, _ in
                given.withLock { $0.append(task.words) }
                for _ in 0..<400 { await Task.yield() }
                return .init(succeeded: true, reply: "")
            }, {})
            model.open(app: "42", named: "Notes")
            model.listen()
            model.hear("Scroll up")
            for _ in 0..<100 { await Task.yield() }
            #expect(given.withLock { $0 } == ["Scroll up"])
            model.submit(heard: final)
            await model.finish()
            #expect(given.withLock { $0 } == ["Scroll up"] + more)
        }
    }

    @Test func aScrollThatWentFarEnoughStaysThere() async {
        let kept = Kept()
        let model = model(kept, thinks: false)
        model.hear("Scroll down")
        await settle(kept, until: 1)
        model.submit(heard: "Scroll down a bit.")
        await model.finish()
        #expect(kept.lines == ["42: scroll down"])
        guard case .done = model.phase else { Issue.record("\(model.phase)"); return }
    }

    /// What Otto doesn't know all of, it does none of.
    @Test func theThinkerGetsAllOfIt() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("Open Chrome. No,")
        for _ in 0..<50 { await Task.yield() }
        model.submit(heard: "Open Chrome. No, Safari and find me a flight.")
        await model.finish()
        #expect(model.phase == .answered("Open Chrome. No, Safari and find me a flight."))
        #expect(kept.lines.isEmpty)
        #expect(kept.tasks.withLock { $0.map(\.app) } == ["42"])
    }

    @Test func aTextIsForTheThinker() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "Write an email to Sam saying I'll be late.")
        await model.finish()
        #expect(kept.lines.isEmpty)
        #expect(kept.tasks.withLock { $0.count } == 1)
    }

    @Test func allThatWasSaidAndDoneIsInTheHistory() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "Scroll up.")
        await model.finish()
        for said in ["Find a video about cats.", "Open Chrome.", "Is it long?"] {
            model.listen()
            model.submit(heard: said)
            await model.finish()
        }
        let task = kept.tasks.withLock { $0.last }
        let told = task.flatMap { $0.history.told(before: $0.number) }?.split(separator: "\n").filter { !$0.hasPrefix("[") }.joined(separator: "\n")
        #expect(told == """
            The user said, with Notes in front: “Scroll up.”
            Otto did by itself, in Notes: scroll up -> launched
            The user said, with Notes in front: “Find a video about cats.”
            You told the user: Find a video about cats.
            The user said, with Notes in front: “Open Chrome.”
            Otto did by itself, in Google Chrome: open Google Chrome -> launched
            """)
        #expect(task?.app == "a.chrome" && task?.appName == "Google Chrome")
    }

    @Test func whatTheThinkerWaitsForGoesToIt() async {
        let kept = Kept()
        let model = model(kept)
        model.thinking = ("Claude Code", { task, _, _ in
            kept.tasks.withLock { $0.append(task) }
            var outcome = TalkSession.Outcome(succeeded: true, reply: "")
            outcome.awaitsMore = task.words == "Now write this."
            return outcome
        }, {})
        model.submit(heard: "Now write this.")
        await model.finish()
        #expect(model.phase == .answered("Go on."))
        for _ in 0..<2 {
            model.listen()
            model.submit(heard: "Scroll down.")
            await model.finish()
        }
        #expect(kept.tasks.withLock { $0.map(\.words) } == ["Now write this.", "Scroll down."])
        #expect(kept.lines == ["42: scroll down"])
    }

    /// Holds the thinker until what is said meanwhile has come, and answers with it.
    private func modelThatIsAsked(_ kept: Kept) -> TalkModel {
        let model = model(kept)
        model.thinking = ("Claude Code", { task, _, isCancelled in
            kept.tasks.withLock { $0.append(task) }
            while !isCancelled() {
                let more = task.meanwhile.take()
                if !more.isEmpty { return .init(succeeded: true, reply: more.joined(separator: " ")) }
                await Task.yield()
            }
            return .init(succeeded: false, reply: "Stopped.")
        }, {})
        return model
    }

    @Test func whatIsSaidWhileItWorksGoesToWhatWorks() async {
        let kept = Kept()
        let model = modelThatIsAsked(kept)
        model.submit(heard: "Archive the newsletters.")
        for _ in 0..<50 { await Task.yield() }
        #expect(model.phase == .thinking("Claude Code"))
        model.listen()
        #expect(model.isWorking)
        model.hear("Keep the")
        #expect(model.phase == .listening("Keep the"))
        model.submit(heard: "Keep the last one.")
        await model.finish()
        #expect(model.phase == .answered("Keep the last one."))
        #expect(kept.tasks.withLock { $0.count } == 1)
    }

    @Test func aPressWithNothingSaidLeavesItAtWork() async {
        let kept = Kept()
        let model = modelThatIsAsked(kept)
        model.submit(heard: "Archive the newsletters.")
        model.listen()
        model.submit(heard: "")
        #expect(model.phase == .thinking("Claude Code"))
        model.listen()
        model.stopListening(because: "The microphone is gone.")
        #expect(model.phase == .thinking("Claude Code"))
        model.stop()
        #expect(model.phase == .failed("Stopped."))
        await model.finish()
    }

    @Test(arguments: ["More.", "Some more.", "Scroll more.", "Even more.", "Further."])
    func moreAfterAScrollNeedsNoThinker(said: String) async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "Scroll up.")
        await model.finish()
        model.listen()
        model.submit(heard: said)
        await model.finish()
        #expect(kept.lines == ["42: scroll up", "42: scroll up"])
        #expect(kept.tasks.withLock { $0.isEmpty })
    }

    @Test func whichOneCanBeAnsweredInTheSameBreath() async {
        let kept = Kept()
        let model = model(kept, thinks: false)
        model.submit(heard: "Open Trails. The dev one.")
        await model.finish()
        #expect(kept.lines == ["a.dev: launch"])
    }

    /// With a question of Otto's still open, what is no answer to it goes on.
    @Test func whoeverTalksOnIsNotHeldUpByAQuestion() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("Open Trails. Find me a")
        for _ in 0..<200 { await Task.yield() }
        guard case .choosing = model.phase else { Issue.record("\(model.phase)"); return }
        model.submit(heard: "Open Trails. Find me a flight.")
        await model.finish()
        #expect(kept.tasks.withLock { $0.map(\.words) } == ["Find me a flight."])
        let task = kept.tasks.withLock { $0.last }
        #expect(task?.history.told(before: .max)?.contains("Otto asked the user: Which one do you mean: Trails, Trails Dev?") == true)
    }

    @Test func aQuestionLeftOpenIsAnsweredNext() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "Open Trails.")
        await model.finish()
        guard case .choosing = model.phase else { Issue.record("\(model.phase)"); return }
        model.listen()
        model.hear("Trails")
        #expect(kept.lines.isEmpty)
        model.hear("The dev one")
        await model.finish()
        model.hear("The dev one please")
        model.submit(heard: "The dev one please.")
        await model.finish()
        #expect(kept.lines == ["a.dev: launch"])
    }

    @Test func theBackgroundSaidLastCounts() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "Open Chrome in the background.")
        await model.finish()
        #expect(kept.lines == ["a.chrome: launch behind"])
    }

    @Test func wordsHeardOtherwiseLaterAreForTheThinker() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("Scroll down")
        await settle(kept, until: 1)
        model.submit(heard: "Scroll up.")
        await model.finish()
        #expect(kept.lines == ["42: scroll down"])
        #expect(kept.tasks.withLock { $0.first?.done } == ["Scroll down: scroll down -> launched"])
    }

    @Test func withoutAThinkerATextIsTypedAtTheEnd() async {
        let kept = Kept()
        let model = model(kept, thinks: false)
        model.hear("type I'll be late")
        for _ in 0..<50 { await Task.yield() }
        #expect(kept.lines.isEmpty)
        model.submit(heard: "Type I'll be late and sorry and press return.")
        await model.finish()
        #expect(kept.lines == [#"42: type "I'll be late and sorry", key return"#])
    }

    @Test func withoutAThinkerWhatIsKnownIsDoneAndTheRestSaid() async {
        let kept = Kept()
        let model = model(kept, thinks: false)
        model.submit(heard: "Scroll down and find me a flight.")
        await model.finish()
        #expect(kept.lines == ["42: scroll down"])
        #expect(model.phase == .unknown("find me a flight."))
    }

    @Test func aNoFromTheUserIsNotHandedOn() async {
        let kept = Kept()
        let model = TalkModel { _, _, _ in .init(declined: RPCError(code: RPCErrorCode.declined, message: "The user was asked and said no."))! }
        model.apps = { Self.apps }
        model.thinking = ("Claude Code", { task, _, _ in
            kept.tasks.withLock { $0.append(task) }
            return .init(succeeded: true, reply: "")
        }, {})
        model.open(app: "42", named: "Notes")
        model.listen()
        model.submit(heard: "Press delete and scroll down.")
        await model.finish()
        #expect(model.phase == .failed("You said no, so it stopped there."))
        #expect(kept.tasks.withLock { $0.isEmpty })
    }

    @Test func stoppingWhileSpeakingEndsIt() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("scroll down and find me a flight, and")
        model.stop()
        await model.finish()
        #expect(model.phase == .failed("Stopped."))
        model.hear("scroll down and find me a flight, and open Chrome")
        model.submit(heard: "scroll down and find me a flight, and open Chrome")
        await model.finish()
        #expect(kept.tasks.withLock { $0.isEmpty })
        #expect(model.phase == .failed("Stopped."))
    }
}
