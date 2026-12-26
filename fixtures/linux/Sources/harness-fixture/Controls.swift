import CGtk
import Foundation

/// Runs `run` whenever the property `name` of `object` changes.
func onChange(of name: String, in object: UnsafeMutableRawPointer, _ run: @escaping () -> Void) {
    let handler: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, _, data in
        guard let data else { return }
        Unmanaged<Callback>.fromOpaque(data).takeUnretainedValue().run()
    }
    let data = Unmanaged.passRetained(Callback(run)).toOpaque()
    g_signal_connect_data(object, "notify::\(name)", unsafeBitCast(handler, to: GCallback.self), data, nil, GConnectFlags(rawValue: 0))
}

/// Controls to set and choose from and buttons that open file dialogs, shown with `--controls`,
/// with the identifiers and texts of the macOS fixture's where GTK has the control.
final class Controls {
    static var isAsked: Bool { CommandLine.arguments.contains("--controls") }

    static let sizes = ["Small", "Medium", "Large", "Huge"]
    static let cities = ["Cupertino", "Sunnyvale", "San Jose", "Santa Clara", "Los Gatos"] + (1...120).map { "Town \($0)" }

    private let builder: OpaquePointer

    init() {
        builder = gtk_builder_new_from_string(Controls.interface, -1)
    }

    private func object(_ id: String) -> UnsafeMutableRawPointer {
        guard let object = gtk_builder_get_object(builder, id) else { fatalError("the interface has no \(id)") }
        return UnsafeMutableRawPointer(object)
    }

    private func say(_ text: String, in id: String) {
        gtk_label_set_text(OpaquePointer(object(id)), text)
    }

    func show(in application: OpaquePointer) {
        let window = object("fixture-window").assumingMemoryBound(to: GtkWindow.self)
        gtk_window_set_application(window, UnsafeMutablePointer<GtkApplication>(application))
        for (id, options, label, text) in [("size-popup", Self.sizes, "size-value", "Size is"), ("city-popup", Self.cities, "city-value", "City is")] {
            let popup = OpaquePointer(object(id))
            onChange(of: "selected", in: object(id)) { [unowned self] in
                say("\(text) \(options[Int(gtk_drop_down_get_selected(popup))])", in: label)
            }
        }
        for choice in ["name", "date"] {
            let action = g_simple_action_new("sort-\(choice)", nil)!
            onActivate(action) { [unowned self] in say("Sorted by \(choice)", in: "sort-value") }
            g_action_map_add_action(OpaquePointer(window), action)
        }
        let copies = OpaquePointer(object("copies-stepper"))
        on(object("copies-stepper"), "value-changed") { [unowned self] in say("Copies are \(gtk_spin_button_get_value_as_int(copies))", in: "copies-value") }
        let level = object("level-slider").assumingMemoryBound(to: GtkRange.self)
        on(object("level-slider"), "value-changed") { [unowned self] in say("Level is \(Int(gtk_range_get_value(level)))", in: "level-value") }
        for color in ["Red", "Green", "Blue"] {
            let button = object("color-\(color.lowercased())").assumingMemoryBound(to: GtkCheckButton.self)
            on(UnsafeMutableRawPointer(button), "toggled") { [unowned self] in
                if gtk_check_button_get_active(button) != 0 { say("Color is \(color)", in: "color-value") }
            }
        }
        on(object("choose-file-button"), "clicked") { [unowned self] in open(over: window, folder: false) }
        on(object("choose-picture-button"), "clicked") { [unowned self] in open(over: window, folder: false, pattern: "*.png") }
        on(object("choose-folder-button"), "clicked") { [unowned self] in open(over: window, folder: true) }
        on(object("save-button"), "clicked") { [unowned self] in save(over: window) }
        gtk_window_present(window)
    }

    /// The folder the file dialogs start in: the one `--panel-folder=` gives, else the temporary one.
    private static var panelFolder: String {
        let option = "--panel-folder="
        return CommandLine.arguments.first { $0.hasPrefix(option) }.map { String($0.dropFirst(option.count)) } ?? NSTemporaryDirectory()
    }

    private func dialog(_ title: String) -> OpaquePointer {
        let dialog = gtk_file_dialog_new()!
        gtk_file_dialog_set_title(dialog, title)
        let folder = g_file_new_for_path(Self.panelFolder)
        gtk_file_dialog_set_initial_folder(dialog, folder)
        g_object_unref(UnsafeMutableRawPointer(folder))
        return dialog
    }

    /// Opens a dialog for a folder or a file, only for files whose names match `pattern` when one is
    /// given.
    private func open(over window: UnsafeMutablePointer<GtkWindow>, folder: Bool, pattern: String? = nil) {
        let dialog = dialog(folder ? "Choose a Folder" : "Choose a File")
        if let pattern {
            let filter = gtk_file_filter_new()!
            gtk_file_filter_set_name(filter, "Pictures")
            gtk_file_filter_add_pattern(filter, pattern)
            gtk_file_dialog_set_default_filter(dialog, filter)
        }
        let data = Unmanaged.passUnretained(self).toOpaque()
        if folder {
            gtk_file_dialog_select_folder(dialog, window, nil, { source, result, data in
                Controls.finish(gtk_file_dialog_select_folder_finish(OpaquePointer(source), result, nil), "Chose", data)
            }, data)
        } else {
            gtk_file_dialog_open(dialog, window, nil, { source, result, data in
                Controls.finish(gtk_file_dialog_open_finish(OpaquePointer(source), result, nil), "Chose", data)
            }, data)
        }
    }

    private func save(over window: UnsafeMutablePointer<GtkWindow>) {
        let dialog = dialog("Save As")
        gtk_file_dialog_set_initial_name(dialog, "letter.txt")
        gtk_file_dialog_save(dialog, window, nil, { source, result, data in
            Controls.finish(gtk_file_dialog_save_finish(OpaquePointer(source), result, nil), "Would save", data)
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    /// Says what a file dialog answered: the file's name, or that it was cancelled.
    private static func finish(_ file: OpaquePointer?, _ verb: String, _ data: UnsafeMutableRawPointer?) {
        guard let data else { return }
        let controls = Unmanaged<Controls>.fromOpaque(data).takeUnretainedValue()
        guard let file, let name = g_file_get_basename(file) else { return controls.say("Cancelled", in: "chosen-value") }
        controls.say("\(verb) \(String(cString: name))", in: "chosen-value")
        g_free(name)
        g_object_unref(UnsafeMutableRawPointer(file))
    }

    private static func dropDown(_ name: String, id: String, _ options: [String]) -> String {
        let items = options.map { "<item>\($0)</item>" }.joined()
        return """
            <object class="GtkDropDown" id="\(id)">\(Fixture.named(name))<property name="model"><object class="GtkStringList">\
            <items>\(items)</items></object></property></object>
            """
    }

    private static func adjustment(_ low: Int, _ high: Int, value: Int, step: Int) -> String {
        """
        <property name="adjustment"><object class="GtkAdjustment"><property name="lower">\(low)</property><property name="upper">\(high)</property>\
        <property name="value">\(value)</property><property name="step-increment">\(step)</property></object></property>
        """
    }

    private static func check(_ text: String, id: String, group: String? = nil) -> String {
        let link = group.map { "<property name=\"group\">\($0)</property>" } ?? "<property name=\"active\">\(id == "color-red")</property>"
        return "<object class=\"GtkCheckButton\" id=\"\(id)\"><property name=\"label\">\(text)</property>\(link)</object>"
    }

    private static var interface: String {
        let label = { (text: String, id: String?) in Fixture.label(text, id: id) }
        let choices = [
            label("City", nil), dropDown("City", id: "city-popup", cities), label("City is Cupertino", "city-value"),
            label("Size", nil), dropDown("Size", id: "size-popup", sizes), label("Size is Small", "size-value"),
            "<object class=\"GtkMenuButton\" id=\"sort-menu\"><property name=\"label\">Sort by</property><property name=\"menu-model\">sort-model</property></object>",
            label("Sorted by nothing", "sort-value"),
            "<object class=\"GtkSpinButton\" id=\"copies-stepper\">\(Fixture.named("Copies"))\(adjustment(1, 5, value: 1, step: 1))</object>",
            label("Copies are 1", "copies-value"),
            "<object class=\"GtkScale\" id=\"level-slider\"><property name=\"draw-value\">false</property>\(Fixture.named("Level"))\(adjustment(0, 100, value: 30, step: 10))</object>",
            label("Level is 30", "level-value"),
        ]
        let rest = [
            check("Agree", id: "agree-box"),
            Fixture.box([label("Airplane mode", nil), "<object class=\"GtkSwitch\" id=\"airplane-switch\">\(Fixture.named("Airplane mode"))</object>"], vertical: false),
            Fixture.box([check("Red", id: "color-red"), check("Green", id: "color-green", group: "color-red"), check("Blue", id: "color-blue", group: "color-red")], vertical: false),
            label("Color is Red", "color-value"),
            Fixture.button("Choose File…", id: "choose-file-button"),
            Fixture.button("Choose Picture…", id: "choose-picture-button"),
            Fixture.button("Choose Folder…", id: "choose-folder-button"),
            Fixture.button("Save As…", id: "save-button"),
            label("Nothing chosen", "chosen-value"),
        ]
        let content = Fixture.box([Fixture.box(choices), Fixture.box(rest)], vertical: false, spacing: 24, margin: 16, homogeneous: true)
        let item = { (title: String, action: String) in
            "<item><attribute name=\"label\">\(title)</attribute><attribute name=\"action\">win.\(action)</attribute></item>"
        }
        return """
            <interface>
            <menu id="sort-model"><section>\(item("Name", "sort-name"))\(item("Date", "sort-date"))\(item("Size", "sort-size"))</section></menu>
            <object class="GtkApplicationWindow" id="fixture-window"><property name="title">Harness Fixture</property>\
            <property name="default-width">640</property><property name="default-height">560</property>\(Fixture.child(content))</object>
            </interface>
            """
    }
}
