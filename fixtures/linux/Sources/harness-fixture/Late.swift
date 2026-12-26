import CGtk
import Foundation

/// Runs `run` once, `milliseconds` from now, on GTK's own thread.
func after(_ milliseconds: UInt32, _ run: @escaping () -> Void) {
    let handler: @convention(c) (UnsafeMutableRawPointer?) -> Int32 = { data in
        guard let data else { return 0 }
        Unmanaged<Callback>.fromOpaque(data).takeRetainedValue().run()
        return 0
    }
    g_timeout_add(milliseconds, handler, Unmanaged.passRetained(Callback(run)).toOpaque())
}

/// Things that show or finish some time after what starts them, shown with `--late`: a label that
/// counts and then says it is done, one that says so in one go, a button and a menu item enabled
/// once a text has been checked, a button that is added late, a window that fills in, and a button
/// that ends the app.
final class Late {
    static var isAsked: Bool { CommandLine.arguments.contains("--late") }

    private let builder: OpaquePointer
    private var checks = 0
    private var changesOfSize = 0

    init() {
        builder = gtk_builder_new_from_string(Late.interface, -1)
    }

    private func object(_ id: String) -> UnsafeMutableRawPointer {
        guard let object = gtk_builder_get_object(builder, id) else { fatalError("the interface has no \(id)") }
        return UnsafeMutableRawPointer(object)
    }

    private func say(_ text: String, in id: String) {
        gtk_label_set_text(OpaquePointer(object(id)), text)
    }

    /// Counts in the label `id` every 100 ms, `count` times, and then says `done` there.
    private func count(to count: Int, in id: String, _ word: String, done: String, unless isOver: @escaping () -> Bool = { false }) {
        for step in 0..<count {
            after(UInt32(step * 100)) { [unowned self] in if !isOver() { say("\(word) \(step)", in: id) } }
        }
        after(UInt32(count * 100)) { [unowned self] in if !isOver() { say(done, in: id) } }
    }

    func show(in application: OpaquePointer) {
        let window = object("fixture-window").assumingMemoryBound(to: GtkWindow.self)
        gtk_window_set_application(window, UnsafeMutablePointer<GtkApplication>(application))
        on(object("load-button"), "clicked") { [unowned self] in count(to: 6, in: "load-value", "Loading", done: "Loaded") }
        on(object("long-button"), "clicked") { [unowned self] in count(to: 15, in: "long-value", "Working", done: "Worked") }
        on(object("restless-button"), "clicked") { [unowned self] in count(to: 90, in: "restless-value", "Turning", done: "Turned") }
        on(object("later-button"), "clicked") { [unowned self] in after(300) { [unowned self] in say("Came later", in: "later-value") } }
        let send = g_simple_action_new("send", nil)!
        g_simple_action_set_enabled(send, 0)
        onActivate(send) { [unowned self] in say("Sent by the menu", in: "send-value") }
        g_action_map_add_action(OpaquePointer(window), send)
        on(object("code-field"), "changed") { [unowned self] in
            checks += 1
            let check = checks
            let isEmpty = String(cString: gtk_editable_get_text(OpaquePointer(object("code-field")))).isEmpty
            gtk_widget_set_sensitive(object("send-button").assumingMemoryBound(to: GtkWidget.self), 0)
            g_simple_action_set_enabled(send, 0)
            after(700) { [unowned self] in
                guard check == checks, !isEmpty else { return }
                gtk_widget_set_sensitive(object("send-button").assumingMemoryBound(to: GtkWidget.self), 1)
                g_simple_action_set_enabled(send, 1)
            }
        }
        on(object("send-button"), "clicked") { [unowned self] in
            say("Sent \(String(cString: gtk_editable_get_text(OpaquePointer(object("code-field")))))", in: "send-value")
        }
        on(object("add-button"), "clicked") { [unowned self] in
            after(600) { [unowned self] in gtk_widget_set_visible(object("added-button").assumingMemoryBound(to: GtkWidget.self), 1) }
        }
        on(object("added-button"), "clicked") { [unowned self] in say("Pressed what was added", in: "added-value") }
        on(object("details-button"), "clicked") { [unowned self] in
            gtk_window_present(object("details-window").assumingMemoryBound(to: GtkWindow.self))
            count(to: 5, in: "details-value", "Filling in", done: "All details")
        }
        on(object("close-button"), "clicked") { [unowned self] in
            gtk_widget_set_visible(object("details-window").assumingMemoryBound(to: GtkWidget.self), 0)
        }
        on(object("end-button"), "clicked") { gtk_window_destroy(window) }
        for name in ["default-width", "maximized"] {
            onChange(of: name, in: UnsafeMutableRawPointer(window)) { [unowned self] in
                changesOfSize += 1
                let change = changesOfSize
                count(to: 5, in: "size-value", "Arranging", done: "Arranged") { [unowned self] in change != changesOfSize }
            }
        }
        gtk_window_present(window)
        count(to: 12, in: "start-value", "Starting", done: "Started")
    }

    private static var interface: String {
        let label = { (text: String, id: String?) in Fixture.label(text, id: id) }
        let content = Fixture.box([
            label("Starting", "start-value"), label("Not arranged", "size-value"),
            Fixture.box([Fixture.button("Load", id: "load-button"), label("Nothing loaded", "load-value")], vertical: false),
            Fixture.box([Fixture.button("Work", id: "long-button"), label("No work done", "long-value")], vertical: false),
            Fixture.box([Fixture.button("Turn", id: "restless-button"), label("Not turned", "restless-value")], vertical: false),
            Fixture.box([Fixture.button("Later", id: "later-button"), label("Nothing came", "later-value")], vertical: false),
            "<object class=\"GtkEntry\" id=\"code-field\"><property name=\"placeholder-text\">Code</property>\(Fixture.named("Code"))</object>",
            Fixture.box([
                Fixture.button("Send", id: "send-button", sensitive: false),
                "<object class=\"GtkMenuButton\" id=\"more-button\"><property name=\"label\">More</property><property name=\"menu-model\">more-menu</property></object>",
                label("Nothing sent", "send-value"),
            ], vertical: false),
            Fixture.box([
                Fixture.button("Add", id: "add-button"),
                "<object class=\"GtkButton\" id=\"added-button\"><property name=\"label\">Added</property><property name=\"visible\">false</property></object>",
                label("Nothing added", "added-value"),
            ], vertical: false),
            Fixture.button("Details…", id: "details-button"), Fixture.button("End", id: "end-button"),
        ], spacing: 12, margin: 16)
        let details = Fixture.box([label("Filling in", "details-value"), Fixture.button("Close", id: "close-button")], spacing: 12, margin: 24)
        return """
            <interface>
            <menu id="more-menu"><section><item><attribute name="label">Send Now</attribute><attribute name="action">win.send</attribute></item></section></menu>
            <object class="GtkApplicationWindow" id="fixture-window"><property name="title">Harness Fixture</property>\
            <property name="default-width">480</property><property name="default-height">480</property>\(Fixture.child(content))</object>
            <object class="GtkWindow" id="details-window"><property name="title">Details</property><property name="transient-for">fixture-window</property>\
            <property name="hide-on-close">true</property><property name="default-width">280</property>\(Fixture.child(details))</object>
            </interface>
            """
    }
}
