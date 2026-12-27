import Foundation
import HarnessCore
import HarnessLinux
import HarnessProtocol

/// What shows one question at a time to the user.
@MainActor
protocol QuestionCard: AnyObject {
    /// Brings a question up and returns once the user can see it, or with why it can't be shown.
    func show(_ ask: TowerMarkMethod.Ask) async -> String?
    /// Keeps the question that is up in its place and the focus with the user; says why when it is gone.
    func keep(_ ask: TowerMarkMethod.Ask) async -> String?
    /// Takes the question away and returns once the focus is back where it was.
    func hide(_ id: Int) async
}

/// Asks the user before the steps their rules name, one question at a time. Only a click on the card
/// answers yes; where the card can't be shown nobody is asked, and the step isn't done.
@MainActor
final class Questions {
    private struct Question {
        let id: Int
        let step: AskedStep
        let asker: String
        let isPerson: Bool
        /// Whether the one who asked still waits.
        let isWanted: @Sendable () -> Bool
        let continuation: CheckedContinuation<AskAnswer, Never>
    }

    /// How long a question waits for its answer once it can be seen.
    static let patience: Duration = .seconds(60)

    private let card: any QuestionCard
    private let patience: Duration
    /// How long after a question can be seen a yes to it counts for nothing.
    private let deaf: Duration
    private var waiting: [Question] = []
    private var isAsking = false
    private var lastID = 0
    /// The answer to the question that is up, once there is one.
    private var answer: AskAnswer?
    private var seenSince: ContinuousClock.Instant?

    init(card: any QuestionCard, patience: Duration = patience, deaf: Duration = .milliseconds(TowerAnswerMethod.deaf)) {
        (self.card, self.patience, self.deaf) = (card, patience, deaf)
    }

    /// Whether the user lets `step` be done.
    func ask(
        before step: AskedStep, for asker: String, isPerson: Bool, isWanted: @escaping @Sendable () -> Bool = { true }
    ) async -> AskAnswer {
        await withCheckedContinuation { continuation in
            lastID += 1
            waiting.append(Question(
                id: lastID, step: step, asker: isPerson ? "Your request" : asker, isPerson: isPerson, isWanted: isWanted, continuation: continuation
            ))
            guard !isAsking else { return }
            isAsking = true
            Task { await self.askAll() }
        }
    }

    /// Takes the user's click on the card. One on a question that has only just come up counts for nothing.
    func take(_ id: Int, isYes: Bool) {
        guard waiting.first?.id == id, answer == nil, let seenSince else { return }
        if isYes, ContinuousClock.now - seenSince < deaf { return }
        answer = isYes ? .yes : .no
    }

    /// Says no to every question, or only to those of the person's own request.
    func refuse(onlyPersons: Bool = false) {
        guard let first = waiting.first else { return }
        let refused = waiting.dropFirst().filter { !onlyPersons || $0.isPerson }
        waiting.removeAll { question in refused.contains { $0.id == question.id } }
        for question in refused { question.continuation.resume(returning: .no) }
        if !onlyPersons || first.isPerson { answer = .no }
    }

    private func askAll() async {
        while let question = waiting.first {
            let answer = await ask(question)
            await card.hide(question.id)
            waiting.removeAll { $0.id == question.id }
            question.continuation.resume(returning: answer)
        }
        isAsking = false
    }

    private func ask(_ question: Question) async -> AskAnswer {
        answer = nil
        seenSince = nil
        guard question.isWanted() else { return .unanswered }
        let ask = TowerMarkMethod.Ask(id: question.id, asker: question.asker, question: question.step.question, detail: question.step.detail)
        if let problem = await card.show(ask) { return answer ?? .unavailable(problem) }
        let began = ContinuousClock.now
        seenSince = began
        var looked = began
        while answer == nil {
            guard ContinuousClock.now - began < patience, question.isWanted() else { return .unanswered }
            if ContinuousClock.now - looked > .milliseconds(300) {
                if let problem = await card.keep(ask) { return answer ?? .unavailable(problem) }
                looked = .now
            }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return answer ?? .unanswered
    }
}

/// The card as the marker app shows it, in the place `CardWindow` gives it.
@MainActor
final class MarkerCard: QuestionCard {
    private unowned let tower: Tower
    private var window: CardWindow?
    private var sent: TowerMarkMethod.Ask?

    init(tower: Tower) { self.tower = tower }

    private static let gone = "\(HarnessProduct.displayName)'s card went away before an answer."

    func show(_ ask: TowerMarkMethod.Ask) async -> String? {
        guard tower.isInstalled else { return "The part of \(HarnessProduct.displayName) that shows windows isn't installed." }
        if let problem = await CardWindow.problem() { return problem }
        guard let window = await CardWindow(appID: tower.markerAppID) else { return "The windows on this desktop can't be told." }
        self.window = window
        await window.prepare()
        sent = ask
        tower.send(ask)
        guard await window.comesUp(within: .seconds(6)) else { return "Its card didn't come up." }
        return await keep(ask)
    }

    func keep(_ ask: TowerMarkMethod.Ask) async -> String? {
        guard let window, tower.markerRuns else { return Self.gone }
        guard await window.settle() else { return Self.gone }
        var placed = ask
        placed.placed = true
        placed.space = await window.space
        if placed != sent { tower.send(placed) }
        sent = placed
        return nil
    }

    func hide(_ id: Int) async {
        tower.send(TowerMarkMethod.Ask(id: id))
        await window?.finish()
        await LinuxSession.shared.noteOwnInput()
        window = nil
    }
}
