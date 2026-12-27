import HarnessProtocol

/// What the panel and the window's first page show while steps are only told.
enum DryRun {
    /// Says that nothing is done, with a way to end that.
    static func card(end: @escaping () -> Void) -> Widget {
        let card = Gtk.box(vertical: false, spacing: 8, classes: ["card", "tower-card"])
        let said = Gtk.label("Dry run is on: every step says what it would do, and does nothing.", classes: ["tower-warning"], wrap: true)
        let button = Gtk.button("Turn it off", classes: ["tower-small"], end)
        Gtk.widen(said)
        Gtk.middle(button)
        Gtk.append(card, said, button)
        return card
    }

    /// The rules with steps done again.
    static func off(_ rules: TowerState.Rules) -> TowerState.Rules {
        var rules = rules
        rules.dryRun = false
        return rules
    }
}
