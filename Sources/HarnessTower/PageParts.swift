import CGtk
import HarnessProtocol

/// A page of the app's window.
protocol Page: AnyObject {
    var widget: Widget { get }
    /// Shows how things stand.
    func update(_ state: TowerWindowState)
    /// Called when the user comes to the page or back to the window.
    func appear()
}

extension Page {
    func appear() {}
}

/// What a page asks of the window it is in.
struct WindowActions {
    let client: TowerClient
    /// Goes to another page.
    let show: (TowerPage) -> Void
    /// Opens the window for the desktop's permissions.
    let openSetup: () -> Void
    /// Shows the setup for talking to Otto in place of the pages.
    let setUpTalk: () -> Void
    /// Says that the user changed something, so that what was read before isn't shown any more.
    let changed: () -> Void

    /// Has the helper do something for the user.
    func act(_ action: TowerActionMethod.Action, _ key: String? = nil) {
        changed()
        client.act(action, key: key) { changed() }
    }

    /// Changes the user's rules.
    func set(_ rules: TowerState.Rules) {
        changed()
        client.set(rules) { changed() }
    }

    /// Fetches what turns speech into text, stops that or removes it.
    func speech(_ step: TowerTalkMethod.Params.SpeechStep) { talk(.init(token: client.token, speech: step)) { _ in } }

    /// Changes the bar's settings, then hands on what went wrong, if anything.
    func talk(isOn: Bool? = nil, pick: TowerTalkMethod.Params.Pick? = nil, forgets: String? = nil, _ done: @escaping (String?) -> Void) {
        talk(.init(token: client.token, isOn: isOn, pick: pick, forgets: forgets), done)
    }

    /// Changes the bar's settings, then hands on what went wrong, if anything.
    func talk(_ params: TowerTalkMethod.Params, _ done: @escaping (String?) -> Void) {
        changed()
        client.talk(params) { problem in
            changed()
            done(problem)
        }
    }
}

/// The parts pages are made of.
enum PageParts {
    /// The column a page's parts are in.
    static func column() -> Widget { Gtk.box(vertical: true, spacing: 20) }

    static func title(_ text: String) -> Widget {
        let title = Gtk.label(text, classes: ["otto-heading"], wrap: true)
        return title
    }

    /// A group of rows in a card, under its name and with a note below.
    static func section(_ name: String, _ content: Widget, note: Widget? = nil) -> Widget {
        let section = Gtk.box(vertical: true, spacing: 6)
        Gtk.append(section, Gtk.label(name, classes: ["tower-section"]), content)
        if let note { Gtk.append(section, note) }
        return section
    }

    /// A card whose rows are as those in the desktop's own settings.
    static func rows() -> Widget {
        let list = unsafe Widget(gtk_list_box_new()!)
        unsafe gtk_list_box_set_selection_mode(list.opaque, GTK_SELECTION_NONE)
        Gtk.style(list, ["boxed-list"])
        return list
    }

    static func add(_ row: Widget, to rows: Widget) { unsafe gtk_list_box_append(rows.opaque, row.pointer) }

    static func empty(_ rows: Widget) { unsafe gtk_list_box_remove_all(rows.opaque) }

    /// A row with a name, a line under it and something at its end.
    static func row(_ title: String, _ detail: String? = nil, end: Widget? = nil) -> Widget {
        let row = unsafe Widget(adw_action_row_new()!)
        name(row, title, detail)
        if let end {
            Gtk.middle(end)
            unsafe adw_action_row_add_suffix(row.cast(), end.pointer)
        }
        return row
    }

    /// Gives a row its name and the line under it, as plain text.
    static func name(_ row: Widget, _ title: String, _ detail: String?) {
        unsafe adw_preferences_row_set_use_markup(row.cast(), 0)
        unsafe adw_preferences_row_set_title(row.cast(), title)
        unsafe adw_action_row_set_subtitle(row.cast(), detail ?? "")
    }

    /// A line of small text.
    static func note(_ text: String) -> Widget { Gtk.label(text, classes: ["tower-dim"], wrap: true) }
}

/// A row with a switch that tells the user's changes from those that follow the state.
final class SwitchRow {
    let widget: Widget
    private var isFollowing = false

    init(_ title: String, _ detail: String, _ change: @escaping (Bool) -> Void) {
        widget = unsafe Widget(adw_switch_row_new()!)
        PageParts.name(widget, title, detail)
        unsafe Gtk.onChange(of: "active", on: widget.raw) { [weak self] in
            guard let self, !self.isFollowing else { return }
            change(self.isOn)
        }
    }

    var isOn: Bool { unsafe adw_switch_row_get_active(widget.opaque) != 0 }

    /// Follows the state.
    func update(isOn: Bool, isEnabled: Bool = true) {
        isFollowing = true
        if self.isOn != isOn { unsafe adw_switch_row_set_active(widget.opaque, isOn ? 1 : 0) }
        isFollowing = false
        Gtk.enable(widget, isEnabled)
    }
}

/// A row with a check mark in front, or with one of a group's round ones.
final class CheckRow {
    let widget: Widget
    private let mark: Widget
    private var isFollowing = false

    /// `with` is another row of the same group, of which one is on.
    init(_ title: String, with group: CheckRow? = nil, isIndented: Bool = false, _ change: @escaping (Bool) -> Void) {
        widget = PageParts.row(title)
        mark = unsafe Widget(gtk_check_button_new()!)
        if let group { unsafe gtk_check_button_set_group(mark.cast(), group.mark.cast()) }
        Gtk.name(mark, title)
        Gtk.middle(mark)
        if isIndented { unsafe gtk_widget_set_margin_start(mark.pointer, 28) }
        unsafe adw_action_row_add_prefix(widget.cast(), mark.pointer)
        unsafe adw_action_row_set_activatable_widget(widget.cast(), mark.pointer)
        unsafe Gtk.onChange(of: "active", on: mark.raw) { [weak self] in
            guard let self, !self.isFollowing else { return }
            change(self.isOn)
        }
    }

    var isOn: Bool { unsafe gtk_check_button_get_active(mark.cast()) != 0 }

    /// Follows the state.
    func update(isOn: Bool) {
        isFollowing = true
        if self.isOn != isOn { unsafe gtk_check_button_set_active(mark.cast(), isOn ? 1 : 0) }
        isFollowing = false
    }
}
