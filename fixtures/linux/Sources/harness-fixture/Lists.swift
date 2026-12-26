import CGtk

/// The fixture's page of lists, shown instead of its window when it starts with `--lists`, with the
/// same identifiers and rows as the macOS fixture's: `groceries`, which makes only the rows near the
/// ones in view, and `short-list`, whose rows are all in view.
enum ListsPage {
    /// The rows of `groceries`: ten times the same six, so that most rows have the text of others.
    static let groceries = (0..<10).flatMap { _ in ["Milk", "Bread", "Milk", "Eggs", "Milk", "Milk"] }
    static let short = ["Apples", "Pears", "Plums"]

    static func show(in application: OpaquePointer) {
        let builder = gtk_builder_new_from_string(interface, -1)
        guard let window = gtk_builder_get_object(builder, "lists-window") else { fatalError("the interface has no lists-window") }
        let lists = UnsafeMutableRawPointer(window).assumingMemoryBound(to: GtkWindow.self)
        gtk_window_set_application(lists, UnsafeMutableRawPointer(application).assumingMemoryBound(to: GtkApplication.self))
        gtk_window_present(lists)
    }

    /// A list view of `rows` in a scrolled window `height` points high.
    static func list(_ rows: [String], id: String, name: String, height: Int) -> String {
        let row = """
            <interface><template class="GtkListItem"><property name="child"><object class="GtkLabel"><property name="xalign">0</property>\
            <binding name="label"><lookup name="string" type="GtkStringObject"><lookup name="item">GtkListItem</lookup></lookup></binding>\
            </object></property></template></interface>
            """
        let items = rows.map { "<item>\(Fixture.escape($0))</item>" }.joined()
        return """
            <object class="GtkScrolledWindow"><property name="min-content-height">\(height)</property>\
            <property name="max-content-height">\(height)</property><property name="hscrollbar-policy">never</property>\
            <child><object class="GtkListView" id="\(id)">\(Fixture.named(name))\
            <property name="model"><object class="GtkNoSelection"><property name="model"><object class="GtkStringList"><items>\(items)</items></object></property></object></property>\
            <property name="factory"><object class="GtkBuilderListItemFactory"><property name="bytes"><![CDATA[\(row)]]></property></object></property>\
            </object></child></object>
            """
    }

    static var interface: String {
        let content = Fixture.box([
            Fixture.label("Groceries", heading: true), list(groceries, id: "groceries", name: "Groceries", height: 200),
            Fixture.label("Short list", heading: true), list(short, id: "short-list", name: "Short list", height: 120),
        ], margin: 16)
        return """
            <interface><object class="GtkApplicationWindow" id="lists-window"><property name="title">Harness Fixture</property>\
            <property name="default-width">400</property>\(Fixture.child(content))</object></interface>
            """
    }
}
