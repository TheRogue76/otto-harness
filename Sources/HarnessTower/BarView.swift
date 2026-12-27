import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// The bar's window, which is as large as what is in it: the pill, a longer answer under it, or both.
@MainActor
final class BarView {
    private static let css = "window.bar { background: none; box-shadow: none; } .bar-inside { opacity: 0.01; } .bar-inside.shown { opacity: 1; }"

    var onEscape: () -> Void = {}
    var onActive: () -> Void = {}
    var onHidden: () -> Void = {}
    /// Is called after each click.
    var onClick: () -> Void = {}

    let pill: BarPill
    let card: AnswerCard
    private let inside = Gtk.box(vertical: true, spacing: 8, classes: ["bar-inside"])
    private let window: Widget

    /// `closeCard` is called when the user wants a longer answer gone.
    init(app: UnsafeMutablePointer<GtkApplication>, model: TalkModel, closeCard: @escaping () -> Void) {
        Gtk.useOwnIcons()
        Gtk.addStyle(Self.css + BarPill.css + AnswerCard.css)
        pill = BarPill(model)
        card = AnswerCard(close: closeCard)
        Gtk.append(inside, pill.widget, card.widget)
        window = unsafe Widget(gtk_application_window_new(app)!)
        unsafe gtk_window_set_title(window.cast(), TowerBarMethod.title)
        unsafe gtk_window_set_decorated(window.cast(), 0)
        unsafe gtk_window_set_resizable(window.cast(), 0)
        unsafe gtk_window_set_hide_on_close(window.cast(), 1)
        unsafe gtk_widget_remove_css_class(window.pointer, "background")
        Gtk.style(window, ["bar"])
        unsafe gtk_window_set_child(window.cast(), inside.pointer)
        unsafe Gtk.onChange(of: "is-active", on: window.raw) { [weak self] in MainActor.assumeIsolated { self?.onActive() } }
        unsafe Gtk.connect(window.raw, "unmap") { [weak self] in MainActor.assumeIsolated { self?.onHidden() } }
        Gtk.onEscape(in: window, anyModifiers: true) { [weak self] in MainActor.assumeIsolated { self?.onEscape() } }
        Gtk.onLetGo(in: window) { [weak self] in MainActor.assumeIsolated { self?.onClick() } }
    }

    /// Whether a key such as Control is held; nil while the bar hasn't the keyboard, and can't tell.
    var isModifierHeld: Bool? { isActive ? Gtk.isModifierHeld : nil }

    /// Whether the bar has the keyboard.
    var isActive: Bool { unsafe gtk_window_is_active(window.cast()) != 0 }

    /// Brings the window up, all but clear until `reveal`, ready for typing unless it `isAside`.
    func show(isAside: Bool) {
        if unsafe gtk_widget_get_visible(window.pointer) == 0 {
            Gtk.mark(inside, "shown", false)
            unsafe gtk_widget_set_visible(window.pointer, 1)
        }
        if !isAside { pill.focus() }
    }

    /// Lets the bar be seen, now that it is in place.
    func reveal() { Gtk.style(inside, ["shown"]) }

    /// Shows a longer answer or none, with the pill unless that `isAlone`, and how to ask more.
    func show(_ answer: LongAnswer?, isAlone: Bool, hint: String) {
        Gtk.show(pill.widget, !isAlone)
        card.render(answer, hint: hint, room: screenHeight - Self.others)
    }

    /// How much of a screen's height the rest of the bar and its card take at most, with some room to spare.
    private static let others: Int32 = 360

    /// The height of the screen the bar is on, or of the lowest one while that isn't known.
    private var screenHeight: Int32 {
        guard let display = unsafe gdk_display_get_default() else { return 0 }
        if let surface = unsafe gtk_native_get_surface(window.opaque), let monitor = unsafe gdk_display_get_monitor_at_surface(display, surface) { return unsafe Self.height(of: monitor) }
        guard let monitors = unsafe gdk_display_get_monitors(display) else { return 0 }
        return (0..<(unsafe g_list_model_get_n_items(monitors))).compactMap { index -> Int32? in
            guard let monitor = unsafe g_list_model_get_item(monitors, index) else { return nil }
            defer { unsafe g_object_unref(monitor) }
            return unsafe Self.height(of: OpaquePointer(monitor))
        }.min() ?? 0
    }

    private static func height(of monitor: OpaquePointer) -> Int32 {
        var place = GdkRectangle()
        unsafe gdk_monitor_get_geometry(monitor, &place)
        return place.height
    }

    /// Takes the window away; `onHidden` follows.
    func hide() { unsafe gtk_widget_set_visible(window.pointer, 0) }
}
