import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// What the bar looks like: a dark pill with a field to ask in, the lines while they run, and what came
/// of them.
@MainActor
final class BarPill {
    nonisolated static let css = """
        .bar-pill { background-color: #111111; color: #F4F4F4; border: 1px solid rgba(255, 255, 255, 0.2); border-radius: 21px; padding: 7px 11px;
            font-size: 14px; opacity: 0.01; }
        .bar-pill.shown { opacity: 1; }
        .bar-pill.thinking { border-color: #FF450F; }
        .bar-field entry { background: none; color: #F4F4F4; border: none; box-shadow: none; outline: none; padding: 0; min-height: 26px; caret-color: #F4F4F4; }
        .bar-field entry > text > selection { background-color: rgba(255, 255, 255, 0.25); color: #F4F4F4; }
        .bar-field entry > text > placeholder { color: #A3A3A3; opacity: 1; }
        .bar-row { min-height: 26px; }
        .bar-heading { font-weight: 600; margin-top: 4px; }
        .bar-name { font-weight: 600; }
        .bar-good { color: #81C784; }
        .bar-seconds { color: #A3A3A3; font-size: 12px; }
        .bar-step { color: #A3A3A3; font-size: 13px; }
        .bar-note { color: #FF8866; font-size: 13px; margin-bottom: 4px; }
        .bar-dot { background-color: #FF450F; border-radius: 999px; min-width: 9px; min-height: 9px; }
        .bar-pill spinner { color: #F4F4F4; min-width: 16px; min-height: 16px; }
        .bar-pill button { box-shadow: none; border: none; outline-color: #F4F4F4; }
        button.bar-choice { background: rgba(255, 255, 255, 0.1); color: #F4F4F4; border-radius: 8px; padding: 0 10px; min-height: 28px; font-weight: 400; }
        button.bar-choice:hover, button.bar-choice:focus-visible { background: rgba(255, 255, 255, 0.2); }
        .bar-number { color: #A3A3A3; font-feature-settings: "tnum"; }
        button.bar-stop { background: #F4F4F4; border-radius: 999px; padding: 0; min-width: 26px; min-height: 26px; }
        .bar-square { background-color: #111111; border-radius: 2px; min-width: 9px; min-height: 9px; }
        """

    /// How wide it is, in points.
    static let width: Int32 = 380

    let widget = Gtk.box(vertical: true, spacing: 8, classes: ["bar-pill"])
    private let model: TalkModel
    private let heading = Gtk.label("Which one?", classes: ["bar-heading"])
    private let choices = Gtk.box(vertical: true, spacing: 8)
    private let field = Gtk.box(vertical: false, spacing: 10, classes: ["bar-field", "bar-row"])
    private let entry: Widget
    private let status = Gtk.box(vertical: false, spacing: 10, classes: ["bar-row"])
    private let spinner: Widget
    private let microphone = unsafe Widget(gtk_image_new_from_icon_name("audio-input-microphone-symbolic")!)
    private let dot = Gtk.box(vertical: false, classes: ["bar-dot"])
    private let check = Gtk.label("✓", classes: ["bar-good"])
    private let line = Gtk.label("")
    private let seconds = Gtk.label("", classes: ["bar-seconds"])
    private let stop: Widget
    private let steps = Gtk.box(vertical: true, spacing: 8)
    private let note = Gtk.label("", classes: ["bar-note"], wrap: true)
    private var phase: TalkModel.Phase?
    /// Whether the microphone can hear yet, as shown.
    private var sound = TalkSound.expected
    private var tooEarly: TalkSound.Source?
    private var showsKeys = false
    /// Whether what is typed goes in the field. While the bar isn't the one to have the user's keys, what
    /// arrives may be an agent's.
    var takesKeys = true {
        didSet { if takesKeys != oldValue { unsafe gtk_editable_set_editable(entry.opaque, takesKeys ? 1 : 0) } }
    }
    private var shownSteps: [String] = []
    /// Whether the user speaks to the bar.
    var canListen = false
    /// Whether what was asked waits for the user to let go of the keys.
    var awaitsKeys = false
    /// Runs when the user presses the stop button.
    var onStop: () -> Void = {}
    /// Whether requests are only told, and nothing is done.
    var isDryRun = false

    init(_ model: TalkModel) {
        self.model = model
        entry = unsafe Widget(gtk_entry_new()!)
        spinner = unsafe Widget(gtk_spinner_new()!)
        stop = unsafe Widget(gtk_button_new()!)
        build()
        connect()
    }

    private func build() {
        unsafe gtk_widget_set_size_request(widget.pointer, Self.width, -1)
        let mark = unsafe Widget(gtk_image_new_from_icon_name("\(HarnessProduct.linuxIconName)-symbolic")!)
        unsafe gtk_image_set_pixel_size(mark.opaque, 18)
        unsafe gtk_widget_set_hexpand(entry.pointer, 1)
        unsafe gtk_entry_set_has_frame(entry.cast(), 0)
        unsafe gtk_editable_set_width_chars(entry.opaque, 1)
        unsafe gtk_editable_set_max_width_chars(entry.opaque, 1)
        Gtk.append(field, mark, entry)
        for part in [spinner, microphone, dot, check, seconds, stop] { unsafe gtk_widget_set_valign(part.pointer, GTK_ALIGN_CENTER) }
        let square = Gtk.box(vertical: false, classes: ["bar-square"])
        unsafe gtk_widget_set_halign(square.pointer, GTK_ALIGN_CENTER)
        unsafe gtk_widget_set_valign(square.pointer, GTK_ALIGN_CENTER)
        unsafe gtk_button_set_child(stop.cast(), square.pointer)
        unsafe gtk_widget_set_tooltip_text(stop.pointer, "Stop")
        Gtk.style(stop, ["bar-stop"])
        Self.keepNarrow(line)
        Self.keepNarrow(note)
        Gtk.append(status, spinner, microphone, dot, check, line, seconds, stop)
        Gtk.append(widget, heading, choices, field, status, steps, note)
    }

    /// Lets a label have the room there is without making the bar wider.
    private static func keepNarrow(_ label: Widget) {
        unsafe gtk_label_set_width_chars(label.opaque, 1)
        unsafe gtk_label_set_max_width_chars(label.opaque, 1)
        unsafe gtk_widget_set_hexpand(label.pointer, 1)
    }

    private func connect() {
        unsafe Gtk.connect(entry.raw, "changed") { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.typed != self.model.text else { return }
                self.model.text = self.typed
            }
        }
        unsafe Gtk.connect(entry.raw, "activate") { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.takesKeys else { return }
                self.model.text = self.typed
                self.model.submit()
            }
        }
        unsafe Gtk.connect(stop.raw, "clicked") { [weak self] in
            MainActor.assumeIsolated {
                self?.onStop()
                self?.model.stop()
            }
        }
    }

    private var typed: String {
        guard let text = unsafe gtk_editable_get_text(entry.opaque) else { return "" }
        return unsafe String(cString: text)
    }

    /// Puts the cursor in the field.
    func focus() { unsafe gtk_widget_grab_focus(entry.pointer) }

    /// Shows what the model says, and says whether it does something else than before.
    @discardableResult
    func render(_ model: TalkModel) -> Bool {
        if typed != model.text {
            unsafe gtk_editable_set_text(entry.opaque, model.text)
            unsafe gtk_editable_set_position(entry.opaque, -1)
        }
        unsafe gtk_entry_set_placeholder_text(entry.cast(), prompt)
        let lines = Array(model.steps.suffix(4))
        if lines != shownSteps {
            shownSteps = lines
            Gtk.empty(steps)
            for text in lines {
                let label = Gtk.label(text, classes: ["bar-step"])
                Self.keepNarrow(label)
                unsafe gtk_label_set_ellipsize(label.opaque, PANGO_ELLIPSIZE_MIDDLE)
                Gtk.append(steps, label)
            }
            showSteps()
        }
        let isNew = phase != model.phase
        guard isNew || sound != model.sound || tooEarly != model.tooEarly || showsKeys != awaitsKeys else { return false }
        (phase, sound, tooEarly, showsKeys) = (model.phase, model.sound, model.tooEarly, awaitsKeys)
        show(model.phase)
        return isNew
    }

    /// Whether the phase is one that shows what was done so far.
    private var hasSteps = false

    private func showSteps() { unsafe gtk_widget_set_visible(steps.pointer, hasSteps && !shownSteps.isEmpty ? 1 : 0) }

    private var prompt: String {
        if case .choosing = model.phase {
            if model.sound != .expected { return model.sound.prompt }
            return canListen ? "Say or type which one" : "Type which one"
        }
        return model.appName.map { "Ask \(HarnessProduct.displayName), in \($0)" } ?? "Ask \(HarnessProduct.displayName)"
    }

    /// Whether the microphone still has to be turned on.
    private var isAwaited: Bool { if case .awaited = sound { true } else { false } }

    /// The parts of the bar.
    private enum Part: CaseIterable { case choices, field, status, spinner, microphone, dot, check, seconds, stop, steps, note }

    private func show(_ phase: TalkModel.Phase) {
        var parts: Set<Part> = [.field]
        var (isWrapped, isHeard) = (false, false)
        unsafe gtk_widget_remove_css_class(widget.pointer, "thinking")
        unsafe gtk_widget_remove_css_class(line.pointer, "bar-name")
        switch phase {
        case .waiting: break
        case .listening(let heard):
            parts = [.status, isAwaited ? .spinner : .microphone, .steps]
            isHeard = true
            set(line, heard.isEmpty ? sound.prompt : heard)
        case .choosing(let apps):
            parts = [.choices, .field]
            list(apps)
            if let tooEarly {
                parts.insert(.note)
                set(note, SpeechTexts.tooEarly(tooEarly))
            }
        case .working(let lines):
            parts = [.status, .spinner, .stop]
            set(line, lines.joined(separator: ", "))
        case .thinking(let name):
            parts = [.status, .dot, .stop, .steps]
            set(line, name)
            Gtk.style(line, ["bar-name"])
            Gtk.style(widget, ["thinking"])
        case .answered(let said):
            parts = [.status, .check]
            isWrapped = true
            set(line, said.isEmpty ? "Done" : said)
        case .done(let lines, let took):
            parts = [.status, .check, .seconds]
            set(line, lines.joined(separator: ", "))
            set(seconds, isDryRun ? "Dry run, nothing done" : String(format: "%.1f s", took))
        case .failed(let why):
            parts = [.field, .note]
            set(note, tooEarly.map(SpeechTexts.tooEarly) ?? why)
        case .unknown:
            parts = [.field, .note]
            set(note, "\(HarnessProduct.displayName) doesn't know that one. It knows ones like \(SpokenRequest.examples.prefix(4).joined(separator: ", ")).")
        }
        if awaitsKeys, !parts.contains(.field), !parts.contains(.check) {
            parts.insert(.note)
            set(note, SpeechTexts.letGo)
        }
        unsafe gtk_label_set_wrap(line.opaque, isWrapped ? 1 : 0)
        unsafe gtk_label_set_ellipsize(line.opaque, isWrapped ? PANGO_ELLIPSIZE_NONE : isHeard ? PANGO_ELLIPSIZE_START : PANGO_ELLIPSIZE_MIDDLE)
        let widgets: [(Widget, Part)] = [
            (heading, .choices), (choices, .choices), (field, .field), (status, .status), (spinner, .spinner), (microphone, .microphone), (dot, .dot), (check, .check), (seconds, .seconds),
            (stop, .stop), (note, .note),
        ]
        for (each, part) in widgets { unsafe gtk_widget_set_visible(each.pointer, parts.contains(part) ? 1 : 0) }
        hasSteps = parts.contains(.steps)
        showSteps()
        if parts.contains(.spinner) { unsafe gtk_spinner_start(spinner.opaque) } else { unsafe gtk_spinner_stop(spinner.opaque) }
        if parts.contains(.field) { unsafe gtk_widget_grab_focus(entry.pointer) }
    }

    private func set(_ label: Widget, _ text: String) { unsafe gtk_label_set_text(label.opaque, text) }

    /// Lists the apps a request may mean, each to be pressed.
    private func list(_ apps: [KnownApp]) {
        Gtk.empty(choices)
        for (index, app) in apps.enumerated() {
            let row = Gtk.box(vertical: false, spacing: 10)
            let name = Gtk.label(app.name, ellipsize: true)
            Self.keepNarrow(name)
            Gtk.append(row, Gtk.label("\(index + 1)", classes: ["bar-number"]), name)
            let button = unsafe Widget(gtk_button_new()!)
            unsafe gtk_button_set_child(button.cast(), row.pointer)
            Gtk.style(button, ["bar-choice"])
            unsafe Gtk.connect(button.raw, "clicked") { [weak self] in MainActor.assumeIsolated { self?.model.choose(app) } }
            Gtk.append(choices, button)
        }
    }
}
