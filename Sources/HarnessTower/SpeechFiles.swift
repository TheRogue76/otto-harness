import CGtk
import Foundation
import HarnessProtocol

/// Getting what turns speech into text: what it is and what it takes with a button to download it, and then
/// how far that is with one to cancel.
final class SpeechFiles {
    let widget = Gtk.box(vertical: true, spacing: 10)
    private let question = Gtk.label("", classes: ["otto-detail"], wrap: true)
    private let credit = SpeechFiles.credits()
    private let bar: Widget
    private let line = Gtk.label("", classes: ["tower-dim"], wrap: true)
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private let get: Widget
    private let cancel: Widget
    private let older: Widget

    init(_ actions: WindowActions) {
        bar = unsafe Widget(gtk_progress_bar_new()!)
        get = Gtk.button("Download", classes: ["suggested-action"]) { actions.speech(.get) }
        cancel = Gtk.button("Cancel") { actions.speech(.cancel) }
        Gtk.name(bar, "Download")
        older = Gtk.button("") { actions.speech(.remove) }
        let buttons = Gtk.box(vertical: false, spacing: 8)
        Gtk.append(buttons, get, older, cancel)
        Gtk.append(widget, question, credit, problem, line, bar, buttons)
    }

    /// Whose work the model and the engine are, with links to them.
    static func credits() -> Widget {
        let (credit, links) = (Gtk.box(vertical: true), Gtk.box(vertical: false, spacing: 16))
        Gtk.append(links, Gtk.link(SpeechTexts.modelName, SpeechTexts.model), Gtk.link(SpeechTexts.licenseName, SpeechTexts.license), Gtk.link(SpeechTexts.engineLicenseName, SpeechTexts.engineLicense))
        Gtk.append(credit, PageParts.note(SpeechTexts.credit), links)
        return credit
    }

    func update(_ speech: TowerState.Talk.Speech) {
        let progress = SpeechTexts.progress(speech)
        Gtk.set(question, SpeechTexts.question(speech))
        Gtk.set(line, progress ?? "")
        Gtk.set(problem, speech.problem ?? "")
        unsafe gtk_button_set_label(older.cast(), SpeechTexts.older(speech) ?? "")
        unsafe gtk_progress_bar_set_fraction(bar.opaque, speech.progress)
        for (widget, isShown) in [(question, progress == nil), (credit, progress == nil), (get, progress == nil), (older, progress == nil && speech.older != nil), (bar, progress != nil), (line, progress != nil), (cancel, progress != nil), (problem, progress == nil && speech.problem != nil)] {
            Gtk.show(widget, isShown)
        }
    }
}

/// The settings for speaking to the bar, on the page Talk.
final class SpeechRows {
    let widget = Gtk.box(vertical: true, spacing: 6)
    private let files: SpeechFiles
    private let filesCard = Gtk.box(vertical: true, classes: ["card", "tower-card"])
    private let rows = PageParts.rows()
    private var (toggle, always): (SwitchRow?, SwitchRow?)
    private let microphones: Widget
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private let credit = SpeechFiles.credits()
    private let removal: Widget
    private let remove: Widget
    private let (sure, keep): (Widget, Widget)
    private let actions: WindowActions
    private var choices: [MicrophoneDevice] = []
    private var inputs: SoundInputs?
    private var speech: TowerState.Talk.Speech?
    private var isFollowing = false
    private var keys: String?
    private var isAsking = false
    private var said: String?

    init(_ actions: WindowActions) {
        self.actions = actions
        files = SpeechFiles(actions)
        microphones = unsafe Widget(adw_combo_row_new()!)
        PageParts.name(microphones, "Microphone", nil)
        var press: (Bool?) -> Void = { _ in }
        remove = Gtk.button("Remove…") { press(nil) }
        sure = Gtk.button("Remove", classes: ["destructive-action"]) { press(true) }
        keep = Gtk.button("Keep") { press(false) }
        let buttons = Gtk.box(vertical: false, spacing: 8)
        Gtk.append(buttons, remove, keep, sure)
        removal = PageParts.row("Speech files", nil, end: buttons)
        let toggle = SwitchRow("Hold it to speak", SpeechTexts.hears(isAlways: false)) { [weak self] in
            self?.send(.init(token: actions.client.token, speaks: $0))
        }
        self.toggle = toggle
        let always = SwitchRow("Always listening", SpeechTexts.always(isOn: false, keys: nil, isHeadset: false)) { [weak self] in
            self?.send(.init(token: actions.client.token, always: $0))
        }
        self.always = always
        for row in [toggle.widget, always.widget, microphones, removal] { PageParts.add(row, to: rows) }
        Gtk.append(filesCard, files.widget)
        Gtk.append(widget, Gtk.label("Speaking", classes: ["tower-section"]), filesCard, rows, problem, credit)
        Gtk.show(widget, false)
        press = { [weak self] in self?.askToRemove($0) }
        unsafe Gtk.onChange(of: "selected", on: microphones.raw) { [weak self] in self?.pick() }
    }

    private func send(_ params: TowerTalkMethod.Params) {
        said = nil
        actions.talk(params) { [weak self] in
            self?.said = $0
            self?.show()
        }
    }

    /// Asks once before the files are removed.
    private func askToRemove(_ answer: Bool?) {
        isAsking = answer == nil
        show()
        if answer == true { send(.init(token: actions.client.token, speech: .remove)) }
    }

    private func pick() {
        let index = Int(unsafe adw_combo_row_get_selected(microphones.cast()))
        guard !isFollowing, choices.indices.contains(index), choices[index].id != speech?.microphone else { return }
        send(.init(token: actions.client.token, microphone: choices[index].id))
    }

    /// Looks up the microphones, off GTK's thread.
    func appear() {
        guard speech?.standing == .ready else { return }
        let callback = GtkThread<(SoundInputs) -> Void> { [weak self] in
            self?.inputs = $0
            self?.show()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let inputs = SoundInputs.read()
            Gtk.onMain { callback.value(inputs) }
        }
    }

    func update(_ speech: TowerState.Talk.Speech?, keys: String?) {
        self.keys = keys
        let wasReady = self.speech?.standing == .ready
        self.speech = speech
        Gtk.show(widget, speech != nil)
        show()
        if !wasReady { appear() }
    }

    private func show() {
        guard let speech else { return }
        let isReady = speech.standing == .ready
        if !isReady { isAsking = false }
        for part in [rows, credit] { Gtk.show(part, isReady) }
        Gtk.show(filesCard, !isReady)
        if !isReady { files.update(speech) }
        toggle?.update(isOn: speech.isOn)
        let isAlways = speech.isAlways == true
        always?.update(isOn: isAlways)
        if let toggle { PageParts.name(toggle.widget, "Hold it to speak", SpeechTexts.hears(isAlways: isAlways)) }
        if let always {
            unsafe gtk_widget_set_sensitive(always.widget.pointer, speech.isOn ? 1 : 0)
            PageParts.name(always.widget, "Always listening", SpeechTexts.always(isOn: isAlways, keys: keys, isHeadset: inputs?.wanted(speech.microphone)?.isHeadset == true, escapeWaits: speech.escapeWaitsForLogin == true))
        }
        let room = SpeechTexts.size(speech.room, up: true)
        PageParts.name(removal, "Speech files", isAsking ? "Remove them? That frees \(room) and turns speaking off." : "The engine and its model take \(room).")
        Gtk.show(remove, !isAsking)
        for button in [keep, sure] { Gtk.show(button, isAsking) }
        Gtk.show(microphones, speech.isOn)
        let wrong = said ?? speech.problem ?? (speech.isOn ? inputs.flatMap { SpeechTexts.problem($0, picked: speech.microphone) } : nil)
        Gtk.set(problem, wrong ?? "")
        Gtk.show(problem, isReady && wrong != nil)
        list(speech.microphone)
        PageParts.name(microphones, "Microphone", inputs.flatMap { SpeechTexts.note($0, picked: speech.microphone, isAlways: speech.isOn && isAlways) })
    }

    /// Shows the microphones there are, with the picked one.
    private func list(_ picked: String) {
        isFollowing = true
        defer { isFollowing = false }
        let choices = SpeechTexts.choices(inputs ?? SoundInputs(), picked: picked)
        if choices != self.choices {
            self.choices = choices
            let names = unsafe gtk_string_list_new(nil)
            for choice in choices { unsafe gtk_string_list_append(names, choice.name) }
            unsafe adw_combo_row_set_model(microphones.cast(), names)
            unsafe g_object_unref(UnsafeMutableRawPointer(names))
        }
        let index = choices.firstIndex { $0.id == picked } ?? 0
        if Int(unsafe adw_combo_row_get_selected(microphones.cast())) != index { unsafe adw_combo_row_set_selected(microphones.cast(), guint(index)) }
    }
}
