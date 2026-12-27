import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// The bar the user asks Otto things in: whether it is on, with its keys, and the AI for what Otto doesn't
/// know.
final class TalkPage: Page {
    let widget = PageParts.column()
    private var toggle: SwitchRow?
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private let note = PageParts.note("")
    private var picker: ProviderPicker?
    private var talk: TowerState.Talk?
    /// What went wrong with the user's last change.
    private var said: String?
    private var programs: (found: [AIProvider.Tool: URL], asked: Date)?

    init(_ actions: WindowActions) {
        let toggle = SwitchRow("Ask \(HarnessProduct.displayName)", "") { [weak self] isOn in
            self?.said = nil
            actions.talk(isOn: isOn) { [weak self] in
                self?.said = $0
                self?.show()
            }
        }
        self.toggle = toggle
        let picker = ProviderPicker(ProviderActions(window: actions, find: { [weak self] in self?.find($0) }))
        self.picker = picker
        let rows = PageParts.rows()
        PageParts.add(toggle.widget, to: rows)
        Gtk.append(widget, PageParts.title("Talk"), PageParts.section("The bar", rows, note: problem), PageParts.section("Your AI", picker.widget, note: note))
        Gtk.show(problem, false)
    }

    /// Where a tool is, looked up again after a few seconds, since the user may be installing it.
    private func find(_ tool: AIProvider.Tool) -> URL? {
        if programs.map({ Date().timeIntervalSince($0.asked) > 3 }) ?? true {
            var found: [AIProvider.Tool: URL] = [:]
            for tool in [AIProvider.Tool.claudeCode, .openCode] { found[tool] = tool.find() }
            programs = (found, Date())
        }
        return programs?.found[tool]
    }

    func update(_ state: TowerWindowState) {
        guard let talk = state.tower.talk else { return }
        self.talk = talk
        show()
        picker?.update(talk)
    }

    func appear() { picker?.appear() }

    /// Takes away keys that were typed and not used.
    func clear() { picker?.clear() }

    private func show() {
        guard let talk else { return }
        if let toggle {
            PageParts.name(toggle.widget, TalkTexts.title(of: talk), TalkTexts.detail(of: talk))
            toggle.update(isOn: talk.isOn, isEnabled: talk.unavailable == nil || talk.isOn)
        }
        let wrong = said ?? TalkTexts.problem(of: talk)
        Gtk.set(problem, wrong ?? "")
        Gtk.show(problem, wrong != nil)
        Gtk.set(note, TalkTexts.note(talk) { find($0) != nil })
    }
}
