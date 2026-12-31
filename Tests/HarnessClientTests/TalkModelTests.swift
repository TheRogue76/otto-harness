import HarnessProtocol
@testable import HarnessClient
import Synchronization
import Testing

@MainActor
@Suite struct TalkModelTests {
    /// What the model asked to be run, as its lines and app.
    private final class Runs: Sendable {
        let made = Mutex<[String]>([])
        func runner(_ outcome: TalkSession.Outcome) -> TalkModel.Runner {
            { request, app, _ in
                self.made.withLock { $0.append("\(app): " + request.lines.joined(separator: ", ")) }
                return outcome
            }
        }
    }

    private let worked = TalkSession.Outcome(succeeded: true, reply: "sent")

    private func ask(_ text: String, _ model: TalkModel) async {
        model.text = text
        model.submit()
        await model.finish()
    }

    @Test func aKnownRequestRunsInTheAppInFront() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(worked))
        model.open(app: "42", named: "Notes")
        await ask("scroll down", model)
        #expect(runs.made.withLock { $0 } == ["42: scroll down"])
        guard case .done(["scroll down"], _) = model.phase else { Issue.record("\(model.phase)"); return }
        #expect(model.text.isEmpty)
    }

    @Test func aRequestThatNamesItsAppGoesThere() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(worked))
        model.open(app: nil, named: nil)
        await ask("open Safari", model)
        #expect(runs.made.withLock { $0 } == ["Safari: launch"])
        await ask("scroll down", model)
        #expect(runs.made.withLock { $0.last } == "Safari: scroll down")
    }

    @Test func withNoAppInFrontItSaysSo() async {
        let model = TalkModel(run: Runs().runner(worked))
        model.open(app: nil, named: nil)
        await ask("scroll down", model)
        #expect(model.phase == .failed("No app is in front to do it in."))
    }

    @Test func anUnknownRequestRunsNothingAndStaysToBePutRight() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(worked))
        model.open(app: "42", named: "Notes")
        await ask("find me a flight", model)
        #expect(model.phase == .unknown("find me a flight"))
        #expect(model.text == "find me a flight")
        #expect(runs.made.withLock { $0 }.isEmpty)
    }

    @Test func againRepeatsWhatWorked() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(worked))
        model.open(app: "42", named: "Notes")
        await ask("scroll up two pages", model)
        await ask("a little more", model)
        await ask("again", model)
        #expect(runs.made.withLock { $0 } == ["42: scroll up 1200", "42: scroll up 120", "42: scroll up 120"])
    }

    @Test func aFailureSaysWhyAndIsNotRepeated() async {
        let model = TalkModel(run: Runs().runner(.init(succeeded: false, reply: "Nothing matches “Save”.")))
        model.open(app: "42", named: "Notes")
        await ask("press Save", model)
        #expect(model.phase == .failed("Nothing matches “Save”."))
        await ask("again", model)
        #expect(model.phase == .unknown("again"))
    }

    @Test func whatWasHeardIsDone() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(worked))
        model.open(app: "42", named: "Notes")
        model.submit(heard: "Scroll up.")
        #expect(model.phase == .waiting)
        model.listen()
        model.hear("Type")
        #expect(model.phase == .listening("Type"))
        model.submit(heard: "Type hello.")
        await model.finish()
        #expect(runs.made.withLock { $0 } == [#"42: type "hello""#])
    }

    @Test func silenceAndAShortPressRunNothing() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(worked))
        model.open(app: "42", named: "Notes")
        model.listen()
        model.submit(heard: " ")
        #expect(model.phase == .failed("Nothing was heard."))
        model.listen()
        model.stopListening()
        #expect(model.phase == .waiting)
        #expect(runs.made.withLock { $0 }.isEmpty)
    }

    @Test func whatOttoDoesNotKnowIsWorkedOut() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(worked))
        model.thinking = ("Claude Code", { task, step, _ in
            step("press w3")
            return .init(succeeded: true, reply: "\(task.words) in \(task.app ?? "")" + (task.inBackground ? ", behind" : ""))
        }, {})
        model.open(app: "42", named: "Notes")
        await ask("find me a flight", model)
        #expect(model.phase == .answered("find me a flight in 42"))
        await ask("In the background, find me a flight", model)
        #expect(model.phase == .answered("In the background, find me a flight in 42, behind"))
        await ask("scroll down", model)
        #expect(runs.made.withLock { $0 } == ["42: scroll down"])
    }

    private func choosing(_ runs: Runs) -> TalkModel {
        let model = TalkModel(run: runs.runner(worked))
        model.apps = { [KnownApp(name: "Trails", id: "a.trails"), KnownApp(name: "Trails Dev", id: "a.dev", isRunning: true), KnownApp(name: "Google Chrome", id: "a.chrome")] }
        model.open(app: "42", named: "Notes")
        return model
    }

    @Test func oneMatchOpensAndSeveralAreAskedAbout() async {
        let runs = Runs()
        let model = choosing(runs)
        await ask("open Chrome", model)
        #expect(runs.made.withLock { $0 } == ["a.chrome: launch"])
        guard case .done(["open Google Chrome"], _) = model.phase else { Issue.record("\(model.phase)"); return }
        await ask("open Trails", model)
        guard case .choosing(let apps) = model.phase else { Issue.record("\(model.phase)"); return }
        #expect(apps.map(\.name) == ["Trails", "Trails Dev"])
        model.listen()
        model.stopListening()
        #expect(model.phase == .choosing(apps))
        model.listen()
        model.submit(heard: "The dev one.")
        await model.finish()
        #expect(runs.made.withLock { $0.last } == "a.dev: launch")
    }

    @Test func anAnswerPickedWhileItIsSaidIsTheWholeOfIt() async {
        let runs = Runs()
        let model = choosing(runs)
        await ask("open Trails", model)
        model.listen()
        model.hear("the dev")
        model.hear("the dev one")
        model.submit(heard: "The dev one.")
        await model.finish()
        #expect(runs.made.withLock { $0 } == ["a.dev: launch"])
        guard case .done = model.phase else { Issue.record("\(model.phase)"); return }
    }

    @Test func aQuestionCanBeAnsweredOtherwise() async {
        let runs = Runs()
        let model = choosing(runs)
        await ask("open Trails", model)
        await ask("the purple one", model)
        guard case .choosing = model.phase else { Issue.record("\(model.phase)"); return }
        await ask("never mind", model)
        #expect(model.phase == .waiting)
        await ask("open Trails", model)
        await ask("scroll down", model)
        #expect(runs.made.withLock { $0 } == ["42: scroll down"])
        await ask("quit Trails", model)
        #expect(runs.made.withLock { $0.last } == "a.dev: quit")
        await ask("open Photoshop", model)
        #expect(model.phase == .failed("There is no app called Photoshop on this computer."))
    }

    @Test func whatFindsNothingIsWorkedOut() async {
        let runs = Runs()
        let model = TalkModel(run: runs.runner(.init(succeeded: false, reply: "Nothing matches that.", foundNothing: true)))
        model.open(app: "42", named: "Notes")
        await ask("press the blue one", model)
        #expect(model.phase == .failed("Nothing matches that."))
        model.thinking = ("Claude Code", { task, _, _ in .init(succeeded: true, reply: task.words) }, {})
        await ask("press the blue one", model)
        #expect(model.phase == .answered("press the blue one"))
        #expect(runs.made.withLock { $0.count } == 2)
    }

    /// What can't be done in the app in front is said, and not taken to another app.
    @Test func anAppWithoutAWindowIsNoCaseForTheThinker() async throws {
        let problem = RPCError(code: RPCErrorCode.notFound, message: "Trailchat has no windows open.")
        let outcome = try #require(TalkSession.Outcome(windowless: problem))
        #expect(TalkSession.Outcome(windowless: RPCError(code: RPCErrorCode.notFound, message: "Nothing matches that.")) == nil)
        let model = TalkModel(run: Runs().runner(outcome))
        var asked = 0
        model.thinking = ("Claude Code", { _, _, _ in
            await MainActor.run { asked += 1 }
            return .init(succeeded: true, reply: "")
        }, {})
        model.open(app: "42", named: "Trailchat")
        await ask("scroll up", model)
        #expect(model.phase == .failed("Trailchat has no windows open."))
        #expect(asked == 0)
    }

    @Test func theLinesThatMayComeForwardAreKnown() {
        for line in ["menu File > Save", "drag \"A\" to \"B\"", "key real cmd+s", "paste hello"] { #expect(TalkSession.mayComeForward(line), "\(line)") }
        for line in ["press \"Save\"", "scroll down", "set \"Name\" real", "launch", "look"] { #expect(!TalkSession.mayComeForward(line), "\(line)") }
    }

    @Test func aNameThatFindsNothingIsToldFromAChangeThatLandedBeforeIt() {
        let missing = AnswerPiece.failure("Nothing matches “on”.", of: "press \"on\"", error: RPCError(code: RPCErrorCode.notFound, message: ""))
        let late = AnswerPiece(text: "~ the list changed", status: .later)
        #expect(TalkSession.foundNothing([missing]))
        #expect(TalkSession.foundNothing([late, missing]))
        #expect(!TalkSession.foundNothing([late, .reply("pressed", to: "press \"on\""), missing]))
        #expect(!TalkSession.foundNothing([late]))
    }

    @Test func stoppingEndsTheThinking() async {
        let model = TalkModel(run: Runs().runner(worked))
        var cancelled = 0
        model.thinking = ("Claude Code", { _, _, isCancelled in
            while !isCancelled() { await Task.yield() }
            return .init(succeeded: true, reply: "")
        }, { cancelled += 1 })
        model.open(app: "42", named: "Notes")
        model.text = "find me a flight"
        model.submit()
        #expect(model.phase == .thinking("Claude Code"))
        model.stop()
        await model.finish()
        #expect(model.phase == .failed("Stopped."))
        #expect(cancelled == 1)
        #expect(model.text == "find me a flight")
    }

    @Test func stoppingEndsTheRequest() async {
        let model = TalkModel { _, _, isCancelled in
            while !isCancelled() { await Task.yield() }
            return .init(succeeded: true, reply: "")
        }
        model.open(app: "42", named: "Notes")
        model.text = "scroll down"
        model.submit()
        #expect(model.isWorking)
        model.stop()
        await model.finish()
        #expect(model.phase == .failed("Stopped."))
    }
}
