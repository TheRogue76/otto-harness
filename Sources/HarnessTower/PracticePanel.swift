import CGtk
import Foundation
import HarnessClient
import HarnessProtocol
import Observation

/// The bar on a page of its own that does what is asked at once, for trying it in the setup. Nothing said
/// or typed there goes to the helper or to any app.
@MainActor
final class PracticePanel {
    let widget = Gtk.box(vertical: true, spacing: 16, classes: ["otto-inset"])
    /// Called when the page has moved for the first time.
    var onMove: () -> Void = {}

    private let client: TowerClient
    private let model: TalkModel
    private let pill: BarPill
    private let hold: HoldToSpeak
    private let keeper = SpeechKeeper()
    private let state = Holder()
    private let list: Widget
    private var speech: TowerState.Talk.Speech?
    private var isOver = false
    private var again: Task<Void, Never>?

    /// The page as requests change it.
    @MainActor
    private final class Holder {
        var practice = Practice()
    }

    init(_ client: TowerClient) {
        self.client = client
        let state = state
        model = TalkModel { request, _, _ in await MainActor.run { state.practice.run(request.lines) } }
        pill = BarPill(model)
        hold = HoldToSpeak(model)
        list = unsafe Widget(gtk_scrolled_window_new()!)
        build()
        start()
        watch()
        listenForKeys()
    }

    private func build() {
        unsafe gtk_widget_set_halign(pill.widget.pointer, GTK_ALIGN_CENTER)
        Gtk.style(pill.widget, ["shown"])
        let rows = Gtk.box(vertical: true, spacing: 8)
        for trail in Practice.trails {
            let row = Gtk.box(vertical: false, classes: ["otto-trail"])
            Gtk.append(row, Gtk.label(trail.name), Gtk.spacer(), Gtk.label(trail.length, classes: ["tower-dim"]))
            Gtk.append(rows, row)
        }
        unsafe gtk_scrolled_window_set_policy(list.opaque, GTK_POLICY_NEVER, GTK_POLICY_EXTERNAL)
        unsafe gtk_scrolled_window_set_child(list.opaque, rows.pointer)
        unsafe gtk_widget_set_vexpand(list.pointer, 1)
        unsafe gtk_widget_set_can_target(list.pointer, 0)
        let page = Gtk.box(vertical: true, spacing: 10, classes: ["otto-sheet"])
        Gtk.append(page, Gtk.label("Trails · practice page", classes: ["tower-dim"]), list)
        unsafe gtk_widget_set_vexpand(page.pointer, 1)
        Gtk.append(widget, pill.widget, page)
        Gtk.widen(widget)
        unsafe gtk_widget_set_overflow(widget.pointer, GTK_OVERFLOW_HIDDEN)
    }

    /// Whether the bar on the page can be spoken to.
    var hears: Bool { speech?.standing == .ready }

    /// Follows whether speaking is ready, and with which microphone.
    func update(_ speech: TowerState.Talk.Speech?) {
        self.speech = speech
        pill.canListen = hears
    }

    /// Makes the page and the bar on it ready for a request.
    private func start() {
        model.open(app: "practice", named: "the practice page")
        pill.render(model)
    }

    /// Puts the cursor in the bar.
    func focus() { pill.focus() }

    /// Ends the practice, so that the shortcut opens the bar again.
    func end() {
        guard !isOver else { return }
        isOver = true
        again?.cancel()
        hold.cancel()
        keeper.end()
        model.stop()
        client.practise(isOver: true) { _ in }
    }

    /// Takes the shortcut's keys from the helper, as long as the practice goes on.
    private func listenForKeys() {
        client.practise(isOver: false) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self, !self.isOver else { return }
                switch result?.key {
                case .pressed?: self.press()
                case .released?: self.release()
                case nil: break
                }
                Gtk.after(result == nil ? 1_000 : 1) { [weak self] in MainActor.assumeIsolated { self?.listenForKeys() } }
            }
        }
    }

    /// The shortcut's keys went down, here or as the desktop told the helper.
    func press() {
        guard !isOver, !hold.isDown, !model.isWorking else { return }
        again?.cancel()
        switch model.phase {
        case .waiting, .listening, .choosing: break
        default: start()
        }
        pill.focus()
        guard hears, let speech else { return }
        let listener = SpeechListener(keeper, folder: speech.folder)
        hold.press(listener, from: speech.microphone)
        listener.expect(ExpectedNames.commands)
    }

    /// They came up again.
    func release() { if hold.isDown { _ = hold.letGo() } }

    private func watch() {
        withObservationTracking {
            _ = (model.phase, model.sound, model.tooEarly, model.steps, model.appName, model.text)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.changed()
                self?.watch()
            }
        }
    }

    private func changed() {
        let isNew = pill.render(model)
        scroll()
        if state.practice.hasMoved { onMove() }
        guard isNew, case .done = model.phase else { return }
        again?.cancel()
        again = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let self, !self.isOver, !self.hold.isDown else { return }
            self.start()
            self.pill.focus()
        }
    }

    private var top = 0

    /// Moves the list to where the page is now.
    private func scroll() {
        guard state.practice.top != top, let place = unsafe gtk_scrolled_window_get_vadjustment(list.opaque) else { return }
        top = state.practice.top
        let to = unsafe gtk_adjustment_get_upper(place) * Double(top) / Double(Practice.trails.count)
        let target = unsafe adw_property_animation_target_new(Gtk.cast(place), "value")
        let animation = unsafe adw_timed_animation_new(list.pointer, gtk_adjustment_get_value(place), to, 350, target)
        unsafe adw_animation_play(animation)
        unsafe g_object_unref(UnsafeMutableRawPointer(animation))
    }

    nonisolated static let css = """
        .otto-inset { background-color: alpha(currentColor, 0.06); border-radius: 14px; padding: 18px 22px 0 22px; }
        .otto-inset.otto-even { padding-bottom: 18px; }
        .otto-sheet { background-color: @card_bg_color; border-radius: 12px 12px 0 0; padding: 16px 18px 0 18px; }
        .otto-trail { background-color: alpha(currentColor, 0.06); border-radius: 9px; padding: 10px 14px; }
        """
}
