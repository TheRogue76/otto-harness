import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinuxHelper

@MainActor
struct QuestionsTests {
    /// A card nobody sees, which writes down what it shows.
    private final class FakeCard: QuestionCard {
        var log: [String] = []
        var up: TowerMarkMethod.Ask?
        var problem: String?
        var lost: String?

        func show(_ ask: TowerMarkMethod.Ask) async -> String? {
            guard problem == nil else { return problem }
            log.append("\(ask.asker): \(ask.question ?? "")")
            up = ask
            return nil
        }

        func keep(_ ask: TowerMarkMethod.Ask) async -> String? { lost }

        func hide(_ id: Int) async { up = nil }

        func isUp(after last: Int = 0) async -> Int {
            for _ in 0..<400 {
                if let up, up.id > last {
                    try? await Task.sleep(for: .milliseconds(20))
                    return up.id
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return 0
        }
    }

    private static let save = AskedStep(.press, label: "Save", app: AppRef(name: "Notes", bundleIdentifier: nil, pid: 0))
    private static let send = AskedStep(.press, label: "Send", app: AppRef(name: "Mail", bundleIdentifier: nil, pid: 0))

    @Test func onlyOneQuestionIsUpAndEachGetsItsAnswer() async {
        let card = FakeCard(), questions = Questions(card: card, deaf: .zero)
        async let first = questions.ask(before: Self.save, for: "Demo", isPerson: false)
        let one = await card.isUp()
        async let second = questions.ask(before: Self.send, for: "Demo", isPerson: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(card.log == ["Demo: Press “Save” in Notes?"])
        questions.take(one, isYes: true)
        #expect(await first == .yes)
        let two = await card.isUp(after: one)
        #expect(card.log.last == "Your request: Press “Send” in Mail?")
        questions.take(one, isYes: true)
        questions.take(two, isYes: false)
        #expect(await second == .no)
        #expect(card.up == nil)
    }

    @Test func aYesBeforeTheQuestionCouldBeReadCountsForNothing() async {
        let card = FakeCard(), questions = Questions(card: card, patience: .milliseconds(200), deaf: .seconds(5))
        async let answer = questions.ask(before: Self.save, for: "Demo", isPerson: false)
        questions.take(await card.isUp(), isYes: true)
        #expect(await answer == .unanswered)
    }

    @Test func stoppingSaysNoToAll() async {
        let card = FakeCard(), questions = Questions(card: card, deaf: .zero)
        async let first = questions.ask(before: Self.save, for: "Demo", isPerson: false)
        _ = await card.isUp()
        async let second = questions.ask(before: Self.send, for: "Demo", isPerson: false)
        try? await Task.sleep(for: .milliseconds(30))
        questions.refuse()
        #expect(await first == .no)
        #expect(await second == .no)
        #expect(card.log.count == 1)
    }

    @Test func theEndOfThePersonsRequestIsANoToItsQuestionsAlone() async {
        let card = FakeCard(), questions = Questions(card: card, deaf: .zero)
        async let agents = questions.ask(before: Self.save, for: "Demo", isPerson: false)
        let one = await card.isUp()
        async let persons = questions.ask(before: Self.send, for: "Demo", isPerson: true)
        try? await Task.sleep(for: .milliseconds(30))
        questions.refuse(onlyPersons: true)
        #expect(await persons == .no)
        questions.take(one, isYes: true)
        #expect(await agents == .yes)
    }

    @Test func aCardThatCantBeShownOrGoesAwayLetsNothingThrough() async {
        let card = FakeCard(), questions = Questions(card: card, deaf: .zero)
        card.problem = "It isn't installed."
        #expect(await questions.ask(before: Self.save, for: "Demo", isPerson: false) == .unavailable("It isn't installed."))
        (card.problem, card.lost) = (nil, "It went away.")
        #expect(await questions.ask(before: Self.save, for: "Demo", isPerson: false) == .unavailable("It went away."))
    }

    @Test func oneWhoNoLongerWaitsIsntAskedFor() async {
        let card = FakeCard(), questions = Questions(card: card, deaf: .zero)
        #expect(await questions.ask(before: Self.save, for: "Demo", isPerson: false) { false } == .unanswered)
        #expect(card.log.isEmpty)
    }
}
