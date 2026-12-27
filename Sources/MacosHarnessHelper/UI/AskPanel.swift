import AppKit
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import Observation
import SwiftUI

/// Asks the user before the steps their rules name, one question at a time, on a card at the top of
/// the screen. Only a click on the card answers yes.
@MainActor
@Observable
final class AskCenter {
    /// A question waiting for its answer.
    struct Question: Identifiable {
        let id = UUID()
        var step: AskedStep
        /// Who wants to do it.
        var asker: String
        var answer: CheckedContinuation<AskAnswer, Never>
    }

    private(set) var questions: [Question] = []
    /// When the question that waits first came up.
    @ObservationIgnored private var shownSince: (id: Question.ID, at: ContinuousClock.Instant)?
    @ObservationIgnored private let settings: HelperSettings
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var hosting: NSHostingView<AskCard>?

    /// What is asked about besides the user's rules, and answered no, while `demonstrate` runs.
    @ObservationIgnored private var demonstrated: AskRules?

    /// How long a question waits.
    private static let patience: Duration = .seconds(60)

    init(settings: HelperSettings) {
        self.settings = settings
    }

    /// Whether the user lets `step` be done; yes at once when their rules don't ask about it.
    func ask(before step: AskedStep, for asker: String, isPerson: Bool) async -> AskAnswer {
        let isDemonstrated = demonstrated?.asks(about: step) == true
        guard isDemonstrated || settings.askRules.asks(about: step) else { return .yes }
        return await withCheckedContinuation { continuation in
            let question = Question(step: step, asker: isPerson ? "Your request" : asker, answer: continuation)
            questions.append(question)
            show()
            Task { [weak self] in
                try? await Task.sleep(for: isDemonstrated ? .seconds(3) : Self.patience)
                self?.answer(question.id, isDemonstrated ? .no : .unanswered)
            }
        }
    }

    /// Takes the user's click on the card, unless the card has only just come up under their mouse.
    func click(_ id: Question.ID, _ answer: AskAnswer) {
        guard let shownSince, shownSince.id == id, ContinuousClock.now - shownSince.at > Self.deaf else { return }
        self.answer(id, answer)
    }

    /// How long after a question comes up the clicks on it count for nothing.
    private static let deaf: Duration = .milliseconds(500)

    func answer(_ id: Question.ID, _ answer: AskAnswer) {
        guard let index = questions.firstIndex(where: { $0.id == id }) else { return }
        questions.remove(at: index).answer.resume(returning: answer)
        show()
    }

    /// Asks about more than the user's rules do for 20 s, for a test, and answers no by itself; it
    /// can't answer yes.
    func demonstrate(_ mode: AskRules.Mode) {
        demonstrated = AskRules(mode: mode)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            self?.demonstrated = nil
        }
    }

    /// Says no to every question, when the user stops everything.
    func refuseAll() {
        for question in questions { answer(question.id, .no) }
    }

    private func show() {
        guard !questions.isEmpty else {
            panel?.orderOut(nil)
            return
        }
        if let first = questions.first, shownSince?.id != first.id { shownSince = (first.id, .now) }
        let hosting = hosting ?? NSHostingView(rootView: AskCard(center: self))
        let panel = panel ?? OverlayController.makePanel(clickThrough: false)
        if self.panel == nil {
            panel.contentView = hosting
            panel.title = "\(HarnessProduct.displayName) asks"
            (self.panel, self.hosting) = (panel, hosting)
        }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        guard let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.maxY - 70 - size.height, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}

/// The question that waits first: what is about to be done, for whom, and the two answers.
struct AskCard: View {
    var center: AskCenter

    var body: some View {
        if let question = center.questions.first {
            VStack(alignment: .leading, spacing: 10) {
                Text(question.asker).font(.system(size: 12)).foregroundStyle(Theme.textMuted).lineLimit(1)
                Text(question.step.question).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
                if let detail = question.step.detail {
                    Text("“\(detail)”").font(.system(size: 13)).foregroundStyle(Theme.textSecondary).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button { center.click(question.id, .no) } label: { Text("Don't").frame(maxWidth: .infinity) }.buttonStyle(.tower(.outline, height: 34))
                    Button { center.click(question.id, .yes) } label: { Text("Go ahead").frame(maxWidth: .infinity) }.buttonStyle(.tower(.primary, height: 34))
                }
            }
            .padding(16)
            .frame(width: 380, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent))
            .id(question.id)
        }
    }
}
