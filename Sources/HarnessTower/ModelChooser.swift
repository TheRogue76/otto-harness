import CGtk

/// A few of a list of models, narrowed by typing, with a mark at the one in use.
final class ModelChooser {
    let widget = Gtk.box(vertical: true, spacing: 2)
    /// What to call having the tool choose; nil when one has to be picked.
    private let usual: String?
    private let choose: (String) -> Void
    private let search: Widget
    private let list = Gtk.box(vertical: true, spacing: 2)
    private var models: [String] = []
    private var chosen: String?
    private var drawn: [String] = []

    init(usual: String? = nil, choose: @escaping (String) -> Void) {
        self.usual = usual
        self.choose = choose
        search = unsafe Widget(gtk_search_entry_new()!)
        Gtk.name(search, "Search models")
        Gtk.append(widget, search, list)
        unsafe Gtk.connect(search.raw, "search-changed") { [weak self] in self?.draw() }
        Gtk.show(search, false)
        draw()
    }

    /// Shows `models` with `chosen` as the one in use; nil when none of them is.
    func update(_ models: [String], chosen: String?) {
        if models != self.models {
            unsafe gtk_search_entry_set_placeholder_text(search.opaque, "Search \(models.count) models")
            Gtk.show(search, models.count > ModelSearch.most)
        }
        (self.models, self.chosen) = (models, chosen)
        draw()
    }

    private func draw() {
        let wanted = Gtk.text(search)
        let shown = (usual != nil && wanted.isEmpty ? [""] : []) + ModelSearch.shown(models, chosen: chosen, wanted: wanted)
        let look = shown + ["in use: \(chosen ?? "none")"]
        guard look != drawn else { return }
        drawn = look
        Gtk.empty(list)
        for model in shown { Gtk.append(list, line(model.isEmpty ? usual ?? "" : model, model)) }
        if shown.isEmpty, !models.isEmpty { Gtk.append(list, PageParts.note("No model has all of that in its name.")) }
    }

    private func line(_ name: String, _ model: String) -> Widget {
        let row = Gtk.box(vertical: false, spacing: 8)
        let label = Gtk.label(name)
        unsafe gtk_label_set_ellipsize(label.opaque, PANGO_ELLIPSIZE_MIDDLE)
        Gtk.append(row, label, Gtk.spacer())
        if chosen == model { Gtk.append(row, Gtk.label("✓", classes: ["otto-good"])) }
        let button = unsafe Widget(gtk_button_new()!)
        unsafe gtk_button_set_child(button.cast(), row.pointer)
        Gtk.style(button, ["flat", "otto-model"])
        unsafe Gtk.connect(button.raw, "clicked") { [weak self] in self?.choose(model) }
        return button
    }
}
