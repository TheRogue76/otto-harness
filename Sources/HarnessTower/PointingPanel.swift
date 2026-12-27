import CGtk
import Foundation
import HarnessProtocol

/// The ring round something the user is shown and the note beside it, as on the Mac, in a window that is
/// clear but for them. Clicks pass through it. The helper has it laid out, sized and put in place while it
/// is clear, then shown; it goes by itself once its time is up.
final class PointingPanel {
    static let css = """
        window.pointing { background: none; box-shadow: none; }
        .pointing-content { opacity: 0.01; }
        .pointing-content.shown { opacity: 1; }
        .pointing-ring { border: 3px solid #FF450F; border-radius: 9px; box-shadow: 0 0 12px rgba(255, 69, 15, 0.6); }
        .pointing-note { background-color: #D93100; color: white; font-size: 14px; font-weight: 600; padding: 8px 12px; border-radius: 10px; }
        """

    /// The widest a note is, in points, and the most lines it has.
    private static let widest: Int32 = 324, mostLines: Int32 = 12

    private let client: TowerClient
    private let window: Widget
    private let content = unsafe Widget(gtk_overlay_new()!)
    private let base = Gtk.box(vertical: false)
    private let stage = unsafe Widget(gtk_fixed_new()!)
    private let ring = Gtk.box(vertical: false, classes: ["pointing-ring"])
    private let note = Gtk.label("", classes: ["pointing-note"], wrap: true, xalign: 0.5)
    private var current = 0
    /// The ring that has been shown, whose time runs.
    private var started = 0
    /// The step to tell the helper of once it has been painted.
    private var unpainted: TowerMarkMethod.Pointing?

    init(app: UnsafeMutablePointer<GtkApplication>, client: TowerClient) {
        self.client = client
        window = unsafe Widget(gtk_application_window_new(app)!)
        unsafe gtk_window_set_title(window.cast(), TowerMarkMethod.pointingTitle)
        unsafe gtk_window_set_decorated(window.cast(), 0)
        unsafe gtk_window_set_resizable(window.cast(), 0)
        unsafe gtk_window_set_hide_on_close(window.cast(), 1)
        unsafe gtk_widget_set_can_focus(window.pointer, 0)
        unsafe gtk_widget_remove_css_class(window.pointer, "background")
        Gtk.style(window, ["pointing"])
        Gtk.style(content, ["pointing-content"])
        unsafe gtk_label_set_justify(note.opaque, GTK_JUSTIFY_CENTER)
        unsafe gtk_label_set_wrap_mode(note.opaque, PANGO_WRAP_WORD_CHAR)
        unsafe gtk_label_set_ellipsize(note.opaque, PANGO_ELLIPSIZE_END)
        unsafe gtk_label_set_lines(note.opaque, Self.mostLines)
        unsafe gtk_fixed_put(stage.cast(), ring.pointer, 0, 0)
        unsafe gtk_fixed_put(stage.cast(), note.pointer, 0, 0)
        unsafe gtk_overlay_set_child(content.opaque, base.pointer)
        unsafe gtk_overlay_add_overlay(content.opaque, stage.pointer)
        unsafe gtk_window_set_child(window.cast(), content.pointer)
        unsafe Gtk.connect(window.raw, "map") { [weak self] in self?.passClicksThrough() }
        unsafe Gtk.onChange(of: "is-active", on: window.raw) { [weak self] in self?.leaveOnceFocused() }
        unsafe Gtk.connect(window.raw, "realize") { [weak self] in self?.watchFrames() }
    }

    /// Does one step the helper asks for; those about an older ring than the last one count for nothing.
    func take(_ step: TowerMarkMethod.Pointing) {
        guard step.stage == .lay ? step.id > current : step.id == current else { return }
        switch step.stage {
        case .lay: lay(step)
        case .size: step.window.map(resize)
        case .show: show(step)
        case .clear:
            unsafe gtk_widget_remove_css_class(content.pointer, "shown")
            tellOncePainted(step)
        case .end: hide()
        }
    }

    private func lay(_ step: TowerMarkMethod.Pointing) {
        current = step.id
        started = 0
        unpainted = nil
        unsafe gtk_widget_remove_css_class(content.pointer, "shown")
        unsafe gtk_label_set_text(note.opaque, step.note)
        unsafe gtk_widget_set_visible(note.pointer, step.note.isEmpty ? 0 : 1)
        let size = step.note.isEmpty ? nil : measured()
        resize(size ?? Size(width: 32, height: 32))
        unsafe gtk_widget_set_visible(window.pointer, 1)
        client.pointed(step.id, .lay, note: size)
    }

    /// How large the note is: as wide as in one line, up to `widest`.
    private func measured() -> Size {
        unsafe gtk_widget_set_size_request(note.pointer, -1, -1)
        var width: Int32 = 0, height: Int32 = 0
        unsafe gtk_widget_measure(note.pointer, GTK_ORIENTATION_HORIZONTAL, -1, nil, &width, nil, nil)
        width = min(width, Self.widest)
        unsafe gtk_widget_measure(note.pointer, GTK_ORIENTATION_VERTICAL, width, nil, &height, nil, nil)
        return Size(width: Double(width), height: Double(height))
    }

    private func resize(_ size: Size) {
        unsafe gtk_widget_set_size_request(base.pointer, Int32(size.width.rounded()), Int32(size.height.rounded()))
        passClicksThrough()
    }

    private func show(_ step: TowerMarkMethod.Pointing) {
        put(ring, at: step.ring)
        put(note, at: step.label)
        Gtk.style(content, ["shown"])
        passClicksThrough()
        tellOncePainted(step)
        guard started != step.id else { return }
        started = step.id
        Gtk.after(UInt32(step.seconds * 1000)) { [weak self] in
            if self?.started == step.id { self?.leave() }
        }
    }

    private func put(_ part: Widget, at frame: Rect?) {
        guard let frame else { return }
        unsafe gtk_widget_set_size_request(part.pointer, Int32(frame.width.rounded()), Int32(frame.height.rounded()))
        unsafe gtk_fixed_move(stage.cast(), part.pointer, frame.x, frame.y)
    }

    /// Goes once the desktop hands it the focus, as it does when the window in front was minimized or closed.
    private func leaveOnceFocused() {
        if started != 0, unsafe gtk_window_is_active(window.cast()) != 0 { leave() }
    }

    /// Goes by itself, and tells the helper so.
    private func leave() {
        client.pointed(started, .end)
        hide()
    }

    private func hide() {
        started = 0
        unpainted = nil
        unsafe gtk_widget_set_visible(window.pointer, 0)
        unsafe gtk_widget_remove_css_class(content.pointer, "shown")
    }

    private func passClicksThrough() {
        Gtk.passClicksThrough(window)
        unsafe gtk_widget_queue_draw(window.pointer)
    }

    /// Tells the helper that a step is done once the window has been drawn with it.
    private func tellOncePainted(_ step: TowerMarkMethod.Pointing) {
        unpainted = step
        unsafe gtk_widget_queue_draw(window.pointer)
    }

    private func watchFrames() {
        guard let clock = unsafe gtk_widget_get_frame_clock(window.pointer) else { return }
        unsafe Gtk.connect(UnsafeMutableRawPointer(clock), "after-paint") { [weak self] in
            guard let self, let step = unpainted else { return }
            unpainted = nil
            client.pointed(step.id, step.stage)
        }
    }
}
