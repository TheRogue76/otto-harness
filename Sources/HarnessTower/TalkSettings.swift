import CGtk
import HarnessClient
import HarnessProtocol

/// The part of the panel's settings about the bar the user asks Otto things in: whether it is on, and
/// what works out the requests Otto doesn't know.
final class TalkSettings {
    private let client: TowerClient
    /// Everything it shows, for the settings page to hold.
    let widget = Gtk.box(vertical: true, spacing: 10)
    private let toggle: Widget
    private let toggleLabel = Gtk.label("", ellipsize: true)
    private let toggleNote = Gtk.label("", classes: ["tower-dim"], wrap: true)
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private var providers: ProviderList?
    private var state: TowerState.Talk?
    /// Whether a change in the widgets is this app's own and not the user's.
    private var isUpdating = false

    init(client: TowerClient) {
        self.client = client
        toggle = unsafe Widget(gtk_switch_new()!)
        unsafe g_object_ref_sink(widget.raw)
        providers = ProviderList(ProviderList.choices(hasClaudeCode: AIProvider.Tool.claudeCode.find() != nil)) { [weak self] in self?.change(thinker: $0.thinker) }
        build()
    }

    deinit { unsafe g_object_unref(widget.raw) }

    private func build() {
        Gtk.append(widget, Gtk.label("Ask \(HarnessProduct.displayName)", classes: ["tower-section"]))
        let card = Gtk.box(vertical: true, spacing: 8, classes: ["card", "tower-card"])
        let row = Gtk.box(vertical: false, spacing: 8)
        unsafe gtk_widget_set_valign(toggle.pointer, GTK_ALIGN_CENTER)
        unsafe gtk_label_set_mnemonic_widget(toggleLabel.opaque, toggle.pointer)
        Gtk.append(row, toggleLabel, Gtk.spacer(), toggle)
        Gtk.append(card, row, toggleNote, problem)
        Gtk.append(widget, card)
        unsafe gtk_widget_set_visible(problem.pointer, 0)
        Gtk.append(widget, Gtk.label("Your AI", classes: ["tower-section"]))
        let ai = Gtk.box(vertical: true, spacing: 8, classes: ["card", "tower-card"])
        if let providers { Gtk.append(ai, providers.widget) }
        Gtk.append(widget, ai)
        unsafe Gtk.onChange(of: "active", on: toggle.raw) { [weak self] in
            guard let self, !self.isUpdating else { return }
            self.change(isOn: unsafe gtk_switch_get_active(self.toggle.opaque) != 0)
        }
    }

    /// Shows how things stand.
    func update(_ talk: TowerState.Talk?) {
        guard let talk, talk != state else { return }
        state = talk
        isUpdating = true
        defer { isUpdating = false }
        let title = "Ask \(HarnessProduct.displayName)"
        set(toggleLabel, Self.title(of: talk))
        unsafe gtk_switch_set_active(toggle.opaque, talk.isOn ? 1 : 0)
        unsafe gtk_widget_set_sensitive(toggle.pointer, talk.unavailable == nil || talk.isOn ? 1 : 0)
        set(toggleNote, talk.unavailable ?? talk.shortcutProblem.map { "\($0) The \(title) button in this panel opens the bar too." }
            ?? "Opens a bar to type what you want done, such as \(SpokenRequest.examples.prefix(3).joined(separator: ", ")).")
        providers?.update(talk)
    }

    /// What the switch is called: with the keys the bar has, or those it would be asked for with while it
    /// is off.
    static func title(of talk: TowerState.Talk) -> String {
        let keys = talk.isOn ? talk.keys : talk.suggestedKeys
        return "Ask \(HarnessProduct.displayName)\(keys.map { " with \($0)" } ?? "")"
    }

    private func set(_ label: Widget, _ text: String) { unsafe gtk_label_set_text(label.opaque, text) }

    private func change(isOn: Bool? = nil, thinker: String? = nil) {
        client.talk(.init(token: client.token, isOn: isOn, thinker: thinker)) { [weak self] said in
            guard let self else { return }
            self.set(self.problem, said ?? "")
            unsafe gtk_widget_set_visible(self.problem.pointer, said == nil ? 0 : 1)
            if said != nil, let state = self.state {
                self.state = nil
                self.update(state)
            }
        }
    }
}
