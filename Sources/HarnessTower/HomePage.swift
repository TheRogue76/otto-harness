import CGtk
import HarnessProtocol

/// Who is at work, whether Otto can work, and the offer of the bar.
final class HomePage: Page {
    let widget = PageParts.column()
    private let title = PageParts.title("")
    private let detail = Gtk.label("", classes: ["otto-detail"], wrap: true)
    private let dot = Gtk.box(vertical: false, classes: ["otto-dot"])
    private let setUp: Widget
    private let driving = Gtk.label("", classes: ["tower-pill", "driving"])
    private let dryRun = Gtk.box(vertical: true)
    private var rules: TowerState.Rules?
    private let sessions: SessionList
    private let numbers: [TowerPage: Widget]
    private let talkOffer = PageParts.note(TalkTexts.offer(speaks: false))
    private let offer = Gtk.box(vertical: true, spacing: 10)

    init(_ actions: WindowActions) {
        setUp = Gtk.button("Set up…", classes: ["suggested-action", "tower-wide"]) { actions.openSetup() }
        sessions = SessionList(empty: Self.nobody()) { actions.act($0, $1) }
        numbers = [.agents: Self.number(), .journal: Self.number(), .rules: Self.number()]
        let top = Gtk.box(vertical: false, spacing: 12)
        let words = Gtk.box(vertical: true, spacing: 6)
        let line = Gtk.box(vertical: false, spacing: 8)
        for widget in [dot, setUp, driving] { Gtk.middle(widget) }
        Gtk.widen(words)
        Gtk.append(line, dot, detail)
        Gtk.append(words, title, line)
        Gtk.append(top, words, driving, setUp)
        let tiles = Gtk.box(vertical: false, spacing: 14)
        unsafe gtk_box_set_homogeneous(tiles.cast(), 1)
        for (page, name) in [(TowerPage.agents, "Paired agents"), (.journal, "Steps today"), (.rules, "Rules")] {
            if let number = numbers[page] { Gtk.append(tiles, Self.tile(name, number) { actions.show(page) }) }
        }
        Gtk.append(offer, PageParts.note("Also in \(HarnessProduct.displayName), if you want it"), Self.offered(talkOffer) { actions.setUpTalk() }, PageParts.note("Skip it and nothing changes."))
        Gtk.append(widget, top, dryRun, sessions.widget, tiles, offer)
        Gtk.append(dryRun, DryRun.card { [weak self] in if let rules = self?.rules { actions.set(DryRun.off(rules)) } })
    }

    /// What stands in place of the agents while none is at work.
    static func nobody() -> Widget {
        let card = Gtk.box(vertical: true, spacing: 4, classes: ["card", "tower-card"])
        Gtk.append(
            card, Gtk.label("No agent is working right now", classes: ["tower-title"]),
            PageParts.note("Agents connect through the \(HarnessProduct.commandName) command. Their sessions show up here as they work.")
        )
        Gtk.keep(card)
        return card
    }

    private static func number() -> Widget { Gtk.label("–", classes: ["otto-number"]) }

    private static func tile(_ name: String, _ number: Widget, open: @escaping () -> Void) -> Widget {
        let words = Gtk.box(vertical: true, spacing: 4)
        Gtk.append(words, PageParts.note(name), number)
        let tile = unsafe Widget(gtk_button_new()!)
        unsafe gtk_button_set_child(tile.cast(), words.pointer)
        Gtk.style(tile, ["card", "otto-tile"])
        unsafe Gtk.connect(tile.raw, "clicked", open)
        return tile
    }

    /// The offer of the bar, with `detail` saying what it does.
    static func offered(_ detail: Widget, open: @escaping () -> Void) -> Widget {
        let card = Gtk.box(vertical: false, spacing: 16, classes: ["card", "tower-card"])
        let words = Gtk.box(vertical: true, spacing: 4)
        Gtk.widen(words)
        Gtk.append(
            words, Gtk.label("Talk to \(HarnessProduct.displayName)", classes: ["tower-title"]),
            detail
        )
        let button = Gtk.button("Set up", classes: ["suggested-action"], open)
        Gtk.middle(button)
        Gtk.append(card, ProviderLogo.boxed(Gtk.icon("input-keyboard-symbolic", size: 18)), words, button)
        return card
    }

    func update(_ state: TowerWindowState) {
        let tower = state.tower
        let (heading, line) = PageTexts.readiness(tower)
        Gtk.set(title, heading)
        Gtk.set(detail, line)
        Gtk.mark(dot, "missing", !tower.missing.isEmpty)
        Gtk.show(setUp, !tower.missing.isEmpty)
        let busy = tower.missing.isEmpty ? PageTexts.driving(tower) : nil
        Gtk.set(driving, "● \(busy ?? "")")
        Gtk.show(driving, busy != nil)
        rules = tower.rules
        Gtk.show(dryRun, tower.rules?.dryRun == true)
        sessions.update(tower.sessions, stopped: tower.stopped)
        for (page, number) in [(TowerPage.agents, tower.paired.count.formatted()), (.journal, PageTexts.steps(state)), (.rules, PageTexts.rules(state))] {
            if let label = numbers[page] { Gtk.set(label, number) }
        }
        Gtk.set(talkOffer, TalkTexts.offer(speaks: tower.talk?.speech != nil))
        Gtk.show(offer, tower.talk?.isOn == false && tower.talk?.unavailable == nil)
    }
}
