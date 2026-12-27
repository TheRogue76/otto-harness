import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// The bar's window, which is as large as the pill in it.
@MainActor
final class BarView {
    private static let css = "window.bar { background: none; box-shadow: none; }"

    var onEscape: () -> Void = {}
    var onActive: () -> Void = {}
    var onHidden: () -> Void = {}

    let pill: BarPill
    private let window: Widget

    init(app: UnsafeMutablePointer<GtkApplication>, model: TalkModel) {
        Gtk.useOwnIcons()
        Gtk.addStyle(Self.css + BarPill.css)
        pill = BarPill(model)
        window = unsafe Widget(gtk_application_window_new(app)!)
        unsafe gtk_window_set_title(window.cast(), TowerBarMethod.title)
        unsafe gtk_window_set_decorated(window.cast(), 0)
        unsafe gtk_window_set_resizable(window.cast(), 0)
        unsafe gtk_window_set_hide_on_close(window.cast(), 1)
        unsafe gtk_widget_remove_css_class(window.pointer, "background")
        Gtk.style(window, ["bar"])
        unsafe gtk_window_set_child(window.cast(), pill.widget.pointer)
        unsafe Gtk.onChange(of: "is-active", on: window.raw) { [weak self] in MainActor.assumeIsolated { self?.onActive() } }
        unsafe Gtk.connect(window.raw, "unmap") { [weak self] in MainActor.assumeIsolated { self?.onHidden() } }
        Gtk.onEscape(in: window, anyModifiers: true) { [weak self] in MainActor.assumeIsolated { self?.onEscape() } }
    }

    /// Whether a key such as Control is held; nil while the bar hasn't the keyboard, and can't tell.
    var isModifierHeld: Bool? { isActive ? Gtk.isModifierHeld : nil }

    /// Whether the bar has the keyboard.
    var isActive: Bool { unsafe gtk_window_is_active(window.cast()) != 0 }

    /// Brings the window up, all but clear until `reveal`, ready for typing.
    func show() {
        if unsafe gtk_widget_get_visible(window.pointer) == 0 {
            unsafe gtk_widget_remove_css_class(pill.widget.pointer, "shown")
            unsafe gtk_widget_set_visible(window.pointer, 1)
        }
        pill.focus()
    }

    /// Lets the bar be seen, now that it is in place.
    func reveal() { Gtk.style(pill.widget, ["shown"]) }

    /// Takes the window away; `onHidden` follows.
    func hide() { unsafe gtk_widget_set_visible(window.pointer, 0) }
}
