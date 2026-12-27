import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// A longer answer under the talk bar, as on the Mac: what sums it up, its points, and a button to copy it.
/// It stays until the user closes it.
@MainActor
final class AnswerCard {
    nonisolated static let css = """
        .answer-card { background-color: #111111; color: #F4F4F4; border: 1px solid rgba(255, 255, 255, 0.2); border-radius: 21px; padding: 15px; font-size: 14px; }
        .answer-headline { font-size: 15px; font-weight: 600; }
        .answer-number { color: #A3A3A3; font-feature-settings: "tnum"; }
        .answer-hint { color: #A3A3A3; font-size: 12px; }
        .answer-line { background-color: rgba(255, 255, 255, 0.12); min-height: 1px; }
        .answer-card button { background: none; color: #F4F4F4; box-shadow: none; border: 1px solid rgba(255, 255, 255, 0.16); border-radius: 7px; padding: 0 12px; min-height: 28px; font-size: 13px; font-weight: 400; }
        .answer-card button.answer-close { border-radius: 999px; padding: 0; min-width: 28px; }
        .answer-card button:hover { background: rgba(255, 255, 255, 0.1); }
        .answer-card button:active { background: rgba(255, 255, 255, 0.18); }
        .answer-card button:focus-visible, .answer-card scrolledwindow:focus-visible { outline: 2px solid #F4F4F4; outline-offset: 1px; }
        .answer-card scrollbar { background: none; border: none; }
        .answer-card scrollbar slider { background-color: rgba(255, 255, 255, 0.4); }
        """

    let widget = Gtk.box(vertical: true, spacing: 12, classes: ["answer-card"])
    /// Is called when the user has clicked something on the card and is done with it.
    var onPress: () -> Void = {}
    private let headline = Gtk.label("", classes: ["answer-headline"], wrap: true)
    private let points: Widget
    private let scroll: Widget
    private let hint = Gtk.label("", classes: ["answer-hint"], ellipsize: true)
    private let copyIcon = unsafe Widget(gtk_image_new_from_icon_name("edit-copy-symbolic")!)
    private let copyText = Gtk.label("Copy")
    private let copy: Widget
    private let close: Widget
    private var shown: LongAnswer?

    init(close: @escaping () -> Void) {
        points = unsafe Widget(gtk_box_new(GTK_ORIENTATION_VERTICAL, 6)!)
        scroll = Gtk.scrolled(points)
        copy = unsafe Widget(gtk_button_new()!)
        var closes: () -> Void = {}
        self.close = Gtk.iconButton("window-close-symbolic", tooltip: "Close", classes: ["answer-close"]) { closes() }
        closes = { [weak self] in
            close()
            MainActor.assumeIsolated { self?.onPress() }
        }
        build()
    }

    private func build() {
        unsafe gtk_widget_set_size_request(widget.pointer, BarPill.width, -1)
        BarPill.keepNarrow(headline)
        BarPill.keepNarrow(hint)
        Gtk.name(widget, "Answer")
        Gtk.name(scroll, "Points")
        Gtk.name(close, "Close")
        unsafe gtk_widget_set_focusable(scroll.pointer, 1)
        unsafe gtk_scrolled_window_set_overlay_scrolling(scroll.opaque, 0)
        for (key, way) in [("Down|KP_Down", 1.0), ("Up|KP_Up", -1)] {
            Gtk.onKey(key, in: scroll) { [weak self] in MainActor.assumeIsolated { self?.move(by: way * 40) } }
        }
        unsafe gtk_widget_set_valign(close.pointer, GTK_ALIGN_START)
        let inside = Gtk.box(vertical: false, spacing: 6)
        Gtk.append(inside, copyIcon, copyText)
        unsafe gtk_button_set_child(copy.cast(), inside.pointer)
        unsafe Gtk.connect(copy.raw, "clicked") { [weak self] in MainActor.assumeIsolated { self?.copyAll() } }
        let (top, bottom) = (Gtk.box(vertical: false, spacing: 12), Gtk.box(vertical: false, spacing: 12))
        Gtk.append(top, headline, close)
        Gtk.append(bottom, hint, copy)
        Gtk.append(widget, top, scroll, Gtk.box(vertical: false, classes: ["answer-line"]), bottom)
        Gtk.show(widget, false)
    }

    /// Shows an answer, or nothing, with how to ask more, on a screen that leaves the points `room`.
    func render(_ card: LongAnswer?, hint text: String, room: Int32) {
        Gtk.show(widget, card != nil)
        Gtk.set(hint, text)
        guard let card else { return shown = nil }
        guard card != shown else { return }
        shown = card
        unsafe gtk_scrolled_window_set_max_content_height(scroll.opaque, max(room, 60))
        unsafe gtk_label_set_markup(headline.opaque, AnswerMarkup.pango(card.headline))
        Gtk.show(headline, true)
        Gtk.empty(points)
        for (index, point) in card.points.enumerated() {
            let row = Gtk.box(vertical: false, spacing: 10)
            let number = Gtk.label("\(index + 1)", classes: ["answer-number"])
            unsafe gtk_label_set_width_chars(number.opaque, 2)
            unsafe gtk_widget_set_valign(number.pointer, GTK_ALIGN_START)
            let words = Gtk.label("", wrap: true)
            unsafe gtk_label_set_wrap_mode(words.opaque, PANGO_WRAP_WORD_CHAR)
            BarPill.keepNarrow(words)
            unsafe gtk_label_set_markup(words.opaque, AnswerMarkup.pango(point))
            Gtk.append(row, number, words)
            Gtk.append(points, row)
        }
        Gtk.show(scroll, !card.points.isEmpty)
        unsafe gtk_adjustment_set_value(gtk_scrolled_window_get_vadjustment(scroll.opaque), 0)
        say("Copy", "edit-copy-symbolic")
        unsafe gtk_accessible_announce(widget.opaque, card.text, GTK_ACCESSIBLE_ANNOUNCEMENT_PRIORITY_MEDIUM)
    }

    private func move(by distance: Double) {
        guard let place = unsafe gtk_scrolled_window_get_vadjustment(scroll.opaque) else { return }
        unsafe gtk_adjustment_set_value(place, gtk_adjustment_get_value(place) + distance)
    }

    private func say(_ text: String, _ icon: String) {
        Gtk.set(copyText, text)
        unsafe gtk_image_set_from_icon_name(copyIcon.opaque, icon)
        Gtk.name(copy, text)
    }

    private func copyAll() {
        guard let shown else { return }
        unsafe gdk_clipboard_set_text(gtk_widget_get_clipboard(widget.pointer), shown.text)
        say("Copied", "object-select-symbolic")
        onPress()
    }
}
