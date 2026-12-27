import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// The AI providers to pick from, each opening to how it is reached, and none at all.
final class ProviderPicker {
    let widget = Gtk.box(vertical: true, spacing: 8)
    private var cards: [ProviderCard] = []
    private let none: ProviderHead
    private var open: AIProvider?
    private var hasAppeared = false
    private var talk: TowerState.Talk?

    init(_ actions: ProviderActions) {
        var pressNone: () -> Void = {}
        let sign = ProviderLogo.boxed(Gtk.icon("action-unavailable-symbolic", size: 18))
        none = ProviderHead(sign, "No AI", "Only the commands \(HarnessProduct.displayName) knows") { pressNone() }
        for provider in AIProvider.allCases {
            let card = ProviderCard(provider, actions) { [weak self] in self?.toggle(provider) }
            cards.append(card)
            Gtk.append(widget, card.widget)
        }
        Gtk.append(widget, none.widget)
        Gtk.style(none.widget, ["card", "otto-provider"])
        pressNone = { [weak self] in
            self?.show(nil)
            actions.window.talk(pick: .init(thinker: "none")) { _ in }
        }
    }

    func update(_ talk: TowerState.Talk) {
        self.talk = talk
        let current = TalkTexts.current(talk)
        for card in cards { card.update(talk, isInUse: card.provider == current) }
        none.update(isInUse: current == nil)
        Gtk.mark(none.widget, "in-use", current == nil)
        if hasAppeared, !hasChosen { chooseFirst() }
    }

    private var hasChosen = false

    /// Opens the provider in use when the user first comes to the page.
    func appear() {
        hasAppeared = true
        if hasChosen { cards.first { $0.provider == open }?.appear() } else { chooseFirst() }
    }

    /// Takes away keys that were typed and not used.
    func clear() { for card in cards { card.clear() } }

    private func chooseFirst() {
        guard let talk else { return }
        hasChosen = true
        show(TalkTexts.current(talk))
    }

    private func toggle(_ provider: AIProvider) {
        show(open == provider ? nil : provider)
        if let card = cards.first(where: \.isOpen) { Gtk.reveal(card.widget) }
    }

    private func show(_ provider: AIProvider?) {
        open = provider
        for card in cards { card.isOpen = card.provider == provider }
    }
}

/// A provider's logo, its name and how it is reached, as one button.
final class ProviderHead {
    let widget: Widget
    private let mark = Gtk.label("✓ In use", classes: ["otto-good"])

    init(_ logo: Widget, _ name: String, _ detail: String, press: @escaping () -> Void) {
        let row = Gtk.box(vertical: false, spacing: 14)
        let words = Gtk.box(vertical: true, spacing: 1)
        Gtk.widen(words)
        Gtk.append(words, Gtk.label(name, classes: ["tower-title"]), PageParts.note(detail))
        Gtk.append(row, logo, words, mark)
        widget = unsafe Widget(gtk_button_new()!)
        unsafe gtk_button_set_child(widget.cast(), row.pointer)
        Gtk.style(widget, ["flat", "otto-head"])
        unsafe Gtk.connect(widget.raw, "clicked", press)
        Gtk.show(mark, false)
    }

    func update(isInUse: Bool) { Gtk.show(mark, isInUse) }
}

/// One provider: closed, its name; open, its tool or a key, and the model.
final class ProviderCard {
    let provider: AIProvider
    let widget = Gtk.box(vertical: true, classes: ["card", "otto-provider"])
    private let actions: ProviderActions
    private let head: ProviderHead
    private let body = Gtk.box(vertical: true, spacing: 10)
    private var tool: ToolFields?
    private var key: KeyFields?
    private var way = TalkTexts.Way.key
    private var talk: TowerState.Talk?

    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            Gtk.show(body, isOpen)
            if isOpen { appear() } else { clear() }
        }
    }

    init(_ provider: AIProvider, _ actions: ProviderActions, toggle: @escaping () -> Void) {
        self.provider = provider
        self.actions = actions
        head = ProviderHead(ProviderLogo.widget(provider), provider.name, provider.detail, press: toggle)
        Gtk.margins(body, top: 4, bottom: 14, start: 62, end: 14)
        Gtk.append(widget, head.widget, body)
        Gtk.show(body, false)
    }

    /// Makes the fields when the card is first opened, at the way that is in use.
    private func build() {
        guard key == nil, let talk else { return }
        let key = KeyFields(provider, actions)
        self.key = key
        if let tool = provider.tool {
            let fields = ToolFields(provider, tool, actions)
            self.tool = fields
            way = TalkTexts.isInUse(provider, .key, talk) ? .key : .tool
            Gtk.append(body, ways(tool), fields.widget)
            fields.update(talk)
        }
        Gtk.append(body, key.widget)
        key.update(talk)
        showWay()
    }

    /// The two ways to reach a provider that a tool can reach, side by side.
    private func ways(_ tool: AIProvider.Tool) -> Widget {
        let line = Gtk.box(vertical: false, classes: ["linked"])
        let made = [(tool.name, TalkTexts.Way.tool), ("API key", .key)].map { name, way in
            let button = unsafe Widget(gtk_toggle_button_new_with_label(name)!)
            unsafe gtk_toggle_button_set_active(button.cast(), way == self.way ? 1 : 0)
            return (button, way)
        }
        unsafe gtk_toggle_button_set_group(made[1].0.cast(), made[0].0.cast())
        for (button, way) in made {
            unsafe Gtk.connect(button.raw, "toggled") { [weak self] in
                guard let self, unsafe gtk_toggle_button_get_active(button.cast()) != 0, self.way != way else { return }
                self.way = way
                self.showWay()
                self.appear()
            }
            Gtk.append(line, button)
        }
        return line
    }

    private func showWay() {
        if let tool { Gtk.show(tool.widget, way == .tool) }
        if let key { Gtk.show(key.widget, way == .key) }
    }

    /// Looks up what the open fields show.
    func appear() {
        guard isOpen else { return }
        build()
        if way == .tool { tool?.appear() } else { key?.appear() }
    }

    func update(_ talk: TowerState.Talk, isInUse: Bool) {
        self.talk = talk
        head.update(isInUse: isInUse)
        Gtk.mark(widget, "in-use", isInUse)
        tool?.update(talk)
        key?.update(talk)
    }

    func clear() { key?.clear() }
}
