import CGtk
import Foundation
import HarnessProtocol

/// A GTK widget. GTK keeps it alive while it's in a window, so holding one is safe.
@safe struct Widget {
    let pointer: UnsafeMutablePointer<GtkWidget>

    init(_ pointer: UnsafeMutablePointer<GtkWidget>) {
        unsafe self.pointer = pointer
    }

    /// The widget as the C type a GTK function wants.
    func cast<T>() -> UnsafeMutablePointer<T> {
        unsafe UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: T.self)
    }

    var opaque: OpaquePointer { unsafe OpaquePointer(pointer) }
    var raw: UnsafeMutableRawPointer { unsafe UnsafeMutableRawPointer(pointer) }
}

/// A thin layer over GTK 4's C API: building widgets, connecting signals to Swift closures, and
/// running work on GTK's thread.
enum Gtk {
    /// A Swift closure kept alive for as long as GTK holds it.
    final class Handler {
        let run: () -> Void

        init(_ run: @escaping () -> Void) {
            self.run = run
        }
    }

    /// Calls `handler` when `instance` emits `signal`, for signals that pass only the instance
    /// (`clicked`, `activate`).
    static func connect(_ instance: UnsafeMutableRawPointer, _ signal: String, _ handler: @escaping () -> Void) {
        let box = unsafe Unmanaged.passRetained(Handler(handler)).toOpaque()
        let callback: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, data in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<Handler>.fromOpaque(data).takeUnretainedValue().run()
        }
        let release: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<GClosure>?) -> Void = { data, _ in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<Handler>.fromOpaque(data).release()
        }
        unsafe g_signal_connect_data(
            instance, signal, unsafe unsafeBitCast(callback, to: GCallback.self), box, release, GConnectFlags(rawValue: 0)
        )
    }

    /// Calls `handler` when the first mouse button, or a finger, is let go of over `widget`, whose click
    /// gesture `gesture` is, after it was pressed there.
    static func onRelease(of gesture: UnsafeMutableRawPointer, in widget: Widget, _ handler: @escaping () -> Void) {
        let target = unsafe widget.pointer
        let box = unsafe Unmanaged.passRetained(ClickHandler { x, y in
            if unsafe gtk_widget_contains(target, x, y) != 0 { handler() }
        }).toOpaque()
        let callback: @convention(c) (UnsafeMutableRawPointer?, gint, Double, Double, UnsafeMutableRawPointer?) -> Void = { _, _, x, y, data in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<ClickHandler>.fromOpaque(data).takeUnretainedValue().run(x, y)
        }
        let release: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<GClosure>?) -> Void = { data, _ in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<ClickHandler>.fromOpaque(data).release()
        }
        unsafe g_signal_connect_data(
            gesture, "released", unsafe unsafeBitCast(callback, to: GCallback.self), box, release, GConnectFlags(rawValue: 0)
        )
    }

    /// Calls `handler` when a mouse button or a finger comes up anywhere in `widget`, whatever else that does.
    static func onLetGo(in widget: Widget, _ handler: @escaping () -> Void) {
        let box = unsafe Unmanaged.passRetained(Handler(handler)).toOpaque()
        let controller = unsafe gtk_event_controller_legacy_new()!
        unsafe gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE)
        let callback: @convention(c) (UnsafeMutableRawPointer?, OpaquePointer?, UnsafeMutableRawPointer?) -> gboolean = { _, event, data in
            guard let data = unsafe data, let event = unsafe event else { return 0 }
            let kind = unsafe gdk_event_get_event_type(event)
            if kind == GDK_BUTTON_RELEASE || kind == GDK_TOUCH_END { unsafe Unmanaged<Handler>.fromOpaque(data).takeUnretainedValue().run() }
            return 0
        }
        unsafe g_signal_connect_data(UnsafeMutableRawPointer(controller), "event", unsafe unsafeBitCast(callback, to: GCallback.self), box, { data, _ in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<Handler>.fromOpaque(data).release()
        }, GConnectFlags(rawValue: 0))
        unsafe gtk_widget_add_controller(widget.pointer, controller)
    }

    /// What to do with a click, by where it was.
    final class ClickHandler {
        let run: (Double, Double) -> Void

        init(_ run: @escaping (Double, Double) -> Void) {
            self.run = run
        }
    }

    /// Calls `handler` when one of `instance`'s properties changes (`notify::<property>`),
    /// whose handlers get the property's spec before their data.
    static func onChange(of property: String, on instance: UnsafeMutableRawPointer, _ handler: @escaping () -> Void) {
        let box = unsafe Unmanaged.passRetained(Handler(handler)).toOpaque()
        let callback: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, _, data in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<Handler>.fromOpaque(data).takeUnretainedValue().run()
        }
        let release: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<GClosure>?) -> Void = { data, _ in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<Handler>.fromOpaque(data).release()
        }
        unsafe g_signal_connect_data(
            instance, "notify::\(property)", unsafe unsafeBitCast(callback, to: GCallback.self), box, release, GConnectFlags(rawValue: 0)
        )
    }

    /// Whether Shift, Control, Alt or Super is held, as far as a window of this app that has the focus can
    /// tell.
    static var isModifierHeld: Bool {
        guard let display = unsafe gdk_display_get_default(), let seat = unsafe gdk_display_get_default_seat(display),
              let keyboard = unsafe gdk_seat_get_keyboard(seat) else { return false }
        let modifiers = [GDK_SHIFT_MASK, GDK_CONTROL_MASK, GDK_ALT_MASK, GDK_SUPER_MASK].reduce(0) { $0 | $1.rawValue }
        return unsafe gdk_device_get_modifier_state(keyboard).rawValue & modifiers != 0
    }

    /// Tells `handler` when Control, Alt and the space bar go down anywhere in `widget`, and when they come up;
    /// a press it answers with true goes no further.
    static func onHold(in widget: Widget, _ handler: @escaping (_ isDown: Bool) -> Bool) {
        final class Keys {
            let handler: (Bool) -> Bool
            var isDown = false
            init(_ handler: @escaping (Bool) -> Bool) { self.handler = handler }
        }
        let box = unsafe Unmanaged.passRetained(Keys(handler)).toOpaque()
        let controller = unsafe gtk_event_controller_key_new()!
        unsafe gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE)
        let pressed: @convention(c) (OpaquePointer?, UInt32, UInt32, UInt32, UnsafeMutableRawPointer?) -> gboolean = { _, key, _, state, data in
            guard let data = unsafe data, key == 0x20 || key == 0xA0 else { return 0 }
            let keys = unsafe Unmanaged<Keys>.fromOpaque(data).takeUnretainedValue()
            let wanted = GDK_CONTROL_MASK.rawValue | GDK_ALT_MASK.rawValue
            guard state & (wanted | GDK_SHIFT_MASK.rawValue | GDK_SUPER_MASK.rawValue) == wanted else { return 0 }
            if keys.isDown { return 1 }
            keys.isDown = keys.handler(true)
            return keys.isDown ? 1 : 0
        }
        let released: @convention(c) (OpaquePointer?, UInt32, UInt32, UInt32, UnsafeMutableRawPointer?) -> Void = { _, _, _, _, data in
            guard let data = unsafe data else { return }
            let keys = unsafe Unmanaged<Keys>.fromOpaque(data).takeUnretainedValue()
            guard keys.isDown else { return }
            keys.isDown = false
            _ = keys.handler(false)
        }
        let instance = unsafe UnsafeMutableRawPointer(controller)
        unsafe g_signal_connect_data(instance, "key-pressed", unsafe unsafeBitCast(pressed, to: GCallback.self), box, nil, GConnectFlags(rawValue: 0))
        unsafe g_signal_connect_data(instance, "key-released", unsafe unsafeBitCast(released, to: GCallback.self), box, { data, _ in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<Keys>.fromOpaque(data).release()
        }, GConnectFlags(rawValue: 0))
        unsafe gtk_widget_add_controller(widget.pointer, controller)
    }

    /// Calls `handler` when Escape is pressed anywhere in `widget`, also with a shortcut's keys held when
    /// `anyModifiers` says so.
    static func onEscape(in widget: Widget, anyModifiers: Bool = false, _ handler: @escaping () -> Void) {
        onKey(anyModifiers ? "Escape|<Control>Escape|<Alt>Escape|<Control><Alt>Escape|<Super>Escape" : "Escape", in: widget, handler)
    }

    /// Calls `handler` when a key is pressed anywhere in `widget`, written as GTK's shortcuts are.
    static func onKey(_ key: String, in widget: Widget, _ handler: @escaping () -> Void) {
        let box = unsafe Unmanaged.passRetained(Handler(handler)).toOpaque()
        let action = unsafe gtk_callback_action_new({ _, _, data in
            guard let data = unsafe data else { return 0 }
            unsafe Unmanaged<Handler>.fromOpaque(data).takeUnretainedValue().run()
            return 1
        }, box, { data in
            guard let data = unsafe data else { return }
            unsafe Unmanaged<Handler>.fromOpaque(data).release()
        })
        let controller = unsafe gtk_shortcut_controller_new()!
        unsafe gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE)
        let shortcuts: OpaquePointer = unsafe OpaquePointer(UnsafeMutableRawPointer(controller))
        let keys = unsafe gtk_shortcut_trigger_parse_string(key)
        unsafe gtk_shortcut_controller_add_shortcut(shortcuts, gtk_shortcut_new(keys, action))
        unsafe gtk_widget_add_controller(widget.pointer, controller)
    }

    /// Runs `work` on GTK's thread, from any thread.
    static func onMain(_ work: @escaping () -> Void) {
        let box = unsafe Unmanaged.passRetained(Handler(work)).toOpaque()
        let callback: @convention(c) (UnsafeMutableRawPointer?) -> gboolean = { data in
            guard let data = unsafe data else { return 0 }
            unsafe Unmanaged<Handler>.fromOpaque(data).takeRetainedValue().run()
            return 0
        }
        unsafe g_idle_add(callback, box)
    }

    /// Runs `work` on GTK's thread after `milliseconds`.
    static func after(_ milliseconds: UInt32, _ work: @escaping () -> Void) {
        let box = unsafe Unmanaged.passRetained(Handler(work)).toOpaque()
        let callback: @convention(c) (UnsafeMutableRawPointer?) -> gboolean = { data in
            guard let data = unsafe data else { return 0 }
            unsafe Unmanaged<Handler>.fromOpaque(data).takeRetainedValue().run()
            return 0
        }
        unsafe g_timeout_add(milliseconds, callback, box)
    }

    /// Any GObject pointer as another GObject type it is.
    static func cast<T, U>(_ object: UnsafeMutablePointer<U>) -> UnsafeMutablePointer<T> {
        unsafe UnsafeMutableRawPointer(object).assumingMemoryBound(to: T.self)
    }

    static func box(vertical: Bool, spacing: Int32 = 0, classes: [String] = []) -> Widget {
        let made = unsafe Widget(gtk_box_new(vertical ? GTK_ORIENTATION_VERTICAL : GTK_ORIENTATION_HORIZONTAL, spacing)!)
        style(made, classes)
        return made
    }

    static func append(_ parent: Widget, _ children: Widget...) {
        for child in children { unsafe gtk_box_append(parent.cast(), child.pointer) }
    }

    /// Removes every child of a box.
    static func empty(_ parent: Widget) {
        while let child = unsafe gtk_widget_get_first_child(parent.pointer) {
            unsafe gtk_box_remove(parent.cast(), child)
        }
    }

    static func label(_ text: String, classes: [String] = [], wrap: Bool = false, ellipsize: Bool = false, xalign: Float = 0) -> Widget {
        let made = unsafe Widget(gtk_label_new(text)!)
        let label = unsafe made.opaque
        unsafe gtk_label_set_xalign(label, xalign)
        if wrap {
            unsafe gtk_label_set_wrap(label, 1)
            unsafe gtk_label_set_natural_wrap_mode(label, GTK_NATURAL_WRAP_WORD)
        }
        if ellipsize { unsafe gtk_label_set_ellipsize(label, PANGO_ELLIPSIZE_END) }
        style(made, classes)
        return made
    }

    /// A link to a page on the web, which opens in the user's browser.
    static func link(_ text: String, _ address: String) -> Widget {
        let made = unsafe Widget(gtk_link_button_new_with_label(address, text)!)
        style(made, ["otto-link"])
        unsafe gtk_widget_set_halign(made.pointer, GTK_ALIGN_START)
        return made
    }

    static func button(_ text: String, classes: [String] = [], _ action: @escaping () -> Void) -> Widget {
        let made = unsafe Widget(gtk_button_new_with_label(text)!)
        style(made, classes)
        unsafe connect(made.raw, "clicked", action)
        return made
    }

    static func iconButton(_ icon: String, tooltip: String, classes: [String] = [], _ action: @escaping () -> Void) -> Widget {
        let made = unsafe Widget(gtk_button_new_from_icon_name(icon)!)
        unsafe gtk_widget_set_tooltip_text(made.pointer, tooltip)
        style(made, classes)
        unsafe connect(made.raw, "clicked", action)
        return made
    }

    /// One of the desktop's icons by its name.
    static func icon(_ name: String, size: Int32) -> Widget {
        let made = unsafe Widget(gtk_image_new_from_icon_name(name)!)
        unsafe gtk_image_set_pixel_size(made.opaque, size)
        return made
    }

    /// A drawing or picture from a file, sharp at `size` on any screen.
    static func picture(file: String, size: Int32) -> Widget {
        let source = unsafe g_file_new_for_path(file)
        let drawing = unsafe gtk_icon_paintable_new_for_file(source, size, 2)
        let made = unsafe Widget(gtk_image_new_from_paintable(drawing)!)
        unsafe gtk_image_set_pixel_size(made.opaque, size)
        unsafe g_object_unref(UnsafeMutableRawPointer(drawing))
        unsafe g_object_unref(UnsafeMutableRawPointer(source))
        return made
    }

    static func set(_ label: Widget, _ text: String) { unsafe gtk_label_set_text(label.opaque, text) }

    static func show(_ widget: Widget, _ isShown: Bool) { unsafe gtk_widget_set_visible(widget.pointer, isShown ? 1 : 0) }

    static func enable(_ widget: Widget, _ isEnabled: Bool) { unsafe gtk_widget_set_sensitive(widget.pointer, isEnabled ? 1 : 0) }

    /// Gives a widget a CSS class or takes it away.
    static func mark(_ widget: Widget, _ name: String, _ isSet: Bool) {
        if isSet { unsafe gtk_widget_add_css_class(widget.pointer, name) } else { unsafe gtk_widget_remove_css_class(widget.pointer, name) }
    }

    /// Lets a widget have the width there is.
    static func widen(_ widget: Widget) { unsafe gtk_widget_set_hexpand(widget.pointer, 1) }

    /// Keeps a widget alive while it is in no window, for as long as the app runs.
    static func keep(_ widget: Widget) { unsafe g_object_ref_sink(widget.raw) }

    /// What is in a field.
    static func text(_ field: Widget) -> String {
        guard let text = unsafe gtk_editable_get_text(field.opaque) else { return "" }
        return unsafe String(cString: text)
    }

    /// Sets one of a widget's text properties by its name.
    static func set(_ widget: Widget, _ property: String, _ text: String) {
        var value = GValue()
        unsafe g_value_init(&value, GType(16 << 2))
        unsafe g_value_set_string(&value, text)
        unsafe g_object_set_property(widget.raw.assumingMemoryBound(to: GObject.self), property, &value)
        unsafe g_value_unset(&value)
    }

    /// Keeps a widget at its own height, in the middle of what it is beside.
    static func middle(_ widget: Widget) { unsafe gtk_widget_set_valign(widget.pointer, GTK_ALIGN_CENTER) }

    /// Names a widget that shows no name of its own, for people who have the screen read to them.
    static func name(_ widget: Widget, _ name: String) {
        var property = GTK_ACCESSIBLE_PROPERTY_LABEL
        var value = GValue()
        unsafe gtk_accessible_property_init_value(property, &value)
        unsafe g_value_set_string(&value, name)
        unsafe gtk_accessible_update_property_value(widget.opaque, 1, &property, &value)
        unsafe g_value_unset(&value)
    }

    /// Scrolls the page a widget is on until it shows, once it has its size.
    static func reveal(_ widget: Widget) {
        after(60) {
            guard let viewport = unsafe gtk_widget_get_ancestor(widget.pointer, gtk_viewport_get_type()) else { return }
            unsafe gtk_viewport_scroll_to(OpaquePointer(viewport), widget.pointer, nil)
        }
    }

    static func setText(_ field: Widget, _ text: String) { unsafe gtk_editable_set_text(field.opaque, text) }

    /// Runs `trigger`, such as Escape, as an action of `widget` with that name.
    static func shortcut(_ trigger: String, _ action: String, on widget: Widget) {
        let controller = unsafe gtk_shortcut_controller_new()!
        let shortcuts: OpaquePointer = unsafe OpaquePointer(UnsafeMutableRawPointer(controller))
        unsafe gtk_shortcut_controller_add_shortcut(shortcuts, gtk_shortcut_new(gtk_shortcut_trigger_parse_string(trigger), gtk_named_action_new(action)))
        unsafe gtk_widget_add_controller(widget.pointer, controller)
    }

    static func spacer() -> Widget {
        let made = box(vertical: false)
        unsafe gtk_widget_set_hexpand(made.pointer, 1)
        return made
    }

    static func separator() -> Widget {
        unsafe Widget(gtk_separator_new(GTK_ORIENTATION_HORIZONTAL)!)
    }

    static func style(_ widget: Widget, _ classes: [String]) {
        for name in classes { unsafe gtk_widget_add_css_class(widget.pointer, name) }
    }

    static func margins(_ widget: Widget, _ all: Int32) { margins(widget, top: all, bottom: all, start: all, end: all) }

    static func margins(_ widget: Widget, top: Int32, bottom: Int32, start: Int32, end: Int32) {
        unsafe gtk_widget_set_margin_top(widget.pointer, top)
        unsafe gtk_widget_set_margin_bottom(widget.pointer, bottom)
        unsafe gtk_widget_set_margin_start(widget.pointer, start)
        unsafe gtk_widget_set_margin_end(widget.pointer, end)
    }

    /// A vertically scrolling area as tall as `child` up to `maxHeight`.
    static func scrolled(_ child: Widget, maxHeight: Int32 = 560) -> Widget {
        let made = unsafe Widget(gtk_scrolled_window_new()!)
        let scrolled = unsafe made.opaque
        unsafe gtk_scrolled_window_set_policy(scrolled, GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        unsafe gtk_scrolled_window_set_propagate_natural_height(scrolled, 1)
        unsafe gtk_scrolled_window_set_max_content_height(scrolled, maxHeight)
        unsafe gtk_scrolled_window_set_child(scrolled, child.pointer)
        return made
    }

    /// Lets every click on a window through to those below, by giving it an empty input region, which counts
    /// from its next frame.
    static func passClicksThrough(_ window: Widget) {
        guard let surface = unsafe gtk_native_get_surface(window.opaque), let empty = unsafe cairo_region_create() else { return }
        unsafe gdk_surface_set_input_region(surface, empty)
        unsafe cairo_region_destroy(empty)
    }

    /// Finds the icons the helper keeps in its runtime folder by their names.
    static func useOwnIcons() {
        guard let display = unsafe gdk_display_get_default(), let theme = unsafe gtk_icon_theme_get_for_display(display) else { return }
        let runtime = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] ?? NSTemporaryDirectory()
        unsafe gtk_icon_theme_add_search_path(theme, "\(runtime)/\(HarnessProduct.folderName)/icons")
    }

    /// Adds CSS for the whole app.
    static func addStyle(_ css: String) {
        guard let provider = unsafe gtk_css_provider_new(), let display = unsafe gdk_display_get_default() else { return }
        unsafe gtk_css_provider_load_from_string(provider, css)
        unsafe gtk_style_context_add_provider_for_display(display, OpaquePointer(provider), UInt32(GTK_STYLE_PROVIDER_PRIORITY_APPLICATION))
    }
}
