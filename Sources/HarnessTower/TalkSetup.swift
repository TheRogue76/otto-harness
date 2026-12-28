import CGtk
import Foundation
import HarnessClient
import HarnessProtocol

/// A step of the setup for talking to Otto.
enum TalkSetupStep: Int, CaseIterable {
    case voice, thinker, shortcut, tryIt

    /// What the header calls it; the first one is about typing where speaking isn't offered.
    func title(speaks: Bool) -> String {
        switch self {
        case .voice: speaks ? "Voice" : "The bar"
        case .thinker: "Your AI"
        case .shortcut: "Shortcut"
        case .tryIt: "Try it"
        }
    }

    var next: TalkSetupStep? { TalkSetupStep(rawValue: rawValue + 1) }
    var previous: TalkSetupStep? { TalkSetupStep(rawValue: rawValue - 1) }
}

/// The setup for talking to Otto, shown in place of the window's pages: the bar on a practice page, the AI,
/// the keys, and requests to try. Each step can be left, and what was chosen until then stays.
final class TalkSetup {
    let widget: Widget
    private let actions: WindowActions
    private let find: (AIProvider.Tool) -> URL?
    private let leave: () -> Void
    private let names = Gtk.box(vertical: false, spacing: 18)
    private let notNow: Widget
    private let body = Gtk.box(vertical: true)
    private var labels: [Widget] = []
    private var step = TalkSetupStep.voice
    private var shown: (any SetupStepView)?
    private var talk: TowerState.Talk

    /// `find` says where a tool is, and `leave` shows the pages again.
    init(_ talk: TowerState.Talk, _ actions: WindowActions, find: @escaping (AIProvider.Tool) -> URL?, leave: @escaping () -> Void) {
        (self.talk, self.actions, self.find, self.leave) = (talk, actions, find, leave)
        var stop: () -> Void = {}
        notNow = Gtk.button("Not now", classes: ["flat"]) { stop() }
        widget = unsafe Widget(adw_toolbar_view_new()!)
        let header = unsafe Widget(adw_header_bar_new()!)
        let mark = Gtk.box(vertical: false, spacing: 8)
        Gtk.append(mark, Gtk.icon(HarnessProduct.linuxIconName, size: 24), Gtk.label("Talk to \(HarnessProduct.displayName)", classes: ["tower-title"]))
        unsafe adw_header_bar_pack_start(header.opaque, mark.pointer)
        unsafe adw_header_bar_pack_end(header.opaque, notNow.pointer)
        unsafe adw_header_bar_set_title_widget(header.opaque, names.pointer)
        for _ in TalkSetupStep.allCases {
            let label = Gtk.label("")
            labels.append(label)
            Gtk.append(names, label)
        }
        unsafe adw_toolbar_view_add_top_bar(widget.opaque, header.pointer)
        unsafe adw_toolbar_view_set_content(widget.opaque, body.pointer)
        Gtk.margins(body, top: 14, bottom: 24, start: 40, end: 40)
        stop = { [weak self] in self?.go(nil) }
        go(.voice)
    }

    /// Shows another step, or the pages once the setup is left.
    private func go(_ step: TalkSetupStep?) {
        shown?.end()
        shown = nil
        guard let step else { return leave() }
        self.step = step
        Gtk.empty(body)
        let go: (TalkSetupStep?) -> Void = { [weak self] in self?.go($0) }
        let made: any SetupStepView = switch step {
        case .voice: VoiceStep(actions, go)
        case .thinker: ThinkerStep(actions, find, go)
        case .shortcut: ShortcutStep(actions, go)
        case .tryIt: TryStep(actions, go)
        }
        shown = made
        unsafe gtk_widget_set_vexpand(made.widget.pointer, 1)
        Gtk.append(body, made.widget)
        update(talk)
        Gtk.after(80) { [weak self, weak made] in
            if let made, self?.shown === made { made.appear() }
        }
    }

    func update(_ talk: TowerState.Talk) {
        self.talk = talk
        for (each, label) in zip(TalkSetupStep.allCases, labels) {
            let title = each.title(speaks: talk.speech != nil)
            Gtk.set(label, each.rawValue < step.rawValue ? "✓ \(title)" : "\(each.rawValue + 1) \(title)")
            Gtk.mark(label, "otto-good", each.rawValue < step.rawValue)
            Gtk.mark(label, "tower-title", each == step)
            Gtk.mark(label, "tower-dim", each.rawValue > step.rawValue)
        }
        Gtk.show(notNow, step != .tryIt)
        shown?.update(talk)
    }

    /// Ends what the step has begun, when the window goes.
    func end() { shown?.end() }

    /// Takes the shortcut's keys when the desktop has left them to the window; says whether it did.
    func key(_ key: TalkOpenMethod.Key) -> Bool { shown?.key(key) ?? false }
}

/// What a step of the setup shows.
protocol SetupStepView: AnyObject {
    var widget: Widget { get }
    /// The button to the next step.
    var on: Widget { get }
    func update(_ talk: TowerState.Talk)
    func appear()
    func end()
    func key(_ key: TalkOpenMethod.Key) -> Bool
}

extension SetupStepView {
    func appear() { _ = unsafe gtk_widget_grab_focus(on.pointer) }
    func end() {}
    func key(_ key: TalkOpenMethod.Key) -> Bool { false }
}

/// What the steps are made of.
enum SetupParts {
    /// A step's heading and the line under it.
    static func title(_ heading: Widget, _ detail: Widget) -> Widget {
        let words = Gtk.box(vertical: true, spacing: 12)
        Gtk.append(words, heading, detail)
        return words
    }

    static func heading(_ text: String = "") -> Widget { Gtk.label(text, classes: ["otto-setup-heading"], wrap: true) }
    static func detail(_ text: String = "") -> Widget { Gtk.label(text, classes: ["otto-setup-detail"], wrap: true) }

    /// The button that goes on from a step, after `before`.
    static func on(_ step: TalkSetupStep, _ text: String, _ go: @escaping (TalkSetupStep?) -> Void, before: @escaping () -> Void = {}) -> Widget {
        Gtk.button(text, classes: ["suggested-action", "pill"]) {
            before()
            go(step.next)
        }
    }

    /// Back and on, at the bottom of a step.
    static func buttons(_ step: TalkSetupStep, _ on: Widget, _ go: @escaping (TalkSetupStep?) -> Void) -> Widget {
        let line = Gtk.box(vertical: false, spacing: 18)
        Gtk.append(line, Gtk.spacer())
        if let previous = step.previous { Gtk.append(line, Gtk.button("Back", classes: ["flat"]) { go(previous) }) }
        Gtk.append(line, on)
        return line
    }

    /// A line with a green dot before it.
    static func point(_ text: String) -> Widget {
        let line = Gtk.box(vertical: false, spacing: 12)
        let dot = Gtk.box(vertical: false, classes: ["otto-dot"])
        Gtk.middle(dot)
        Gtk.append(line, dot, Gtk.label(text, classes: ["otto-detail"], wrap: true))
        return line
    }

    /// The bar's keys, or those it is asked for with while it has none.
    static func keys(_ talk: TowerState.Talk) -> String { talk.keys ?? talk.suggestedKeys }

    static let css = """
        .otto-setup-heading { font-size: 2.3em; font-weight: 700; }
        .otto-setup-detail { font-size: 1.1em; opacity: 0.8; }
        .otto-keys { font-size: 3.4em; font-weight: 600; }
        button.otto-request { padding: 18px 22px; font-weight: 400; }
        .otto-said { font-size: 1.15em; font-weight: 600; }
        .otto-lines { font-family: monospace; }
        """
}

/// Asking a page that moves to scroll down, with no AI and no account.
private final class VoiceStep: SetupStepView {
    let widget = Gtk.box(vertical: false, spacing: 44)
    private let actions: WindowActions
    private let heading = SetupParts.heading()
    private let detail = SetupParts.detail()
    private let local = SetupParts.point("Your voice becomes text on this computer. Nothing is sent anywhere.")
    private let files: SpeechFiles
    private let scroll: Widget
    private let panel: PracticePanel
    let on: Widget
    private var talk: TowerState.Talk?
    private var hasMoved = false

    init(_ actions: WindowActions, _ go: @escaping (TalkSetupStep?) -> Void) {
        self.actions = actions
        files = SpeechFiles(actions)
        let client = actions.client
        panel = MainActor.assumeIsolated { PracticePanel(client) }
        let side = Gtk.box(vertical: true, spacing: 26)
        unsafe gtk_widget_set_size_request(side.pointer, 380, -1)
        let points = Gtk.box(vertical: true, spacing: 12)
        Gtk.append(points, local, SetupParts.point("Commands like this one need no AI and no account."))
        let middle = Gtk.box(vertical: true, spacing: 22)
        Gtk.append(middle, SetupParts.title(heading, detail), points, files.widget)
        scroll = Gtk.scrolled(middle, maxHeight: 2_000)
        unsafe gtk_widget_set_vexpand(scroll.pointer, 1)
        var before: () -> Void = {}
        on = SetupParts.on(.voice, "Continue", go) { before() }
        Gtk.append(side, scroll, SetupParts.buttons(.voice, on, go))
        let practice = onPanel { UncheckedWidget($0.widget) }.widget
        Gtk.append(widget, side, practice)
        before = { [weak self] in self?.turnOn() }
        let moved = GtkThread<() -> Void> { [weak self] in
            self?.hasMoved = true
            self?.show()
        }
        onPanel { $0.onMove = { moved.value() } }
    }

    /// Does something with the practice page, which is the main actor's, as GTK's thread is.
    private func onPanel<Value: Sendable>(_ work: @MainActor (PracticePanel) -> Value) -> Value {
        let panel = panel
        return withoutActuallyEscaping(work) { work in
            let work = GtkThread(work)
            return MainActor.assumeIsolated { work.value(panel) }
        }
    }

    /// Turns the bar on, and speaking to it when that is ready.
    private func turnOn() {
        let hears = talk?.speech?.standing == .ready
        actions.talk(.init(token: actions.client.token, isOn: true, speaks: talk?.speech == nil ? nil : hears, asksForKeys: false)) { _ in }
    }

    func update(_ talk: TowerState.Talk) {
        self.talk = talk
        let speech = talk.speech
        onPanel { $0.update(speech) }
        Gtk.show(local, speech != nil)
        Gtk.show(files.widget, speech.map { $0.standing != .ready } ?? false)
        if let speech { files.update(speech) }
        show()
    }

    private func show() {
        guard let talk else { return }
        let hears = talk.speech?.standing == .ready
        Gtk.set(heading, hasMoved ? "That's it" : hears ? "Say “Scroll down”" : "Try it")
        Gtk.set(detail, hears ? "Hold \(SetupParts.keys(talk)) and say it. The page on the right moves as you speak." : "Type “scroll down” on the right and press Enter. The page moves.")
    }

    func appear() { onPanel { $0.focus() } }

    func end() { onPanel { $0.end() } }

    func key(_ key: TalkOpenMethod.Key) -> Bool {
        onPanel { key == .pressed ? $0.press() : $0.release() }
        return true
    }
}

/// Carries a widget off the main actor, on the thread both are on.
private struct UncheckedWidget: @unchecked Sendable {
    let widget: Widget
    init(_ widget: Widget) { self.widget = widget }
}

/// Choosing what works out the requests that aren't a simple command.
private final class ThinkerStep: SetupStepView {
    let widget = Gtk.box(vertical: true, spacing: 16)
    private let picker: ProviderPicker
    private let actions: WindowActions
    private let find: (AIProvider.Tool) -> URL?
    private let note = PageParts.note("")
    private var hasStarted = false
    let on: Widget

    init(_ actions: WindowActions, _ find: @escaping (AIProvider.Tool) -> URL?, _ go: @escaping (TalkSetupStep?) -> Void) {
        (self.actions, self.find) = (actions, find)
        on = SetupParts.on(.thinker, "Continue", go)
        picker = ProviderPicker(ProviderActions(window: actions, find: find))
        let list = Gtk.scrolled(picker.widget, maxHeight: 2_000)
        Gtk.margins(picker.widget, 2)
        unsafe gtk_widget_set_vexpand(list.pointer, 1)
        let line = Gtk.box(vertical: false, spacing: 24)
        Gtk.widen(note)
        Gtk.append(line, note, SetupParts.buttons(.thinker, on, go))
        Gtk.append(widget, SetupParts.title(SetupParts.heading("Who does the thinking?"), SetupParts.detail("Only for requests that aren’t a simple command. You can switch any time.")), list, line)
    }

    func update(_ talk: TowerState.Talk) {
        picker.update(talk)
        Gtk.set(note, TalkTexts.note(talk) { find($0) != nil })
        guard !hasStarted else { return }
        hasStarted = true
        guard talk.provider == nil, talk.thinker == "none", find(.claudeCode) != nil else { return }
        actions.talk(pick: .init(thinker: "claudeCode", provider: AIProvider.claude.rawValue)) { _ in }
    }

    func appear() {
        picker.appear()
        _ = unsafe gtk_widget_grab_focus(on.pointer)
    }
    func end() { picker.clear() }
}

/// The keys that open the bar, which the desktop asks the user about.
private final class ShortcutStep: SetupStepView {
    let widget = Gtk.box(vertical: true, spacing: 24)
    private let actions: WindowActions
    private let detail = SetupParts.detail()
    private let keys = Gtk.label("", classes: ["otto-keys"], xalign: 0.5)
    private let standing = Gtk.label("", classes: ["otto-detail"], wrap: true, xalign: 0.5)
    private let lines = Gtk.label("", classes: ["otto-lines"], wrap: true, xalign: 0.5)
    private let ask: Widget
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private var talk: TowerState.Talk?
    private var isAsking = false
    let on: Widget

    init(_ actions: WindowActions, _ go: @escaping (TalkSetupStep?) -> Void) {
        self.actions = actions
        var press: () -> Void = {}
        on = SetupParts.on(.shortcut, "Continue", go)
        ask = Gtk.button("Set the shortcut", classes: ["suggested-action", "pill"]) { press() }
        unsafe gtk_widget_set_halign(ask.pointer, GTK_ALIGN_CENTER)
        unsafe gtk_label_set_selectable(lines.opaque, 1)
        unsafe gtk_label_set_justify(standing.opaque, GTK_JUSTIFY_CENTER)
        let middle = Gtk.box(vertical: true, spacing: 16)
        unsafe gtk_widget_set_valign(middle.pointer, GTK_ALIGN_CENTER)
        unsafe gtk_widget_set_vexpand(middle.pointer, 1)
        Gtk.append(middle, keys, standing, lines, ask)
        let inset = Gtk.box(vertical: true, classes: ["otto-inset", "otto-even"])
        unsafe gtk_widget_set_vexpand(inset.pointer, 1)
        Gtk.append(inset, middle)
        Gtk.append(widget, SetupParts.title(SetupParts.heading("Which keys?"), detail), inset, problem, SetupParts.buttons(.shortcut, on, go))
        press = { [weak self] in self?.askDesktop() }
    }

    func appear() {
        _ = unsafe gtk_widget_grab_focus(on.pointer)
        unsafe gtk_label_select_region(lines.opaque, 0, 0)
    }

    private func askDesktop() {
        isAsking = true
        show()
        actions.talk(.init(token: actions.client.token, asksForKeys: true)) { [weak self] _ in
            self?.isAsking = false
            self?.show()
        }
    }

    func update(_ talk: TowerState.Talk) {
        self.talk = talk
        show()
    }

    private func show() {
        guard let talk else { return }
        let command = actions.client.variant.commandName
        let (canAsk, hasKeys) = (talk.canAskForKeys != false, talk.keys != nil)
        let speaks = talk.speech?.isOn == true
        Gtk.set(detail, talk.speech?.isAlways == true && speaks ? "Press them to start speaking and again to stop." : speaks ? "Hold them to speak. Press them once to type." : "Press them once and type.")
        Gtk.set(keys, SetupParts.keys(talk))
        Gtk.set(standing, SetupParts.standing(canAsk: canAsk, hasKeys: hasKeys, isSway: Self.isSway, command: command))
        Gtk.set(lines, SpeechTexts.swayLines(command: command, speaks: speaks))
        Gtk.show(lines, !canAsk && Self.isSway)
        Gtk.show(ask, canAsk)
        Gtk.enable(ask, !isAsking)
        unsafe gtk_button_set_label(ask.cast(), isAsking ? "Answer your desktop's question…" : hasKeys ? "Pick other keys" : "Set the shortcut")
        let wrong = canAsk && hasKeys ? talk.shortcutProblem : nil
        Gtk.set(problem, wrong ?? "")
        Gtk.show(problem, wrong != nil)
    }

    private static var isSway: Bool { ProcessInfo.processInfo.environment["SWAYSOCK"] != nil }
}

extension SetupParts {
    /// How the bar's keys stand, and what to do about them.
    static func standing(canAsk: Bool, hasKeys: Bool, isSway: Bool, command: String) -> String {
        if canAsk { return hasKeys ? "✓ Your desktop opens the bar with these keys." : "Your desktop asks you once whether \(HarnessProduct.displayName) may have them, and lets you pick others." }
        if isSway { return "Sway gives apps no shortcuts. Add this to its settings in ~/.config/sway/config, then reload them:" }
        return "This desktop gives apps no shortcuts. In its settings, have a key run \(command) ask."
    }
}

/// A few requests to try, in the bar or with a click.
private final class TryStep: SetupStepView {
    let widget = Gtk.box(vertical: true, spacing: 24)
    private let actions: WindowActions
    private let detail = SetupParts.detail()
    private let list = Gtk.box(vertical: true, spacing: 12)
    private let problem = Gtk.label("", classes: ["tower-warning"], wrap: true)
    private var thinks: Bool?
    let on: Widget

    init(_ actions: WindowActions, _ go: @escaping (TalkSetupStep?) -> Void) {
        self.actions = actions
        on = SetupParts.on(.tryIt, "Done", go)
        let filler = Gtk.box(vertical: true)
        unsafe gtk_widget_set_vexpand(filler.pointer, 1)
        let line = Gtk.box(vertical: false, spacing: 24)
        let note = PageParts.note("\(HarnessProduct.displayName) asks nothing before it acts unless you turn that on under Rules.")
        Gtk.widen(note)
        Gtk.append(line, note, SetupParts.buttons(.tryIt, on, go))
        Gtk.append(widget, SetupParts.title(SetupParts.heading("Try one"), detail), list, problem, filler, line)
        Gtk.show(problem, false)
    }

    func update(_ talk: TowerState.Talk) {
        let keys = SetupParts.keys(talk)
        Gtk.set(detail, talk.keys == nil ? "Click one." : talk.speech?.isOn == true ? "\(talk.speech?.isAlways == true ? "Press" : "Hold") \(keys) and say it, or click it." : "Press \(keys) and type it, or click it.")
        let thinks = talk.thinker != "none"
        guard thinks != self.thinks else { return }
        self.thinks = thinks
        Gtk.empty(list)
        for request in TryRequests.all(browser: DefaultApps.browser, files: DefaultApps.files, maps: DefaultApps.maps, thinks: thinks) {
            let row = Gtk.box(vertical: false, spacing: 12)
            let said = Gtk.label("“\(request.said)”", classes: ["otto-said"], wrap: true)
            Gtk.widen(said)
            Gtk.append(row, said, PageParts.note(request.what))
            let button = unsafe Widget(gtk_button_new()!)
            unsafe gtk_button_set_child(button.cast(), row.pointer)
            Gtk.style(button, ["card", "otto-request"])
            unsafe Gtk.connect(button.raw, "clicked") { [weak self] in self?.ask(request.said) }
            Gtk.append(list, button)
        }
    }

    private func ask(_ request: String) {
        actions.talk(.init(token: actions.client.token, asks: request)) { [weak self] in
            guard let self else { return }
            Gtk.set(self.problem, $0 ?? "")
            Gtk.show(self.problem, $0 != nil)
        }
    }
}

/// The names of the apps the user has for something, as their desktop entries give them.
enum DefaultApps {
    static var browser: String? { unsafe name(of: g_app_info_get_default_for_uri_scheme("https")) }
    static var files: String? { unsafe name(of: g_app_info_get_default_for_type("inode/directory", 0)) }
    static var maps: String? { unsafe name(of: g_app_info_get_default_for_uri_scheme("geo")) }

    private static func name(of app: OpaquePointer?) -> String? {
        guard let app = unsafe app else { return nil }
        defer { unsafe g_object_unref(UnsafeMutableRawPointer(app)) }
        return unsafe g_app_info_get_name(app).map { unsafe String(cString: $0) }
    }
}
