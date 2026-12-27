import CGtk
import HarnessProtocol

/// The apps agents are kept out of.
final class RulesPage: Page {
    let widget = PageParts.column()
    private let rows = PageParts.rows()
    private let edit: Widget
    private var apps: TowerWindowState.Apps?

    init(_ actions: WindowActions) {
        edit = Gtk.button("Edit the list…", classes: ["tower-small"]) { actions.act(.editPolicy) }
        unsafe gtk_widget_set_halign(edit.pointer, GTK_ALIGN_START)
        let name = HarnessProduct.displayName
        let words = Gtk.box(vertical: true, spacing: 6)
        Gtk.append(words, PageParts.title("Rules"), Gtk.label("\(name) has none unless you add them. They hold for your AI and for every agent.", classes: ["otto-detail"], wrap: true))
        Gtk.append(widget, words, PageParts.section("Apps", rows, note: edit))
    }

    func update(_ state: TowerWindowState) {
        guard state.apps != apps else { return }
        apps = state.apps
        PageParts.empty(rows)
        if let problem = state.apps.problem {
            let row = PageParts.row("The list can’t be read", problem)
            Gtk.style(row, ["otto-problem"])
            return PageParts.add(row, to: rows)
        }
        let listed = PageTexts.apps(state.apps)
        if listed.isEmpty { PageParts.add(PageParts.row("Agents may use every app"), to: rows) }
        for app in listed { PageParts.add(PageParts.row(app.name, end: PageParts.note(app.how)), to: rows) }
    }
}
