import CGtk
import HarnessProtocol

/// The user's rules: what they are asked about first, whether steps are only told, whether passwords are
/// left out of pictures, and the apps agents are kept out of.
final class RulesPage: Page {
    /// How much the user is asked about, by its names in the settings and here.
    static let modes = [(id: "nothing", name: "Nothing"), (id: "chosen", name: "What I choose"), (id: "everything", name: "Every step")]
    /// The kinds of step they can choose.
    static let kinds = [
        (id: "send", name: "Sending a message or a post"), (id: "delete", name: "Deleting something"), (id: "pay", name: "Paying or buying"),
        (id: "signIn", name: "Signing in"),
    ]

    let widget = PageParts.column()
    private let actions: WindowActions
    private let sections = Gtk.box(vertical: true, spacing: 20)
    private let appRows = PageParts.rows()
    private var modeRows: [CheckRow] = []
    private var kindRows: [CheckRow] = []
    private var dryRun: SwitchRow?
    private var hidesPasswords: SwitchRow?
    private var rules: TowerState.Rules?
    private var apps: TowerWindowState.Apps?

    init(_ actions: WindowActions) {
        self.actions = actions
        let words = Gtk.box(vertical: true, spacing: 6)
        Gtk.append(
            words, PageParts.title("Rules"),
            Gtk.label("\(HarnessProduct.displayName) has none unless you add them. They hold for your AI and for every agent.", classes: ["otto-detail"], wrap: true)
        )
        let edit = Gtk.button("Edit the list…", classes: ["tower-small"]) { actions.act(.editPolicy) }
        unsafe gtk_widget_set_halign(edit.pointer, GTK_ALIGN_START)
        build()
        Gtk.append(widget, words, sections, PageParts.section("Apps", appRows, note: edit))
    }

    private func build() {
        let asking = PageParts.rows()
        for mode in Self.modes {
            let row = CheckRow(mode.name, with: modeRows.first) { [weak self] isOn in if isOn { self?.change { $0.mode = mode.id } } }
            modeRows.append(row)
            PageParts.add(row.widget, to: asking)
            guard mode.id == "chosen" else { continue }
            for kind in Self.kinds {
                let row = CheckRow(kind.name, isIndented: true) { [weak self] isOn in
                    self?.change { $0.kinds = $0.kinds.filter { $0 != kind.id } + (isOn ? [kind.id] : []) }
                }
                kindRows.append(row)
                PageParts.add(row.widget, to: asking)
            }
        }
        let dryRun = SwitchRow("Only say what would be done", "Each step says what it would do, and does nothing. For your AI and for agents.") { [weak self] isOn in
            self?.change { $0.dryRun = isOn }
        }
        let hidesPasswords = SwitchRow(
            "Hide passwords in pictures", "Password fields and password managers are blacked out. Films leave out password managers only."
        ) { [weak self] isOn in self?.change { $0.hidesPasswords = isOn } }
        (self.dryRun, self.hidesPasswords) = (dryRun, hidesPasswords)
        let (telling, pictures) = (PageParts.rows(), PageParts.rows())
        PageParts.add(dryRun.widget, to: telling)
        PageParts.add(hidesPasswords.widget, to: pictures)
        Gtk.append(
            sections, PageParts.section("Ask me before", asking, note: PageParts.note("Buttons are known by their names in English.")),
            PageParts.section("Dry run", telling), PageParts.section("Pictures", pictures)
        )
    }

    /// Tells the helper what the user changed.
    private func change(_ edit: (inout TowerState.Rules) -> Void) {
        guard var rules else { return }
        edit(&rules)
        show(rules)
        actions.set(rules)
    }

    func update(_ state: TowerWindowState) {
        Gtk.show(sections, state.tower.rules != nil)
        if let rules = state.tower.rules, rules != self.rules { show(rules) }
        if state.apps != apps { show(state.apps) }
    }

    private func show(_ rules: TowerState.Rules) {
        self.rules = rules
        for (row, mode) in zip(modeRows, Self.modes) { row.update(isOn: mode.id == rules.mode) }
        for (row, kind) in zip(kindRows, Self.kinds) {
            row.update(isOn: rules.kinds.contains(kind.id))
            Gtk.show(row.widget, rules.mode == "chosen")
        }
        dryRun?.update(isOn: rules.dryRun)
        hidesPasswords?.update(isOn: rules.hidesPasswords)
    }

    private func show(_ apps: TowerWindowState.Apps) {
        self.apps = apps
        PageParts.empty(appRows)
        if let problem = apps.problem {
            let row = PageParts.row("The list can’t be read", problem)
            Gtk.style(row, ["otto-problem"])
            return PageParts.add(row, to: appRows)
        }
        let listed = PageTexts.apps(apps)
        if listed.isEmpty { PageParts.add(PageParts.row("Agents may use every app"), to: appRows) }
        for app in listed { PageParts.add(PageParts.row(app.name, end: PageParts.note(app.how)), to: appRows) }
    }
}
