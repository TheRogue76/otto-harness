import CGtk
import HarnessProtocol

/// The steps taken lately, and the files with all of them.
final class JournalPage: Page {
    let widget = PageParts.column()
    private let list = Gtk.box(vertical: true, spacing: 6)
    private let clear: Widget
    private var steps: [TowerWindowState.Step]?

    init(_ actions: WindowActions) {
        clear = Gtk.button("Clear this list", classes: ["tower-small"]) { actions.act(.clearRecent) }
        let top = Gtk.box(vertical: false, spacing: 8)
        let title = PageParts.title("Journal")
        Gtk.widen(title)
        let files = Gtk.button("Show the files", classes: ["tower-small"]) { actions.act(.showJournal) }
        for button in [clear, files] { unsafe gtk_widget_set_valign(button.pointer, GTK_ALIGN_CENTER) }
        Gtk.append(top, title, clear, files)
        let words = Gtk.box(vertical: true, spacing: 6)
        Gtk.append(words, top, Gtk.label("Every step is kept on this computer for 30 days, without the text that was typed.", classes: ["otto-detail"], wrap: true))
        Gtk.append(widget, words, list)
    }

    func update(_ state: TowerWindowState) {
        guard state.steps != steps else { return }
        steps = state.steps
        Gtk.enable(clear, !state.steps.isEmpty)
        Gtk.empty(list)
        if state.steps.isEmpty { Gtk.append(list, PageParts.note("Nothing yet")) }
        for step in state.steps {
            let row = Gtk.box(vertical: false, spacing: 12)
            let time = Gtk.label(PageTexts.time(step.time), classes: ["tower-dim", "otto-time"])
            let agent = Gtk.label(step.agent, classes: ["tower-dim"], ellipsize: true)
            unsafe gtk_widget_set_size_request(agent.pointer, 150, -1)
            unsafe gtk_label_set_max_width_chars(agent.opaque, 1)
            let summary = Gtk.label(step.summary, classes: step.failed ? ["tower-warning"] : [], ellipsize: true)
            Gtk.widen(summary)
            Gtk.append(row, time, agent, summary)
            Gtk.append(list, row)
        }
    }
}
