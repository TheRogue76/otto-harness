import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// Where the user's tools are, looked up again after a few seconds, since one may just be installed.
final class ToolFinder {
    private var programs: (found: [AIProvider.Tool: URL], asked: Date)?

    func find(_ tool: AIProvider.Tool) -> URL? {
        if programs.map({ Date().timeIntervalSince($0.asked) > 3 }) ?? true {
            var found: [AIProvider.Tool: URL] = [:]
            for tool in [AIProvider.Tool.claudeCode, .openCode] { found[tool] = tool.find() }
            programs = (found, Date())
        }
        return programs?.found[tool]
    }
}

/// The bar the user asks Otto things in: whether it is on, with its keys, speaking to it, and the AI for
/// what Otto doesn't know; or the offer to set it up while it is off.
final class TalkPage: Page {
    let widget = PageParts.column()
    private var toggle: SwitchRow?
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private let note = PageParts.note("")
    private let settings = PageParts.column()
    private let offer = Gtk.box(vertical: true, spacing: 10)
    private let offered = PageParts.note("")
    private let offerProblem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private let speech: SpeechRows
    private var picker: ProviderPicker?
    private var talk: TowerState.Talk?
    /// What went wrong with the user's last change.
    private var said: String?
    private let tools: ToolFinder

    init(_ actions: WindowActions, _ tools: ToolFinder) {
        self.tools = tools
        speech = SpeechRows(actions)
        let toggle = SwitchRow("Ask \(HarnessProduct.displayName)", "") { [weak self] isOn in
            self?.said = nil
            actions.talk(isOn: isOn) { [weak self] in
                self?.said = $0
                self?.show()
            }
        }
        self.toggle = toggle
        let picker = ProviderPicker(ProviderActions(window: actions, find: { tools.find($0) }))
        self.picker = picker
        let rows = PageParts.rows()
        PageParts.add(toggle.widget, to: rows)
        let again = Gtk.button("Go through the setup again") { actions.setUpTalk() }
        unsafe gtk_widget_set_halign(again.pointer, GTK_ALIGN_START)
        Gtk.append(settings, PageParts.section("The bar", rows, note: problem), speech.widget, PageParts.section("Your AI", picker.widget, note: note), again)
        Gtk.append(offer, HomePage.offered(offered) { actions.setUpTalk() }, offerProblem)
        Gtk.append(widget, PageParts.title("Talk"), settings, offer)
        for part in [problem, settings, offer] { Gtk.show(part, false) }
    }

    func update(_ state: TowerWindowState) {
        guard let talk = state.tower.talk else { return }
        self.talk = talk
        show()
        speech.update(talk.speech, keys: talk.keys)
        picker?.update(talk)
    }

    func appear() {
        picker?.appear()
        speech.appear()
    }

    /// Takes away keys that were typed and not used.
    func clear() { picker?.clear() }

    private func show() {
        guard let talk else { return }
        Gtk.show(settings, talk.isOn)
        Gtk.show(offer, !talk.isOn)
        Gtk.set(offered, TalkTexts.offer(speaks: talk.speech != nil))
        if let toggle {
            PageParts.name(toggle.widget, TalkTexts.title(of: talk), TalkTexts.detail(of: talk))
            toggle.update(isOn: talk.isOn, isEnabled: talk.unavailable == nil || talk.isOn)
        }
        let wrong = said ?? TalkTexts.problem(of: talk)
        for label in [problem, offerProblem] {
            Gtk.set(label, wrong ?? "")
            Gtk.show(label, wrong != nil)
        }
        Gtk.set(note, TalkTexts.note(talk) { tools.find($0) != nil })
    }
}
