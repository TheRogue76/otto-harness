@testable import HarnessClient
import HarnessProtocol
import Synchronization
import Testing

@MainActor
@Suite struct AlwaysListeningTests {
    /// Keeps what was run, and holds the thinker back until it is let go on.
    private final class Kept: Sendable {
        let ran = Mutex<[String]>([])
        let thought = Mutex<[String]>([])
        /// What was said while something was being worked out.
        let added = Mutex<[String]>([])
        let mayAnswer = Mutex(false)
        var lines: [String] { ran.withLock { $0 } }
        var requests: [String] { thought.withLock { $0 } }
    }

    private static let apps = [KnownApp(name: "Safari", id: "a.safari"), KnownApp(name: "Trails", id: "a.trails"), KnownApp(name: "Trails Dev", id: "a.dev")]

    private func model(_ kept: Kept, points: [String] = [], thinks: Bool = true, app: String? = "42") -> TalkModel {
        let model = TalkModel { request, app, _ in
            let line = "\(app): " + request.lines.joined(separator: ", ")
            kept.ran.withLock { $0.append(line) }
            return .init(succeeded: true, reply: "done")
        }
        model.apps = { Self.apps }
        if thinks { model.thinking = ("Claude Code", { task, _, isCancelled in
            kept.thought.withLock { $0.append("\(task.app ?? "nowhere"): \(task.words)") }
            while !kept.mayAnswer.withLock({ $0 }), !isCancelled() { await Task.yield() }
            if isCancelled() { return .init(succeeded: false, reply: "Stopped.") }
            for more in task.meanwhile.take() { kept.added.withLock { $0.append(more) } }
            var outcome = TalkSession.Outcome(succeeded: true, reply: task.words.contains("lunch") ? "" : "It has two.")
            outcome.wasIgnored = task.words.contains("lunch")
            outcome.points = points
            return outcome
        }, {}) }
        model.open(app: app, named: app == nil ? nil : "Notes")
        model.listenAlways()
        return model
    }

    private func settle(until isDone: () -> Bool = { false }) async {
        for _ in 0..<2_000 where !isDone() { await Task.yield() }
        for _ in 0..<50 { await Task.yield() }
    }

    @Test func allThatIsSaidGoesToTheThinker() async {
        let kept = Kept()
        kept.mayAnswer.withLock { $0 = true }
        let model = model(kept)
        #expect(model.isAlwaysListening)
        model.hear("Scroll down")
        await settle()
        model.submit(heard: "Scroll down.")
        await settle { kept.requests.count == 1 }
        model.submit(heard: "")
        model.submit(heard: "Next tab.")
        await settle { kept.requests.count == 2 }
        #expect(kept.requests == ["42: Scroll down.", "42: Next tab."])
        #expect(kept.lines.isEmpty)
        #expect(model.isAlwaysListening)
    }

    @Test func withoutAThinkerWhatOttoKnowsIsDone() async {
        let kept = Kept()
        let model = model(kept, thinks: false)
        model.hear("Scroll down")
        await settle { kept.lines.count == 1 }
        #expect(kept.lines == ["42: scroll down"])
        model.submit(heard: "Scroll down.")
        model.front = { ("43", "Trails") }
        model.submit(heard: "Next tab.")
        await settle { kept.lines.count == 2 }
        #expect(kept.lines == ["42: scroll down", "43: tab next"])
    }

    @Test func eachRequestIsForTheAppInFrontByThen() async {
        let kept = Kept()
        kept.mayAnswer.withLock { $0 = true }
        let model = model(kept)
        for (app, name) in [("42", "Notes"), ("43", "Trails")] {
            model.front = { (app, name) }
            model.submit(heard: "Scroll down.")
            await settle { kept.requests.last?.hasPrefix(app) == true }
            await settle()
        }
        #expect(kept.requests == ["42: Scroll down.", "43: Scroll down."])
    }

    @Test func withNoAppInFrontItIsWorkedOutToo() async {
        let kept = Kept()
        kept.mayAnswer.withLock { $0 = true }
        let model = model(kept, app: nil)
        model.front = { (nil, nil) }
        model.submit(heard: "Open Safari.")
        await settle { kept.requests.count == 1 }
        #expect(kept.requests == ["nowhere: Open Safari."])
        #expect(model.phase == .answered("It has two."))
    }

    @Test func whatIsSaidWhileOneIsBeingDoneGoesToIt() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "How many comments does it have?")
        await settle()
        model.hear("And who")
        #expect(model.phase == .listening("And who"))
        #expect(model.isWorking)
        model.submit(heard: "And who wrote them?")
        #expect(model.phase == .thinking("Claude Code"))
        model.submit(heard: "Scroll down.")
        kept.mayAnswer.withLock { $0 = true }
        await settle { kept.added.withLock { $0.count } == 2 }
        #expect(kept.requests == ["42: How many comments does it have?"])
        #expect(kept.added.withLock { $0 } == ["And who wrote them?", "Scroll down."])
    }

    @Test func aVoiceHoldsWhatIsBeingWorkedOutBeforeThereAreWords() async {
        let kept = Kept()
        let model = TalkModel { _, _, _ in .init(succeeded: true, reply: "") }
        let steps = Mutex<[SaidMeanwhile]>([])
        model.thinking = ("Claude Code", { task, _, isCancelled in
            steps.withLock { $0.append(task.meanwhile) }
            while !kept.mayAnswer.withLock({ $0 }), !isCancelled() { await Task.yield() }
            return .init(succeeded: true, reply: "")
        }, {})
        model.open(app: "42", named: "Notes")
        model.listenAlways()
        model.voiceCame()
        model.submit(heard: "Send it.")
        await settle { steps.withLock { $0.count } == 1 }
        let meanwhile = steps.withLock { $0[0] }
        #expect(!meanwhile.hold())
        model.voiceCame()
        #expect(meanwhile.isHeldUp)
        model.voiceWent()
        #expect(!meanwhile.isHeldUp)
        #expect(model.phase == .thinking("Claude Code"))
        model.hear("Ha ha")
        #expect(meanwhile.isHeldUp)
        model.voiceWent()
        #expect(!meanwhile.isHeldUp)
        #expect(model.phase == .thinking("Claude Code"))
        model.voiceCame()
        model.submit(heard: "To me first.")
        #expect(meanwhile.take() == ["To me first."])
        kept.mayAnswer.withLock { $0 = true }
        await settle()
    }

    @Test func whatIsNotMeantForItLeavesTheBarAsItWas() async {
        let kept = Kept()
        kept.mayAnswer.withLock { $0 = true }
        let model = model(kept)
        model.submit(heard: "Are you coming to lunch?")
        await settle { kept.requests.count == 1 }
        #expect(model.phase == .listening(""))
    }

    @Test func theAnswerToAQuestionIsNoRequest() async {
        let kept = Kept()
        let model = model(kept, thinks: false)
        model.submit(heard: "Open Trails.")
        await settle()
        guard case .choosing = model.phase else { Issue.record("\(model.phase)"); return }
        model.hear("The dev one")
        model.hear("The dev one please")
        model.submit(heard: "The dev one please.")
        await settle { kept.lines.count == 1 }
        #expect(kept.lines == ["a.dev: launch"])
    }

    @Test func aLongAnswerStaysUntilItIsClosed() async {
        let kept = Kept()
        kept.mayAnswer.withLock { $0 = true }
        let model = model(kept, points: ["One from a bot", "One from Ada"])
        model.hasCards = true
        model.submit(heard: "How many comments does it have?")
        await settle { model.card != nil }
        #expect(model.card == LongAnswer(headline: "It has two.", points: ["One from a bot", "One from Ada"]))
        #expect(model.card?.text == "It has two.\n- One from a bot\n- One from Ada")
        model.submit(heard: "Are you coming to lunch?")
        await settle { kept.requests.count == 2 }
        #expect(model.card != nil)
        model.closeCard()
        #expect(model.card == nil)
    }

    @Test func whatIsCopiedHasNoMarks() {
        #expect(LongAnswer(headline: "**Two** are open", points: ["`main` has 2 * 3 checks", "**Ada** wrote one"]).text == "Two are open\n- main has 2 * 3 checks\n- Ada wrote one")
    }

    @Test func theTimeCountsFromTheFirstWord() async throws {
        let kept = Kept()
        let model = model(kept, thinks: false)
        try await Task.sleep(for: .milliseconds(400))
        model.submit(heard: "Scroll down.")
        await settle { kept.lines.count == 1 }
        guard case .done(_, let seconds) = model.phase else { Issue.record("\(model.phase)"); return }
        #expect(seconds < 0.3)
    }

    @Test func withoutCardsTheBarSaysAllOfIt() async {
        let kept = Kept()
        kept.mayAnswer.withLock { $0 = true }
        let model = model(kept, points: ["One from Ada"])
        model.submit(heard: "How many comments does it have?")
        await settle { kept.requests.count == 1 }
        #expect(model.phase == .answered("It has two.\n- One from Ada"))
        #expect(model.card == nil)
    }

    @Test func whatWasStoppedDoesNotStartAgain() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "How many comments does it have?")
        await settle()
        model.hear("And who")
        model.stop()
        #expect(model.phase == .failed("Stopped."))
        model.hear("And who wrote")
        model.submit(heard: "And who wrote them?")
        kept.mayAnswer.withLock { $0 = true }
        await settle()
        #expect(kept.requests.count == 1)
        #expect(model.isAlwaysListening)
        model.submit(heard: "Scroll down.")
        await settle { kept.requests.count == 2 }
        #expect(kept.requests.last == "42: Scroll down.")
    }

    @Test func aMicrophoneThatGoesAwaySaysSo() {
        let model = model(Kept())
        model.stopListening(because: "The microphone is gone.")
        #expect(!model.isAlwaysListening)
        #expect(model.phase == .failed("The microphone is gone."))
    }

    @Test func stoppingEndsTheListening() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "How many comments does it have?")
        await settle()
        model.stopAlwaysListening()
        #expect(!model.isAlwaysListening)
        model.hear("Scroll down")
        model.submit(heard: "Scroll down.")
        await settle()
        #expect(kept.lines.isEmpty)
        #expect(kept.requests.count == 1)
    }
}
