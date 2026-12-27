import CGtk
import Foundation
import HarnessProtocol

/// The app's window, as on the Mac: a list of pages at the side with Stop all agents below it, and the page
/// that is picked. It runs in a process of its own, which ends when it is closed; the helper goes on.
final class MainWindow {
    private static let sidebarWidth = 208.0

    private let client: TowerClient
    private let quit: () -> Void
    private let makeSetup: () -> SetupWindow
    private let window: Widget
    private let list: Widget
    private let stack: Widget
    private let stop: Widget
    private let notSetUp = Gtk.label("Not set up", classes: ["tower-dim"])
    private var pages: [TowerPage: any Page] = [:]
    private var scrolls: [TowerPage: Widget] = [:]
    private var page: TowerPage
    private var state: TowerWindowState?
    private var setup: SetupWindow?
    /// The window's pages or, over them, the setup for talking to Otto.
    private let whole: Widget
    private var talkSetup: TalkSetup?
    private let tools = ToolFinder()
    /// Goes up with each of the user's changes, so that what was read before one isn't shown after it.
    private var changes = 0
    /// Whether the pages may show a change of the user's that the helper didn't take.
    private var isUnsure = false
    private var isReading = false
    private var failures = 0
    private var hasShown = false

    /// The app's one window.
    nonisolated(unsafe) private static var shown: MainWindow?

    /// Runs the window's app until it is closed or the helper is gone.
    static func main(client: TowerClient, page: TowerPage) {
        TowerClient.forgetSecrets()
        let app = unsafe adw_application_new(client.variant.linuxAppID, GApplicationFlags(rawValue: 1 << 5))!
        unsafe Gtk.connect(UnsafeMutableRawPointer(app), "activate") {
            guard unsafe shown == nil else { return }
            Gtk.useOwnIcons()
            Gtk.addStyle(Panel.css + SetupWindow.css + css + BarPill.css + PracticePanel.css + SetupParts.css)
            MainLoop.adoptMainActor()
            unsafe shown = MainWindow(app: app, client: client, page: page)
        }
        _ = unsafe g_application_run(Gtk.cast(app), 0, nil)
    }

    private init(app: UnsafeMutablePointer<AdwApplication>, client: TowerClient, page: TowerPage) {
        self.client = client
        quit = { unsafe g_application_quit(Gtk.cast(app)) }
        makeSetup = { unsafe SetupWindow(app: app, client: client) }
        self.page = page
        window = unsafe Widget(adw_application_window_new(Gtk.cast(app))!)
        list = unsafe Widget(gtk_list_box_new()!)
        stack = unsafe Widget(gtk_stack_new()!)
        stop = unsafe Widget(gtk_button_new()!)
        whole = unsafe Widget(gtk_stack_new()!)
        build()
        follow()
    }

    private func build() {
        unsafe gtk_window_set_title(window.cast(), client.variant.appName)
        unsafe gtk_window_set_default_size(window.cast(), 1040, 680)
        unsafe gtk_widget_set_size_request(window.pointer, 640, 420)
        let split = unsafe Widget(adw_navigation_split_view_new()!)
        unsafe adw_navigation_split_view_set_min_sidebar_width(split.opaque, Self.sidebarWidth)
        unsafe adw_navigation_split_view_set_max_sidebar_width(split.opaque, Self.sidebarWidth)
        unsafe adw_navigation_split_view_set_sidebar(split.opaque, adw_navigation_page_new(sidebar().pointer, client.variant.appName))
        unsafe adw_navigation_split_view_set_content(split.opaque, adw_navigation_page_new(content().pointer, "Page"))
        unsafe gtk_stack_add_named(whole.opaque, split.pointer, "pages")
        unsafe gtk_stack_set_transition_type(whole.opaque, GTK_STACK_TRANSITION_TYPE_CROSSFADE)
        unsafe adw_application_window_set_content(window.cast(), whole.pointer)
        Gtk.onHold(in: window) { [weak self] isDown in
            guard let self, let setup = self.talkSetup, self.state?.tower.talk?.keys == nil || !isDown else { return false }
            return setup.key(isDown ? .pressed : .released)
        }
        unsafe Gtk.connect(window.raw, "destroy") { [weak self] in self?.talkSetup?.end() }
        Gtk.shortcut("<Control>w", "window.close", on: window)
        unsafe Gtk.onChange(of: "is-active", on: window.raw) { [weak self] in self?.activeChanged() }
        followDark()
    }

    /// A header over `body`, as the desktop's apps have one.
    private static func framed(_ body: Widget, title: Widget?) -> Widget {
        let frame = unsafe Widget(adw_toolbar_view_new()!)
        let header = unsafe Widget(adw_header_bar_new()!)
        if let title { unsafe adw_header_bar_set_title_widget(header.opaque, title.pointer) } else { unsafe adw_header_bar_set_show_title(header.opaque, 0) }
        unsafe adw_toolbar_view_add_top_bar(frame.opaque, header.pointer)
        unsafe adw_toolbar_view_set_content(frame.opaque, body.pointer)
        return frame
    }

    private func sidebar() -> Widget {
        let name = Gtk.box(vertical: false, spacing: 8)
        Gtk.append(name, Gtk.icon(HarnessProduct.linuxIconName, size: 24), Gtk.label(client.variant.appName, classes: ["tower-title"]))
        Gtk.style(list, ["navigation-sidebar"])
        unsafe gtk_list_box_set_selection_mode(list.opaque, GTK_SELECTION_BROWSE)
        for page in TowerPage.allCases {
            let row = Gtk.box(vertical: false, spacing: 8)
            Gtk.append(row, Gtk.label(page.title), Gtk.spacer())
            if page == .talk { Gtk.append(row, notSetUp) }
            unsafe gtk_list_box_append(list.opaque, row.pointer)
        }
        Gtk.show(notSetUp, false)
        unsafe Gtk.connect(list.raw, "selected-rows-changed") { [weak self] in
            guard let self, let row = unsafe gtk_list_box_get_selected_row(self.list.opaque) else { return }
            self.turn(to: TowerPage.allCases[Int(unsafe gtk_list_box_row_get_index(row))])
        }
        unsafe gtk_widget_set_vexpand(list.pointer, 1)
        Gtk.style(stop, ["tower-wide"])
        Gtk.margins(stop, 12)
        unsafe Gtk.connect(stop.raw, "clicked") { [weak self] in
            guard let self, let tower = self.state?.tower else { return }
            self.actions.act(Self.resumes(tower) ? .resumeAll : .stopAll)
        }
        let body = Gtk.box(vertical: true)
        Gtk.append(body, list, stop)
        return Self.framed(body, title: name)
    }

    /// Whether the button under the pages lets agents go on, since some are stopped.
    static func resumes(_ tower: TowerState) -> Bool { tower.allStopped || !tower.stopped.isEmpty }

    private var actions: WindowActions {
        WindowActions(
            client: client, show: { [weak self] in self?.show($0) }, openSetup: { [weak self] in self?.openSetup() },
            setUpTalk: { [weak self] in self?.setUpTalk() },
            changed: { [weak self] in
                guard let self else { return }
                self.changes += 1
                self.isUnsure = true
                Gtk.after(200) { [weak self] in self?.read() }
            }
        )
    }

    private func content() -> Widget {
        let actions = actions
        pages = [
            .home: HomePage(actions), .agents: AgentsPage(actions), .talk: TalkPage(actions, tools), .rules: RulesPage(actions), .journal: JournalPage(actions),
            .settings: SettingsPage(actions),
        ]
        for page in TowerPage.allCases {
            guard let made = pages[page] else { continue }
            let clamp = unsafe Widget(adw_clamp_new()!)
            unsafe adw_clamp_set_maximum_size(clamp.opaque, 780)
            unsafe adw_clamp_set_tightening_threshold(clamp.opaque, 780)
            unsafe adw_clamp_set_child(clamp.opaque, made.widget.pointer)
            Gtk.margins(made.widget, top: 6, bottom: 30, start: 34, end: 34)
            let scroll = unsafe Widget(gtk_scrolled_window_new()!)
            unsafe gtk_scrolled_window_set_policy(scroll.opaque, GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
            unsafe gtk_scrolled_window_set_child(scroll.opaque, clamp.pointer)
            unsafe gtk_stack_add_named(stack.opaque, scroll.pointer, page.rawValue)
            scrolls[page] = scroll
        }
        return Self.framed(stack, title: nil)
    }

    /// Picks a page in the list, which shows it.
    private func show(_ page: TowerPage) {
        guard let index = TowerPage.allCases.firstIndex(of: page) else { return }
        unsafe gtk_list_box_select_row(list.opaque, gtk_list_box_get_row_at_index(list.opaque, Int32(index)))
    }

    private func turn(to page: TowerPage) {
        if self.page == .talk, page != .talk { (pages[.talk] as? TalkPage)?.clear() }
        self.page = page
        unsafe gtk_stack_set_visible_child_name(stack.opaque, page.rawValue)
        if hasShown { pages[page]?.appear() }
    }

    /// Shows the setup for talking to Otto in place of the pages.
    private func setUpTalk() {
        guard talkSetup == nil, let talk = state?.tower.talk else { return }
        let tools = tools
        let made = TalkSetup(talk, actions, find: { tools.find($0) }) { [weak self] in self?.leaveTalkSetup() }
        talkSetup = made
        unsafe gtk_stack_add_child(whole.opaque, made.widget.pointer)
        unsafe gtk_stack_set_visible_child(whole.opaque, made.widget.pointer)
    }

    /// Goes back to the pages: to the one for talking, or home when the bar wasn't turned on.
    private func leaveTalkSetup() {
        guard let setup = talkSetup else { return }
        talkSetup = nil
        show(state?.tower.talk?.isOn == true ? .talk : .home)
        unsafe gtk_stack_set_visible_child_name(whole.opaque, "pages")
        let old = setup.widget
        Gtk.after(400) { [whole] in unsafe gtk_stack_remove(whole.opaque, old.pointer) }
    }

    private func openSetup() {
        if let setup { return setup.present() }
        let made = makeSetup()
        setup = made
        unsafe Gtk.connect(made.window.raw, "destroy") { [weak self] in self?.setup = nil }
        made.show()
    }

    /// Reads at once when the user comes back to the window, which may have been asked for another page.
    private func activeChanged() {
        guard hasShown, unsafe gtk_window_is_active(window.cast()) != 0 else { return }
        read()
        pages[page]?.appear()
    }

    /// Reads the state every second while the window is open.
    private func follow() {
        read()
        Gtk.after(hasShown ? 1000 : 200) { [weak self] in self?.follow() }
    }

    private func read() {
        guard !isReading else { return }
        isReading = true
        let asked = changes
        client.window { [weak self] state in
            guard let self else { return }
            self.isReading = false
            guard let state else {
                self.failures += 1
                if self.failures > 3 { self.quit() }
                return
            }
            self.failures = 0
            if asked == self.changes { self.take(state) }
            if let page = state.page { self.show(page) }
        }
    }

    private func take(_ state: TowerWindowState) {
        if state != self.state || isUnsure {
            (self.state, isUnsure) = (state, false)
            for page in pages.values { page.update(state) }
            if let talk = state.tower.talk { talkSetup?.update(talk) }
            let tower = state.tower
            let resumes = Self.resumes(tower)
            unsafe gtk_button_set_label(stop.cast(), resumes ? "Resume all agents" : "Stop all agents")
            unsafe gtk_widget_set_tooltip_text(stop.pointer, tower.stopShortcut.map { "\($0) stops them too" } ?? "")
            Gtk.mark(stop, "tower-stop", !resumes)
            Gtk.show(notSetUp, tower.talk?.isOn == false)
        }
        guard !hasShown else { return }
        hasShown = true
        show(page)
        unsafe gtk_window_present(window.cast())
        pages[page]?.appear()
    }

    /// Keeps a class on the window while the desktop is dark, for the colours that differ.
    private func followDark() {
        guard let manager = unsafe adw_style_manager_get_default() else { return }
        let set = { [weak self] in
            guard let self else { return }
            Gtk.mark(self.window, "otto-dark", unsafe adw_style_manager_get_dark(manager) != 0)
        }
        set()
        unsafe Gtk.onChange(of: "dark", on: UnsafeMutableRawPointer(manager), set)
    }

    static let css = """
        .otto-heading { font-size: 1.75em; font-weight: 700; }
        .otto-detail { opacity: 0.8; }
        .otto-number { font-size: 1.5em; font-weight: 700; font-feature-settings: "tnum"; }
        .otto-time { font-feature-settings: "tnum"; }
        button.otto-link { padding: 0; min-height: 22px; font-size: 0.9em; font-weight: 400; }
        .otto-dot { background-color: #2E7D32; border-radius: 999px; min-width: 9px; min-height: 9px; }
        .otto-dot.missing { background-color: #FF450F; }
        .otto-good { color: #2E7D32; font-weight: 600; }
        button.otto-tile { padding: 14px 18px; font-weight: 400; }
        .otto-logo { min-width: 34px; min-height: 34px; border-radius: 9px; background: alpha(currentColor, 0.07); }
        .otto-provider { border-radius: 12px; }
        .otto-provider.in-use { box-shadow: inset 0 0 0 2px currentColor; }
        button.otto-head { padding: 8px 14px; border-radius: 12px; font-weight: 400; }
        button.otto-model { padding: 2px 10px; min-height: 26px; font-weight: 400; }
        .otto-dark .otto-ink { -gtk-icon-filter: invert(1); }
        .otto-dark .otto-good { color: #81C784; }
        .otto-dark .otto-dot { background-color: #4CAF50; }
        .otto-dark .otto-dot.missing { background-color: #FF450F; }
        .otto-dark .tower-warning { color: #FF8866; }
        """
}
