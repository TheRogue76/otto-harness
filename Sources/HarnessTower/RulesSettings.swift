import CGtk
import HarnessProtocol

/// The part of the panel's settings with the user's rules: what they are asked about first, whether
/// steps are only told, and whether passwords are left out of pictures.
final class RulesSettings {
    /// How much the user is asked about, by its names in the settings and in the panel.
    static let modes = [(id: "nothing", name: "Nothing"), (id: "chosen", name: "What I choose"), (id: "everything", name: "Every step")]
    /// The kinds of step they can choose.
    static let kinds = [
        (id: "send", name: "Sending a message or a post"), (id: "delete", name: "Deleting something"), (id: "pay", name: "Paying or buying"),
        (id: "signIn", name: "Signing in"),
    ]

    private let client: TowerClient
    /// Everything it shows, for the settings page to hold.
    let widget = Gtk.box(vertical: true, spacing: 10)
    private let modeButtons: [Widget]
    private let kindButtons: [Widget]
    private let kindRows = Gtk.box(vertical: true, spacing: 4, classes: ["tower-indented"])
    private let dryRun: Widget
    private let hidesPasswords: Widget
    private var rules: TowerState.Rules?
    /// Whether a change in the widgets is this app's own and not the user's.
    private var isUpdating = false
    /// How many of the user's changes are on their way, before which what the helper says is old.
    private var changes = 0

    init(client: TowerClient) {
        self.client = client
        modeButtons = Self.modes.map { unsafe Widget(gtk_check_button_new_with_label($0.name)!) }
        kindButtons = Self.kinds.map { unsafe Widget(gtk_check_button_new_with_label($0.name)!) }
        dryRun = unsafe Widget(gtk_switch_new()!)
        hidesPasswords = unsafe Widget(gtk_switch_new()!)
        unsafe g_object_ref_sink(widget.raw)
        build()
    }

    deinit { unsafe g_object_unref(widget.raw) }

    private func build() {
        Gtk.append(widget, Gtk.label("Ask me before", classes: ["tower-section"]))
        let asking = Gtk.box(vertical: true, spacing: 4, classes: ["card", "tower-card"])
        for button in modeButtons {
            if let first = modeButtons.first, unsafe first.raw != button.raw { unsafe gtk_check_button_set_group(button.cast(), first.cast()) }
            Gtk.append(asking, button)
            if unsafe button.raw == modeButtons[1].raw { Gtk.append(asking, kindRows) }
        }
        for button in kindButtons { Gtk.append(kindRows, button) }
        Gtk.append(asking, Gtk.label("Buttons are known by their names in English.", classes: ["tower-dim"], wrap: true))
        Gtk.append(widget, asking)
        for button in modeButtons + kindButtons { onChange(of: button) }
        Gtk.append(widget, Gtk.label("Dry run", classes: ["tower-section"]))
        Gtk.append(widget, card("Only say what would be done", "Each step says what it would do, and does nothing. For your AI and for agents.", dryRun))
        Gtk.append(widget, Gtk.label("Pictures", classes: ["tower-section"]))
        Gtk.append(widget, card(
            "Hide passwords in pictures", "Password fields and password managers are blacked out. Films leave out password managers only.", hidesPasswords
        ))
    }

    private func card(_ title: String, _ detail: String, _ toggle: Widget) -> Widget {
        let card = Gtk.box(vertical: true, spacing: 8, classes: ["card", "tower-card"])
        let row = Gtk.box(vertical: false, spacing: 8)
        let label = Gtk.label(title, ellipsize: true)
        unsafe gtk_widget_set_valign(toggle.pointer, GTK_ALIGN_CENTER)
        unsafe gtk_label_set_mnemonic_widget(label.opaque, toggle.pointer)
        Gtk.append(row, label, Gtk.spacer(), toggle)
        Gtk.append(card, row, Gtk.label(detail, classes: ["tower-dim"], wrap: true))
        onChange(of: toggle)
        return card
    }

    private func onChange(of toggle: Widget) {
        unsafe Gtk.onChange(of: "active", on: toggle.raw) { [weak self] in self?.changed() }
    }

    /// Shows how things stand.
    func update(_ now: TowerState.Rules?) {
        guard let now, now != rules, changes == 0 else { return }
        rules = now
        isUpdating = true
        defer { isUpdating = false }
        for (button, mode) in zip(modeButtons, Self.modes) { unsafe gtk_check_button_set_active(button.cast(), mode.id == now.mode ? 1 : 0) }
        for (button, kind) in zip(kindButtons, Self.kinds) { unsafe gtk_check_button_set_active(button.cast(), now.kinds.contains(kind.id) ? 1 : 0) }
        unsafe gtk_switch_set_active(dryRun.opaque, now.dryRun ? 1 : 0)
        unsafe gtk_switch_set_active(hidesPasswords.opaque, now.hidesPasswords ? 1 : 0)
        unsafe gtk_widget_set_visible(kindRows.pointer, now.mode == "chosen" ? 1 : 0)
    }

    /// Tells the helper what the widgets say now, as the user left them.
    private func changed() {
        guard !isUpdating, rules != nil else { return }
        let chosen = zip(modeButtons, Self.modes).first { unsafe gtk_check_button_get_active($0.0.cast()) != 0 }?.1.id
        guard let chosen else { return }
        let kinds = zip(kindButtons, Self.kinds).filter { unsafe gtk_check_button_get_active($0.0.cast()) != 0 }.map(\.1.id)
        let wanted = TowerState.Rules(
            mode: chosen, kinds: kinds, dryRun: unsafe gtk_switch_get_active(dryRun.opaque) != 0, hidesPasswords: unsafe gtk_switch_get_active(hidesPasswords.opaque) != 0
        )
        guard wanted != rules else { return }
        rules = wanted
        unsafe gtk_widget_set_visible(kindRows.pointer, chosen == "chosen" ? 1 : 0)
        changes += 1
        client.set(wanted) { [weak self] in self?.changes -= 1 }
    }
}
