import CGtk
import Foundation
import HarnessProtocol

/// The Control Tower panel, as on the Mac: a header with the state, pairing requests, a card
/// per session, the readiness line, recent activity and Stop all; the gear opens the app's window at its
/// settings.
final class Panel {
    let client: TowerClient
    let window: Widget
    let pill: Widget
    let content: Widget
    let footer: Widget
    private var state: TowerState?
    private var shown = false
    private let opened = ContinuousClock.now
    private lazy var sessions = SessionList { [weak self] in self?.act($0, key: $1) }
    /// Why the bar didn't open when it was asked for here.
    private var askProblem: String? {
        didSet { if askProblem != oldValue { render() } }
    }

    /// Opens the setup window.
    let openSetup: () -> Void

    init(window: Widget, client: TowerClient, openSetup: @escaping () -> Void) {
        self.window = window
        self.client = client
        self.openSetup = openSetup
        pill = Gtk.label("Idle", classes: ["tower-pill"])
        content = Gtk.box(vertical: true, spacing: 10)
        footer = Gtk.box(vertical: true, spacing: 0)
    }

    /// Builds the panel and starts following the helper's state.
    func build() -> Widget {
        let root = Gtk.box(vertical: true, spacing: 12, classes: ["tower-root"])
        Gtk.margins(root, 16)
        let header = Gtk.box(vertical: false, spacing: 8)
        let mark = unsafe Widget(gtk_image_new_from_icon_name("\(HarnessProduct.linuxIconName)-symbolic")!)
        unsafe gtk_image_set_pixel_size(mark.opaque, 20)
        let title = Gtk.label(client.variant.appName, classes: ["tower-title"])
        let gear = Gtk.iconButton("emblem-system-symbolic", tooltip: "Settings", classes: ["flat", "circular"]) { [weak self] in
            self?.openWindow(at: .settings)
        }
        Gtk.append(header, mark, title, pill, Gtk.spacer(), gear)
        Gtk.append(root, header, Gtk.scrolled(content), footer)
        Gtk.keep(sessions.widget)
        refresh()
        return root
    }

    /// Reads the state again every second while the panel is open; the first reads come faster,
    /// until the helper has put the panel in place and it shows itself.
    func refresh() {
        client.state { [weak self] state in
            guard let self else { return }
            if !self.shown, state?.placed == true || ContinuousClock.now > self.opened + .seconds(2) {
                self.shown = true
                unsafe gtk_widget_set_opacity(self.window.pointer, 1)
            }
            if let state, state != self.state {
                self.state = state
                self.render()
            }
            if state?.showSetup == true {
                self.openSetup()
                self.client.act(.setupShown)
            }
            let milliseconds: UInt32 = self.shown ? 1000 : 50
            let again = unsafe Unmanaged.passRetained(Gtk.Handler { [weak self] in self?.refresh() }).toOpaque()
            let callback: @convention(c) (UnsafeMutableRawPointer?) -> gboolean = { data in
                guard let data = unsafe data else { return 0 }
                unsafe Unmanaged<Gtk.Handler>.fromOpaque(data).takeRetainedValue().run()
                return 0
            }
            unsafe g_timeout_add(milliseconds, callback, again)
        }
    }

    func act(_ action: TowerActionMethod.Action, key: String? = nil) {
        client.act(action, key: key) { [weak self] in self?.refresh() }
    }

    func render() {
        guard let state else { return }
        Gtk.empty(content)
        Gtk.empty(footer)
        let driving = state.sessions.filter { !$0.stopped }.count
        let status = state.allStopped ? "Stopped" : driving == 0 ? "Idle" : "● \(driving) driving"
        unsafe gtk_label_set_text(pill.opaque, status)
        for name in ["driving", "stopped"] { unsafe gtk_widget_remove_css_class(pill.pointer, name) }
        if state.allStopped { Gtk.style(pill, ["stopped"]) } else if driving > 0 { Gtk.style(pill, ["driving"]) }
        for request in state.requests { Gtk.append(content, pairingCard(request)) }
        if let rules = state.rules, rules.dryRun {
            Gtk.append(content, DryRun.card { [weak self] in self?.client.set(DryRun.off(rules)) { [weak self] in self?.refresh() } })
        }
        sessions.update(state.sessions, stopped: state.stopped)
        Gtk.append(content, sessions.widget)
        Gtk.show(sessions.widget, !state.sessions.isEmpty || !state.stopped.isEmpty)
        Gtk.append(content, readiness(state))
        if !state.recent.isEmpty {
            Gtk.append(content, Gtk.separator(), Gtk.label("Recent activity", classes: ["tower-section"]))
            for entry in state.recent {
                Gtk.append(content, Gtk.label("\(entry.agent) · \(entry.summary) · \(PageTexts.ago(entry.secondsAgo))", classes: ["tower-dim"], ellipsize: true))
            }
        }
        let shortcut = state.stopShortcut.map { "    \($0)" } ?? ""
        let button = state.allStopped || !state.stopped.isEmpty
            ? Gtk.button("Resume all agents", classes: ["tower-wide"]) { [weak self] in self?.act(.resumeAll) }
            : Gtk.button("Stop all agents\(shortcut)", classes: ["tower-stop", "tower-wide"]) { [weak self] in self?.act(.stopAll) }
        if state.talk?.isOn == true, state.talk?.unavailable == nil {
            let keys = state.talk?.keys.map { "    \($0)" } ?? ""
            Gtk.append(footer, Gtk.button("Ask \(HarnessProduct.displayName)\(keys)", classes: ["tower-wide", "tower-ask"]) { [weak self] in
                guard let self else { return }
                self.client.talk(.init(token: self.client.token, opens: true)) { [weak self] in self?.askProblem = $0 }
            })
            if let askProblem { Gtk.append(footer, Gtk.label(askProblem, classes: ["tower-warning"], wrap: true)) }
        }
        let open = Gtk.button("Open \(state.appName)", classes: ["flat", "tower-open"]) { [weak self] in self?.openWindow() }
        Gtk.append(footer, button, open)
    }

    /// Opens the app's window, at `page` when one is given, and closes the panel, which would lie over it.
    private func openWindow(at page: TowerPage? = nil) {
        client.act(.openWindow, key: page?.rawValue) { [window] in unsafe gtk_window_close(window.cast()) }
    }

    func pairingCard(_ request: TowerState.Request) -> Widget {
        let card = Gtk.box(vertical: true, spacing: 6, classes: ["card", "tower-card", "tower-pairing"])
        let place = request.folder.map { " · \($0)" } ?? ""
        Gtk.append(card, Gtk.label("Allow \(request.name)\(place)?", classes: ["tower-title"], wrap: true))
        Gtk.append(card, Gtk.label("It wants to see and operate your apps and devices.", classes: ["tower-dim"], wrap: true))
        Gtk.append(card, Gtk.label("Started from \(request.chain.joined(separator: " ← "))", classes: ["tower-dim", "tower-mono"], wrap: true))
        let buttons = Gtk.box(vertical: false, spacing: 6)
        Gtk.append(buttons,
                   Gtk.button("Deny") { [weak self] in self?.act(.deny, key: request.id) },
                   Gtk.spacer(),
                   Gtk.button("This session only") { [weak self] in self?.act(.allowSession, key: request.id) },
                   Gtk.button("Allow", classes: ["tower-stop"]) { [weak self] in self?.act(.allow, key: request.id) })
        Gtk.append(card, buttons)
        return card
    }

    func readiness(_ state: TowerState) -> Widget {
        let row = Gtk.box(vertical: false, spacing: 8, classes: ["tower-readiness"])
        if state.missing.isEmpty {
            let paired = state.paired.count
            Gtk.append(row, Gtk.label("Ready · \(paired) paired agent\(paired == 1 ? "" : "s")", classes: ["tower-dim"]))
        } else {
            Gtk.append(row, Gtk.label("Missing: \(state.missing.map(\.name).joined(separator: ", "))", classes: ["tower-warning"], wrap: true))
            Gtk.append(row, Gtk.spacer(), Gtk.button("Set up…", classes: ["tower-small"]) { [weak self] in self?.openSetup() })
        }
        return row
    }

    static let css = """
        .tower-root { min-width: 340px; }
        .tower-title { font-weight: 700; }
        .tower-pill { border-radius: 999px; padding: 2px 10px; font-size: 0.85em; font-weight: 600; background: alpha(currentColor, 0.08); }
        .tower-pill.driving { background: #FF450F; color: white; }
        .tower-pill.stopped { background: alpha(#FF450F, 0.18); color: #D93100; }
        .tower-card { padding: 12px; border-radius: 12px; }
        .tower-card.acting { box-shadow: inset 0 0 0 2px #FF450F; }
        .tower-row { padding: 8px 12px; border-radius: 12px; }
        .tower-dim { opacity: 0.65; font-size: 0.9em; }
        .tower-mono { font-family: monospace; font-size: 0.8em; }
        .tower-warning { color: #D93100; font-weight: 600; }
        .tower-section { font-size: 0.8em; font-weight: 700; opacity: 0.55; margin-top: 4px; }
        button.tower-stop { background: #D93100; color: white; }
        button.tower-ask { margin-bottom: 8px; }
        button.tower-open { margin-top: 6px; font-weight: 400; }
        button.tower-wide { padding: 10px; border-radius: 10px; font-weight: 600; }
        button.tower-small { padding: 2px 12px; min-height: 26px; border-radius: 999px; font-size: 0.9em; }
        """
}
