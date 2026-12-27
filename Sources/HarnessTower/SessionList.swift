import CGtk
import HarnessProtocol

/// The agents at work, a card each, and those that are stopped. The cards stay while an agent works, so a
/// button keeps the keyboard's focus.
final class SessionList {
    /// One agent's card.
    private struct Card {
        let widget: Widget
        let name: Widget
        let step: Widget
        let progress: Widget
        let button: Widget
    }

    let widget = Gtk.box(vertical: true, spacing: 10)
    private let act: (TowerActionMethod.Action, String) -> Void
    /// What to show while nobody is at work.
    private let empty: Widget?
    private var cards: [String: Card] = [:]
    private var shown: [String] = []
    private var state: ([TowerState.Session], [TowerState.Stopped]) = ([], [])

    init(empty: Widget? = nil, act: @escaping (TowerActionMethod.Action, String) -> Void) {
        self.empty = empty
        self.act = act
        if let empty { Gtk.append(widget, empty) }
    }

    /// Shows who is at work now.
    func update(_ sessions: [TowerState.Session], stopped: [TowerState.Stopped]) {
        state = (sessions, stopped)
        let wanted = sessions.map { "at work \($0.key)" } + stopped.map { "stopped \($0.key) \($0.name)" }
        if wanted != shown {
            shown = wanted
            cards = [:]
            Gtk.empty(widget)
            for session in sessions {
                let card = card(session.key)
                cards[session.key] = card
                Gtk.append(widget, card.widget)
            }
            for agent in stopped { Gtk.append(widget, row(agent)) }
            if wanted.isEmpty, let empty { Gtk.append(widget, empty) }
        }
        for session in sessions { fill(cards[session.key], session) }
    }

    private func card(_ key: String) -> Card {
        let card = Card(
            widget: Gtk.box(vertical: true, spacing: 4, classes: ["card", "tower-card"]), name: Gtk.label("", classes: ["tower-title"], ellipsize: true),
            step: Gtk.label("", ellipsize: true), progress: Gtk.label("", classes: ["tower-dim"]),
            button: Gtk.button("Stop", classes: ["tower-small"]) { [weak self] in
                guard let session = self?.state.0.first(where: { $0.key == key }) else { return }
                self?.act(session.stopped ? .resume : .stop, key)
            }
        )
        let top = Gtk.box(vertical: false, spacing: 8)
        Gtk.append(top, card.name, Gtk.spacer(), card.button)
        Gtk.append(card.widget, top, card.step, card.progress)
        return card
    }

    private func fill(_ card: Card?, _ session: TowerState.Session) {
        guard let card else { return }
        let name = "\(session.name)\(session.app.map { " in \($0)" } ?? "")"
        Gtk.set(card.name, name)
        Gtk.set(card.step, session.lastStep)
        Gtk.set(card.progress, PageTexts.progress(session))
        Gtk.mark(card.widget, "acting", PageTexts.isActing(session))
        let action = session.stopped ? "Resume" : "Stop"
        Gtk.mark(card.button, "tower-stop", !session.stopped)
        unsafe gtk_button_set_label(card.button.cast(), action)
        unsafe gtk_widget_set_tooltip_text(card.button.pointer, "\(action) \(session.name)")
    }

    private func row(_ agent: TowerState.Stopped) -> Widget {
        let row = Gtk.box(vertical: false, spacing: 8, classes: ["card", "tower-row"])
        let button = Gtk.button("Resume", classes: ["tower-small"]) { [weak self] in self?.act(.resume, agent.key) }
        unsafe gtk_widget_set_tooltip_text(button.pointer, "Resume \(agent.name)")
        Gtk.append(row, Gtk.label("\(agent.name) · stopped", classes: ["tower-dim"], ellipsize: true), Gtk.spacer(), button)
        return row
    }
}
