import CGtk
import HarnessClient
import HarnessProtocol

/// The AI providers to pick from in the panel, as a list of which one is on. For now that is Claude,
/// through the user's Claude Code, or no AI.
final class ProviderList {
    /// One that can be picked.
    struct Choice: Equatable {
        /// What the settings call it.
        var thinker: String
        var name: String
        var detail: String
        /// Why it can't be picked here.
        var missing: String?
    }

    let widget = Gtk.box(vertical: true, spacing: 8)
    private let rows: [(choice: Choice, button: Widget)]
    private let note = Gtk.label("", classes: ["tower-dim"], wrap: true)
    private var isUpdating = false

    /// The choices on this computer, where Claude Code is at `claudeCode` if it is there at all.
    static func choices(hasClaudeCode: Bool) -> [Choice] {
        let (claude, tool) = (AIProvider.claude, AIProvider.Tool.claudeCode)
        let missing = "\(tool.name) isn't on this computer. Install it and sign in, then come back."
        return [
            Choice(thinker: "claudeCode", name: claude.name, detail: "Through your \(tool.name), with the plan you already pay for", missing: hasClaudeCode ? nil : missing),
            Choice(thinker: "none", name: "No AI", detail: "Only the commands \(HarnessProduct.displayName) knows"),
        ]
    }

    /// The choice shown as the one in use: the stored one, or no AI for one this version can't use here.
    static func current(_ talk: TowerState.Talk, in choices: [Choice]) -> Choice? {
        choices.first { $0.thinker == talk.thinker && $0.missing == nil } ?? choices.first { $0.thinker == "none" }
    }

    /// Who gets what, or why what was picked isn't used.
    static func note(_ talk: TowerState.Talk, in choices: [Choice]) -> String {
        let instead = "so it works as No AI. Your choice is kept until you pick another."
        switch talk.thinker {
        case "none": return "Nothing leaves this computer."
        case "claudeCode":
            guard choices.first(where: { $0.thinker == talk.thinker })?.missing == nil else { return "Claude Code was picked and isn't on this computer, \(instead)" }
            return "Claude Code gets your request, the names of your open apps and the text of the window you're in."
        default:
            let picked = talk.thinker == "model" ? AIProvider.at(talk.address) : talk.provider.flatMap(AIProvider.init) ?? .openRouter
            let way = talk.thinker == "openCode" ? " through \(AIProvider.Tool.openCode.name)" : ""
            return "\(picked.name)\(way) was picked, which this version can't use on Linux yet, \(instead)"
        }
    }

    /// The list of `choices`, which calls `pick` with the one the user turns on.
    init(_ choices: [Choice], pick: @escaping (Choice) -> Void) {
        rows = choices.map { choice in (choice, unsafe Widget(gtk_check_button_new_with_label(choice.name)!)) }
        for (choice, button) in rows {
            if let first = rows.first, unsafe first.button.raw != button.raw { unsafe gtk_check_button_set_group(button.cast(), first.button.cast()) }
            let text = Gtk.label(choice.missing ?? choice.detail, classes: ["tower-dim", "tower-indented"], wrap: true)
            unsafe gtk_widget_set_sensitive(button.pointer, choice.missing == nil ? 1 : 0)
            Gtk.append(widget, button, text)
            unsafe Gtk.onChange(of: "active", on: button.raw) { [weak self] in
                guard let self, !self.isUpdating, unsafe gtk_check_button_get_active(button.cast()) != 0 else { return }
                pick(choice)
            }
        }
        Gtk.append(widget, note)
    }

    /// Shows how things stand.
    func update(_ talk: TowerState.Talk) {
        isUpdating = true
        defer { isUpdating = false }
        let choices = rows.map(\.choice)
        let current = Self.current(talk, in: choices)
        for (choice, button) in rows { unsafe gtk_check_button_set_active(button.cast(), choice == current ? 1 : 0) }
        unsafe gtk_label_set_text(note.opaque, Self.note(talk, in: choices))
    }
}
