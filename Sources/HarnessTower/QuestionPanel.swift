import CGtk
import Foundation
import HarnessProtocol

/// The question the user is asked before a step, as on the Mac: who wants to do it, what it is, the text
/// about to be typed, and the two answers. Only a click answers: nothing in it can have the keyboard, and
/// clicks count for nothing until it has been seen for a moment.
final class QuestionPanel {
    static let css = """
        window.question { background: none; box-shadow: none; }
        .question-card { background-color: #111111; color: #F4F4F4; border: 1px solid #FF450F; border-radius: 16px; padding: 16px; opacity: 0.01; }
        .question-card.shown { opacity: 1; }
        .question-asker { color: #A3A3A3; font-size: 12px; }
        .question-text { font-size: 16px; font-weight: 600; }
        .question-detail { color: #C9C9C9; font-size: 13px; }
        .question-answer { border-radius: 10px; min-height: 34px; font-size: 14px; font-weight: 600; }
        .question-no { background-color: rgba(255, 255, 255, 0.1); }
        .question-no:hover { background-color: rgba(255, 255, 255, 0.2); }
        .question-yes { background-color: #F4F4F4; color: #111111; }
        .question-yes:hover { background-color: #FFFFFF; }
        """

    /// How wide the card is, in points.
    private static let width: Int32 = 380

    private let client: TowerClient
    private let window: Widget
    private let card = Gtk.box(vertical: true, spacing: 10, classes: ["question-card"])
    private let asker = Gtk.label("", classes: ["question-asker"], ellipsize: true)
    private let question = Gtk.label("", classes: ["question-text"], wrap: true)
    private let detail = Gtk.label("", classes: ["question-detail"], wrap: true)
    private var current = 0
    private var shownSince: ContinuousClock.Instant?

    init(app: UnsafeMutablePointer<GtkApplication>, client: TowerClient) {
        self.client = client
        window = unsafe Widget(gtk_application_window_new(app)!)
        unsafe gtk_window_set_title(window.cast(), TowerAnswerMethod.title)
        unsafe gtk_window_set_decorated(window.cast(), 0)
        unsafe gtk_window_set_resizable(window.cast(), 0)
        unsafe gtk_window_set_hide_on_close(window.cast(), 1)
        unsafe gtk_widget_set_can_focus(window.pointer, 0)
        unsafe gtk_widget_remove_css_class(window.pointer, "background")
        Gtk.style(window, ["question"])
        unsafe gtk_widget_set_size_request(card.pointer, Self.width, -1)
        for label in [asker, question, detail] {
            unsafe gtk_label_set_width_chars(label.opaque, 1)
            unsafe gtk_label_set_max_width_chars(label.opaque, 1)
            unsafe gtk_widget_set_hexpand(label.pointer, 1)
            unsafe gtk_label_set_selectable(label.opaque, 0)
        }
        for label in [question, detail] {
            unsafe gtk_label_set_wrap_mode(label.opaque, PANGO_WRAP_WORD_CHAR)
            unsafe gtk_label_set_ellipsize(label.opaque, PANGO_ELLIPSIZE_END)
        }
        unsafe gtk_label_set_lines(question.opaque, 6)
        unsafe gtk_label_set_lines(detail.opaque, 5)
        let answers = Gtk.box(vertical: false, spacing: 8)
        unsafe gtk_box_set_homogeneous(answers.cast(), 1)
        Gtk.append(answers, answer("Don't", isYes: false), answer("Go ahead", isYes: true))
        Gtk.append(card, asker, question, detail, answers)
        unsafe gtk_window_set_child(window.cast(), card.pointer)
        unsafe Gtk.connect(window.raw, "map") { [weak self] in self?.takeClicksOnCard() }
        unsafe Gtk.connect(window.raw, "unmap") { [weak self] in self?.wentAway() }
    }

    /// An answer to click, which is no button to GTK, so no key can press it.
    private func answer(_ text: String, isYes: Bool) -> Widget {
        let made = Gtk.box(vertical: false, classes: ["question-answer", isYes ? "question-yes" : "question-no"])
        let label = Gtk.label(text, xalign: 0.5)
        unsafe gtk_widget_set_hexpand(label.pointer, 1)
        Gtk.append(made, label)
        let click = unsafe gtk_gesture_click_new()!
        unsafe gtk_widget_add_controller(made.pointer, click)
        unsafe Gtk.onRelease(of: UnsafeMutableRawPointer(click), in: made) { [weak self] in self?.say(isYes) }
        return made
    }

    /// Does what the helper says about a question: lays it out, still clear, shows it once it is in place,
    /// or takes it away.
    func take(_ ask: TowerMarkMethod.Ask) {
        guard let text = ask.question else {
            if ask.id == current { hide() }
            return
        }
        if ask.id != current { lay(ask, text) }
        let space = Int32(ask.space.rounded())
        if unsafe gtk_widget_get_margin_top(card.pointer) != space {
            unsafe gtk_widget_set_margin_top(card.pointer, space)
            Gtk.after(50) { [weak self] in self?.takeClicksOnCard() }
        }
        guard ask.placed, shownSince == nil else { return }
        Gtk.style(card, ["shown"])
        shownSince = .now
        takeClicksOnCard()
    }

    private func lay(_ ask: TowerMarkMethod.Ask, _ text: String) {
        current = ask.id
        shownSince = nil
        unsafe gtk_widget_remove_css_class(card.pointer, "shown")
        unsafe gtk_label_set_text(asker.opaque, ask.asker)
        unsafe gtk_label_set_text(question.opaque, text)
        unsafe gtk_label_set_text(detail.opaque, ask.detail.map { "“\($0)”" } ?? "")
        unsafe gtk_widget_set_visible(detail.pointer, ask.detail == nil ? 0 : 1)
        unsafe gtk_widget_set_visible(window.pointer, 1)
    }

    private func hide() {
        current = 0
        shownSince = nil
        unsafe gtk_widget_set_visible(window.pointer, 0)
    }

    /// Lets clicks beside the card through to the windows below.
    private func takeClicksOnCard() {
        guard let surface = unsafe gtk_native_get_surface(window.opaque) else { return }
        let top = unsafe gtk_widget_get_margin_top(card.pointer)
        var area = unsafe cairo_rectangle_int_t(x: 0, y: top, width: gtk_widget_get_width(window.pointer), height: gtk_widget_get_height(window.pointer) - top)
        guard area.width > 0, area.height > 0, let region = unsafe cairo_region_create_rectangle(&area) else { return }
        unsafe gdk_surface_set_input_region(surface, region)
        unsafe gdk_surface_queue_render(surface)
        unsafe cairo_region_destroy(region)
    }

    private func say(_ isYes: Bool) {
        guard current != 0, let shownSince, .now - shownSince > .milliseconds(TowerAnswerMethod.deaf) else { return }
        client.answer(current, isYes: isYes)
    }

    /// Takes a window that was closed some other way as a no.
    private func wentAway() {
        guard current != 0 else { return }
        client.answer(current, isYes: false)
        current = 0
        shownSince = nil
    }
}
