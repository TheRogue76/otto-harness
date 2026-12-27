import CGtk
import HarnessProtocol

/// How Otto starts and what shows on screen.
final class SettingsPage: Page {
    let widget = PageParts.column()
    private var onScreen = TowerWindowState.OnScreen(outline: true, outlinesReads: false, drivingPanel: true)
    private let login: SwitchRow
    private var outline: SwitchRow?
    private var reads: SwitchRow?
    private var driving: SwitchRow?
    private let note = PageParts.note("")

    init(_ actions: WindowActions) {
        let name = actions.client.variant.appName
        login = SwitchRow("Start at login", "Start \(name) when you log in, so its icon is there from the start.") { actions.act($0 ? .startAtLogin : .dontStartAtLogin) }
        let general = PageParts.rows()
        PageParts.add(login.widget, to: general)
        let quit = Gtk.button("Quit", classes: ["tower-small"]) { actions.act(.quit) }
        PageParts.add(PageParts.row("Quit \(name)", "Agents can’t see or operate your apps until it runs again.", end: quit), to: general)
        let screen = PageParts.rows()
        Gtk.append(widget, PageParts.title("Settings"), PageParts.section("General", general), PageParts.section("On screen", screen, note: note))
        func change(_ body: @escaping (inout TowerWindowState.OnScreen, Bool) -> Void) -> (Bool) -> Void {
            { [weak self] isOn in
                guard let self else { return }
                body(&self.onScreen, isOn)
                actions.changed()
                actions.client.change(self.onScreen)
            }
        }
        let outline = SwitchRow("Window outline", "An orange ring and tab on the window an agent acts in.", change { $0.outline = $1 })
        let reads = SwitchRow("Also when agents read", "Outline windows agents read or capture, too.", change { $0.outlinesReads = $1 })
        let driving = SwitchRow(
            "Driving panel and click ripple", "“Agent is driving” with Pause and Stop, and a ripple where it clicks.", change { $0.drivingPanel = $1 }
        )
        for row in [outline, reads, driving] { PageParts.add(row.widget, to: screen) }
        (self.outline, self.reads, self.driving) = (outline, reads, driving)
    }

    func update(_ state: TowerWindowState) {
        onScreen = state.onScreen
        login.update(isOn: state.tower.startsAtLogin)
        outline?.update(isOn: onScreen.outline)
        reads?.update(isOn: onScreen.outlinesReads, isEnabled: onScreen.outline)
        driving?.update(isOn: onScreen.drivingPanel)
        Gtk.set(note, Self.note(stop: state.tower.stopShortcut))
    }

    /// The line under what shows on screen, with the keys that stop agents when there are any.
    static func note(stop: String?) -> String {
        "These change only what you see; agents can do the same things, and \(stop.map { "\($0) still stops them" } ?? "Stop all agents still stops them")."
    }
}
