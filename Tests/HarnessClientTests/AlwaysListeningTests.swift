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
        let mayAnswer = Mutex(false)
        var lines: [String] { ran.withLock { $0 } }
        var requests: [String] { thought.withLock { $0 } }
    }

    private static let apps = [KnownApp(name: "Safari", id: "a.safari"), KnownApp(name: "Trails", id: "a.trails"), KnownApp(name: "Trails Dev", id: "a.dev")]

    private func model(_ kept: Kept, points: [String] = [], failing: String? = nil, thinks: Bool = true) -> TalkModel {
        let model = TalkModel { request, app, _ in
            let line = "\(app): " + request.lines.joined(separator: ", ")
            kept.ran.withLock { $0.append(line) }
            if let failing, line.contains(failing) { return .init(succeeded: false, reply: "It can't be pressed.") }
            return .init(succeeded: true, reply: "done")
        }
        model.apps = { Self.apps }
        if thinks { model.thinking = ("Claude Code", { task, _, isCancelled in
            var heard = task.words.now
            while !heard.isFinished || !kept.mayAnswer.withLock({ $0 }), !isCancelled() {
                await Task.yield()
                heard = task.words.now
            }
            if isCancelled() { return .init(succeeded: false, reply: "Stopped.") }
            kept.thought.withLock { $0.append(heard.words) }
            var outcome = TalkSession.Outcome(succeeded: true, reply: "It has two.")
            outcome.points = points
            return outcome
        }, {}) }
        model.open(app: "42", named: "Notes")
        model.listenAlways()
        return model
    }

    private func settle(until isDone: () -> Bool = { false }) async {
        for _ in 0..<2_000 where !isDone() { await Task.yield() }
        for _ in 0..<50 { await Task.yield() }
    }

    @Test func oneRequestFollowsAnother() async {
        let kept = Kept()
        let model = model(kept)
        #expect(model.isAlwaysListening)
        model.hear("Scroll down")
        model.submit(heard: "Scroll down.")
        await settle { kept.lines.count == 1 }
        model.submit(heard: "")
        model.hear("Next tab")
        model.submit(heard: "Next tab.")
        await settle { kept.lines.count == 2 }
        #expect(kept.lines.count == 2)
        #expect(kept.lines.first == "42: scroll down")
        #expect(model.isAlwaysListening)
    }

    @Test func eachRequestIsForTheAppInFrontByThen() async {
        let kept = Kept()
        let model = model(kept)
        model.front = { ("42", "Notes") }
        model.submit(heard: "Scroll down.")
        await settle { kept.lines.count == 1 }
        model.front = { ("43", "Trails") }
        model.submit(heard: "Scroll down.")
        await settle { kept.lines.count == 2 }
        #expect(kept.lines == ["42: scroll down", "43: scroll down"])
    }

    @Test func whatIsSaidWhileOneIsBeingDoneComesAfterIt() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "How many comments does it have?")
        await settle()
        model.hear("Scroll")
        model.submit(heard: "Scroll down.")
        model.hear("Next tab")
        #expect(kept.lines.isEmpty)
        kept.mayAnswer.withLock { $0 = true }
        await settle { kept.lines.count == 2 }
        #expect(kept.requests == ["How many comments does it have?"])
        #expect(kept.lines.first == "42: scroll down")
        #expect(kept.lines.count == 2)
    }

    @Test func stopEndsWhatIsBeingDoneAndGoesOnListening() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "How many comments does it have?")
        await settle()
        model.submit(heard: "Scroll up.")
        model.hear("Stop")
        model.submit(heard: "Stop.")
        await settle()
        #expect(model.phase == .failed("Stopped."))
        #expect(kept.lines.isEmpty)
        model.submit(heard: "Scroll down.")
        await settle { kept.lines.count == 1 }
        #expect(kept.lines == ["42: scroll down"])
    }

    @Test func theAnswerToAQuestionIsNoRequest() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "Open Trails.")
        await settle()
        guard case .choosing = model.phase else { Issue.record("\(model.phase)"); return }
        model.hear("The dev one")
        model.hear("The dev one please")
        model.submit(heard: "The dev one please.")
        await settle { kept.lines.count == 1 }
        #expect(kept.lines == ["a.dev: launch"])
        #expect(kept.requests.isEmpty)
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
        model.submit(heard: "Scroll down.")
        await settle { kept.lines.count == 1 }
        #expect(model.card != nil)
        model.closeCard()
        #expect(model.card == nil)
    }

    @Test func whatIsCopiedHasNoMarks() {
        #expect(LongAnswer(headline: "**Two** are open", points: ["`main` has 2 * 3 checks", "**Ada** wrote one"]).text == "Two are open\n- main has 2 * 3 checks\n- Ada wrote one")
    }

    @Test func theTimeCountsFromTheFirstWord() async throws {
        let kept = Kept()
        let model = model(kept)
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

    @Test func aPartThatFailsIsNotDoneOverAgain() async {
        let kept = Kept()
        let model = model(kept, failing: "Save", thinks: false)
        model.hear("scroll down and")
        await settle { kept.lines.count == 1 }
        for more in [" press Save and", " press Save and go", " press Save and go back"] {
            model.hear("scroll down and" + more)
            await settle()
        }
        model.submit(heard: "scroll down and press Save and go back")
        await settle()
        #expect(kept.lines == ["42: scroll down", #"42: press "Save""#])
        model.submit(heard: "Next tab.")
        await settle { kept.lines.count == 3 }
        #expect(kept.lines.count == 3)
    }

    @Test func whatWasStoppedDoesNotStartAgain() async {
        let kept = Kept()
        let model = model(kept)
        model.hear("How many comments does it have, and")
        await settle()
        model.stop()
        #expect(model.phase == .failed("Stopped."))
        model.hear("How many comments does it have, and who")
        model.submit(heard: "How many comments does it have, and who wrote them?")
        kept.mayAnswer.withLock { $0 = true }
        await settle()
        #expect(kept.requests.isEmpty)
    }

    @Test func theButtonDropsWhatWaitsToo() async {
        let kept = Kept()
        let model = model(kept)
        model.submit(heard: "How many comments does it have?")
        await settle()
        model.submit(heard: "Scroll up.")
        model.stop()
        await settle()
        #expect(kept.lines.isEmpty)
        #expect(model.isAlwaysListening)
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
        #expect(kept.requests.isEmpty)
    }
}
