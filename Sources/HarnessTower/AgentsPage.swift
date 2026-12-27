import CGtk
import HarnessProtocol

/// The agents at work and those that may work.
final class AgentsPage: Page {
    let widget = PageParts.column()
    private let sessions: SessionList
    private let rows = PageParts.rows()
    private let note = PageParts.note("A revoked agent asks again the next time it acts.")
    private let actions: WindowActions
    private var paired: [TowerState.Paired]?

    init(_ actions: WindowActions) {
        self.actions = actions
        sessions = SessionList(empty: HomePage.nobody()) { actions.act($0, $1) }
        Gtk.append(widget, PageParts.title("Agents"), sessions.widget, PageParts.section("Paired", rows, note: note))
    }

    func update(_ state: TowerWindowState) {
        sessions.update(state.tower.sessions, stopped: state.tower.stopped)
        guard state.tower.paired != paired else { return }
        paired = state.tower.paired
        PageParts.empty(rows)
        Gtk.show(note, !state.tower.paired.isEmpty)
        if state.tower.paired.isEmpty { PageParts.add(PageParts.row("None yet", "An agent asks the first time it acts."), to: rows) }
        for agent in state.tower.paired {
            let revoke = Gtk.button("Revoke", classes: ["tower-small"]) { [weak self] in self?.actions.act(.revoke, agent.key) }
            unsafe gtk_widget_set_tooltip_text(revoke.pointer, "Revoke \(agent.name)")
            PageParts.add(PageParts.row(agent.name, PageTexts.allowed(agent), end: revoke), to: rows)
        }
    }
}
