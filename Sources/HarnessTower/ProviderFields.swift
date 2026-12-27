import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// What the fields of a provider do for the user, and what they need to know.
struct ProviderActions {
    let window: WindowActions
    /// Where a tool is on this computer, as last looked up.
    let find: (AIProvider.Tool) -> URL?

    /// Takes over what the user picked, and says in `problem` what went wrong.
    func use(_ pick: TowerTalkMethod.Params.Pick, problem: Widget) {
        window.talk(pick: pick) { said in
            Gtk.set(problem, said ?? "")
            Gtk.show(problem, said != nil)
        }
    }
}

/// Using a provider through the user's own tool.
final class ToolFields {
    let widget = Gtk.box(vertical: true, spacing: 8)
    private let provider: AIProvider
    private let tool: AIProvider.Tool
    private let actions: ProviderActions
    private let found = Gtk.label("✓ Found on this computer", classes: ["otto-good"])
    private let detail: Widget
    private let use: Widget
    private let look: Widget
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private var chooser: ModelChooser?
    private var models: [String]?
    private var isLooking = false
    private var talk: TowerState.Talk?

    init(_ provider: AIProvider, _ tool: AIProvider.Tool, _ actions: ProviderActions) {
        (self.provider, self.tool, self.actions) = (provider, tool, actions)
        detail = Gtk.label("", classes: ["tower-dim"], wrap: true)
        var pressUse: () -> Void = {}
        var pressLook: () -> Void = {}
        use = Gtk.button("Use \(tool.name)", classes: ["suggested-action"]) { pressUse() }
        look = Gtk.button("Show its models", classes: ["tower-small"]) { pressLook() }
        let line = Gtk.box(vertical: false, spacing: 12)
        Gtk.widen(detail)
        Gtk.append(line, found, detail, use)
        Gtk.append(widget, line)
        if tool == .openCode {
            let chooser = ModelChooser(usual: provider == .openRouter ? "The model OpenCode uses" : nil) { [weak self] in self?.take($0) }
            self.chooser = chooser
            unsafe gtk_widget_set_halign(look.pointer, GTK_ALIGN_START)
            Gtk.append(widget, chooser.widget, look)
        }
        Gtk.append(widget, problem)
        Gtk.show(problem, false)
        pressUse = { [weak self] in self?.pressedUse() }
        pressLook = { [weak self] in self?.lookUp() }
    }

    private var isThere: Bool { actions.find(tool) != nil }
    private var isInUse: Bool { talk.map { TalkTexts.isInUse(provider, .tool, $0) } ?? false }

    /// Looks for the models of a tool that is in use, once the user has opened the provider.
    func appear() {
        if tool == .openCode, isInUse, models == nil { lookUp() }
        show()
    }

    func update(_ talk: TowerState.Talk) {
        self.talk = talk
        show()
    }

    private func show() {
        let isThere = isThere
        Gtk.show(found, isThere)
        Gtk.set(detail, isThere ? (tool == .claudeCode ? "Uses the plan you already pay for" : "Signed in as you are")
            : "Not on this computer. Install \(tool.name) and sign in, then come back.")
        Gtk.show(use, isThere && !isInUse)
        guard let chooser else { return }
        Gtk.show(chooser.widget, isThere && (provider == .openRouter || models?.isEmpty == false || isInUse))
        Gtk.show(look, isThere && models == nil)
        Gtk.enable(look, !isLooking)
        unsafe gtk_button_set_label(look.cast(), isLooking ? "Looking…" : "Show its models")
        chooser.update(models ?? [], chosen: isInUse ? talk?.model : nil)
    }

    private func pressedUse() {
        guard tool == .openCode, provider == .deepSeek else { return take("") }
        lookUp { [weak self] models in
            if let first = models.first { self?.take(first) }
        }
    }

    private func take(_ model: String) {
        let kind = tool == .claudeCode ? "claudeCode" : "openCode"
        actions.use(.init(thinker: kind, provider: provider.rawValue, model: model), problem: problem)
    }

    /// Asks the tool for its models away from GTK's thread.
    private func lookUp(_ then: @escaping ([String]) -> Void = { _ in }) {
        guard !isLooking, let program = actions.find(tool) else { return }
        isLooking = true
        show()
        let finish = GtkThread { [weak self] (all: [String]) in
            guard let self else { return }
            let own = self.provider.own(all)
            (self.isLooking, self.models) = (false, own)
            let isMissing = own.isEmpty && self.provider == .deepSeek
            Gtk.set(self.problem, "\(self.tool.name) has no \(self.provider.name) model yet. Sign in to one there first.")
            Gtk.show(self.problem, isMissing)
            self.show()
            Gtk.reveal(self.widget)
            then(own)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let all = (try? OpenCodeThinker.models(of: program)) ?? []
            Gtk.onMain { finish.value(all) }
        }
    }
}

/// Using a provider with a key, or a server of the user's own: the address, the key and the model. What is
/// typed as a key goes to the helper with the address it was typed for, and to nobody else.
final class KeyFields {
    let widget = Gtk.box(vertical: true, spacing: 8)
    private let provider: AIProvider
    private let actions: ProviderActions
    private let addressField: Widget
    private let keyField: Widget
    private let connectButton: Widget
    private let forget: Widget
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private let withoutKeyring = Gtk.label("", classes: ["tower-dim"], wrap: true)
    private var chooser: ModelChooser?
    private var models: [String] = []
    /// The address the models are of.
    private var connected = ""
    /// The address that was there when the key was typed.
    private var typedFor: String?
    private var isLooking = false
    private var talk: TowerState.Talk?

    init(_ provider: AIProvider, _ actions: ProviderActions) {
        (self.provider, self.actions) = (provider, actions)
        addressField = unsafe Widget(gtk_entry_new()!)
        keyField = unsafe Widget(gtk_password_entry_new()!)
        var pressConnect: () -> Void = {}
        var pressForget: () -> Void = {}
        connectButton = Gtk.button("Connect") { pressConnect() }
        forget = Gtk.button("Forget the key", classes: ["tower-small"]) { pressForget() }
        let chooser = ModelChooser { [weak self] in self?.take($0) }
        self.chooser = chooser
        if provider == .local { Gtk.append(widget, servers(), addressField) }
        unsafe gtk_entry_set_placeholder_text(addressField.cast(), "http://192.168.1.20:8000/v1")
        Gtk.name(addressField, "Address")
        Gtk.name(keyField, "Key")
        if let address = provider.address { Gtk.setText(addressField, address) }
        let line = Gtk.box(vertical: false, spacing: 8)
        Gtk.widen(keyField)
        Gtk.append(line, keyField, connectButton)
        unsafe gtk_widget_set_halign(forget.pointer, GTK_ALIGN_START)
        Gtk.append(widget, line, forget, withoutKeyring, problem, chooser.widget)
        Gtk.show(problem, false)
        pressConnect = { [weak self] in self?.connect(isAsked: true) }
        pressForget = { [weak self] in self?.pressedForget() }
        for field in [addressField, keyField] { unsafe Gtk.connect(field.raw, "activate") { [weak self] in self?.connect(isAsked: true) } }
        unsafe Gtk.connect(addressField.raw, "changed") { [weak self] in self?.addressChanged() }
        unsafe Gtk.connect(keyField.raw, "changed") { [weak self] in self?.keyChanged() }
    }

    private func servers() -> Widget {
        let line = Gtk.box(vertical: false, spacing: 6)
        for server in AIProvider.servers {
            Gtk.append(line, Gtk.button(server.name, classes: ["tower-small"]) { [weak self] in
                guard let self else { return }
                Gtk.setText(self.addressField, server.address)
                self.connect(isAsked: true)
            })
        }
        return line
    }

    private var address: String { Gtk.text(addressField).trimmingCharacters(in: .whitespacesAndNewlines) }
    private var typed: String { Gtk.text(keyField).trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasKey: Bool { talk?.keptKeys.contains(address) ?? false }
    private var isInUse: Bool { talk.map { TalkTexts.isInUse(provider, .key, $0) && $0.address == address } ?? false }

    /// Asks for the models of a provider that is in use, once the user has opened it.
    func appear() {
        if provider == .local, address.isEmpty, let talk, AIProvider.at(talk.address) == .local { Gtk.setText(addressField, talk.address) }
        if isInUse, models.isEmpty { connect(isAsked: false) }
        show()
    }

    func update(_ talk: TowerState.Talk) {
        self.talk = talk
        show()
    }

    /// Takes away a key that was typed and not used.
    func clear() { Gtk.setText(keyField, "") }

    private func show() {
        guard let talk else { return }
        Gtk.set(keyField, "placeholder-text", TalkTexts.keyHint(provider, hasKey: hasKey))
        Gtk.enable(keyField, talk.keyProblem == nil)
        Gtk.set(withoutKeyring, talk.keyProblem.map { TalkTexts.withoutKeyring(provider, $0) } ?? "")
        Gtk.show(withoutKeyring, talk.keyProblem != nil)
        Gtk.show(forget, hasKey)
        unsafe gtk_button_set_label(connectButton.cast(), isLooking ? "Looking…" : "Connect")
        Gtk.enable(connectButton, !isLooking && !address.isEmpty && (provider == .local || !typed.isEmpty || hasKey))
        if let chooser {
            Gtk.show(chooser.widget, !models.isEmpty || isInUse)
            chooser.update(models, chosen: isInUse ? talk.model : nil)
        }
    }

    private func addressChanged() {
        if let typedFor, !typedFor.isEmpty, typedFor != address { clear() }
        if address != connected { models = [] }
        say(nil)
        show()
    }

    private func keyChanged() {
        typedFor = typed.isEmpty ? nil : typedFor ?? address
        show()
    }

    private func say(_ text: String?) {
        Gtk.set(problem, text ?? "")
        Gtk.show(problem, text != nil)
    }

    /// Asks for the models at the address, which says whether the key is right and has it kept.
    private func connect(isAsked: Bool) {
        let (address, typed) = (address, typed)
        guard !isLooking, !address.isEmpty, provider == .local || !typed.isEmpty || hasKey else { return }
        isLooking = true
        say(nil)
        show()
        actions.window.client.models(at: address, key: typed.isEmpty ? nil : typed, isAsked: isAsked) { [weak self] result in
            guard let self else { return }
            self.isLooking = false
            self.actions.window.changed()
            defer {
                self.show()
                if isAsked { Gtk.reveal(self.widget) }
            }
            guard address == self.address else { return }
            (self.models, self.connected) = (result.models, address)
            self.say(result.problem)
            if result.problem == nil, typed == self.typed { self.clear() }
        }
    }

    private func pressedForget() {
        let address = address
        clear()
        actions.window.talk(forgets: address) { [weak self] said in
            guard let self else { return }
            self.say(said)
            if said == nil { self.models = [] }
            self.show()
        }
    }

    private func take(_ model: String) {
        actions.use(.init(thinker: "model", provider: provider.rawValue, address: address, model: model), problem: problem)
    }
}
