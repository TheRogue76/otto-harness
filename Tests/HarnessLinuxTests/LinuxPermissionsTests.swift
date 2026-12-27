import Foundation
import HarnessProtocol
import HarnessDBus
@testable import HarnessLinux
import Synchronization
import Testing

struct LinuxPermissionsTests {
    @Test func tellsDesktopsApartFromTheEnvironment() {
        #expect(LinuxPermissions.Desktop.current([:]) == .none)
        #expect(LinuxPermissions.Desktop.current(["XDG_CURRENT_DESKTOP": "GNOME"]) == .none)
        #expect(LinuxPermissions.Desktop.current(["WAYLAND_DISPLAY": "wayland-0", "XDG_CURRENT_DESKTOP": "ubuntu:GNOME"]) == .gnome)
        #expect(LinuxPermissions.Desktop.current(["WAYLAND_DISPLAY": "wayland-1", "XDG_CURRENT_DESKTOP": "sway"]) == .sway)
        #expect(LinuxPermissions.Desktop.current(["WAYLAND_DISPLAY": "wayland-0", "XDG_CURRENT_DESKTOP": "KDE"]) == .kde)
        #expect(LinuxPermissions.Desktop.current(["WAYLAND_DISPLAY": "wayland-0", "XDG_CURRENT_DESKTOP": "Hyprland"]) == .other("Hyprland"))
        #expect(LinuxPermissions.Desktop.current(["WAYLAND_DISPLAY": "wayland-0"]) == .other("this desktop"))
    }

    @Test func saysWhenGnomeStillRunsTheExtensionFromBeforeAnUpdate() throws {
        let newest = GnomeCompositor.newestExtension
        #expect(GnomeCompositor.isOutdated(newest - 1))
        #expect(!GnomeCompositor.isOutdated(newest))
        #expect(!GnomeCompositor.isOutdated(nil))
        #expect(LinuxPermissions.runningDetail(isOutdated: true).contains("Log out and back in"))
        #expect(LinuxPermissions.runningDetail(isOutdated: false) == "The \(HarnessProduct.displayName) extension is running.")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("packaging/linux/gnome-extension/otto@therogue76.github.io/extension.js"), encoding: .utf8)
        #expect(source.contains(try Regex(#"get Version\(\) \{\s+return \#(newest);"#)))
    }

    @Test func findsTheExtensionInstalledForTheUserOrEveryone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("extension-\(UUID())").path
        defer { try? FileManager.default.removeItem(atPath: root) }
        let environment = ["XDG_DATA_HOME": "\(root)/user", "XDG_DATA_DIRS": "\(root)/local:\(root)/system"]
        #expect(LinuxPermissions.installedCopy(environment: environment) == nil)

        let system = "\(root)/system/gnome-shell/extensions/\(LinuxPermissions.extensionUUID)"
        try FileManager.default.createDirectory(atPath: system, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: "\(system)/metadata.json", contents: Data("{}".utf8))
        #expect(LinuxPermissions.installedCopy(environment: environment) == "\(system)/metadata.json")

        let user = "\(root)/user/gnome-shell/extensions/\(LinuxPermissions.extensionUUID)"
        try FileManager.default.createDirectory(atPath: user, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: "\(user)/metadata.json", contents: Data("{}".utf8))
        #expect(LinuxPermissions.installedCopy(environment: environment) == "\(user)/metadata.json")
    }
}

struct LinuxShortcutsTests {
    @Test func readsTheShortcutsKeysFromThePortalsList() {
        let list = DBusValue.array(element: "(sa{sv})", [
            .structure([.string("other"), .properties(["trigger_description": .string("Ctrl+O")])]),
            .structure([.string("stop-agents"), .properties(["trigger_description": .string("Meta+Ctrl+Alt+.")])]),
            .structure([.string("ask"), .properties(["trigger_description": .string("Press <Control><Alt>space")])]),
        ])
        #expect(LinuxShortcuts.keys(in: list) == [.stop: [ShortcutKeys("Ctrl+Alt+Super+.")], .ask: [ShortcutKeys("Ctrl+Alt+Space")]])
        #expect(LinuxShortcuts.keys(in: .array(element: "(sa{sv})", [])).isEmpty)
        #expect(LinuxShortcuts.keys(in: nil).isEmpty)
    }

    @Test func aShortcutWithoutKeysHasNone() {
        let list = DBusValue.array(element: "(sa{sv})", [
            .structure([.string("stop-agents"), .properties(["trigger_description": .string("")])]),
        ])
        #expect(LinuxShortcuts.keys(in: list, of: [.stop, .ask]) == [.stop: [], .ask: []])
        let undescribed = DBusValue.array(element: "(sa{sv})", [.structure([.string("stop-agents"), .properties([:])])])
        #expect(LinuxShortcuts.keys(in: undescribed) == [.stop: []])
        #expect(LinuxShortcuts.text(of: []) == nil)
    }

    @Test func readsKeysFromAPhraseInAnyLanguage() {
        #expect(LinuxShortcuts.text(of: LinuxShortcuts.keys(described: "Press <Control><Alt>o")) == "Ctrl+Alt+O")
        #expect(LinuxShortcuts.text(of: LinuxShortcuts.keys(described: "Press <Super>o or <Control><Alt>space")) == "Ctrl+Alt+Space or Super+O")
        #expect(LinuxShortcuts.text(of: LinuxShortcuts.keys(described: "<Control><Alt>space drücken")) == "Ctrl+Alt+Space")
        #expect(LinuxShortcuts.text(of: LinuxShortcuts.keys(described: "Ctrl+Alt+Space")) == "Ctrl+Alt+Space")
    }

    @Test func tellsWhatIsWrongWithAShortcut() {
        let notes = GnomeShortcuts.Owner(name: "Notes Quick", keys: [ShortcutKeys("<Alt><Primary>SPACE")])
        #expect(LinuxShortcuts.trouble(with: nil, among: [notes]) == .unbound)
        #expect(LinuxShortcuts.trouble(with: [], among: [notes]) == .keyless)
        #expect(LinuxShortcuts.trouble(with: [ShortcutKeys("<Control><Alt>o")], among: [notes]) == nil)
        #expect(LinuxShortcuts.trouble(with: [ShortcutKeys("<Control><Alt>space")], among: [notes]) == .shared("Notes Quick"))
    }

    @Test func saysHowToPutAShortcutRight() {
        func text(_ trouble: ShortcutTrouble, _ shortcut: LinuxShortcut, _ desktop: LinuxPermissions.Desktop, keys: String? = nil) -> String {
            trouble.text(for: shortcut, keys: keys, on: desktop, command: "otto")
        }
        #expect(text(.shared("Notes Quick"), .ask, .gnome, keys: "Ctrl+Alt+Space")
            == "Notes Quick has Ctrl+Alt+Space too, so the bar may not open. Turn this off and on, then pick other keys in GNOME's dialog.")
        #expect(text(.shared("Notes Quick"), .stop, .gnome, keys: "Ctrl+Alt+Super+.")
            == "Notes Quick has Ctrl+Alt+Super+. too, so they may not stop agents. Add it again, then pick other keys in GNOME's dialog.")
        #expect(text(.keyless, .ask, .gnome) == "GNOME has no keys for it. Turn this off and on, then pick some in GNOME's dialog.")
        #expect(text(.keyless, .ask, .kde) == "KDE has no keys for it, maybe since another app has Ctrl+Alt+Space already. Pick some in System Settings, under Shortcuts.")
        #expect(text(.unavailable, .ask, .sway) == "This desktop hands out no shortcuts; bind a key to otto ask in its settings.")
    }

    @Test func keysHeldDownArePressedOnce() {
        var held = HeldShortcuts()
        let start = ContinuousClock.now
        #expect(held.activated(.ask, at: start) == [.pressed])
        #expect(held.activated(.ask, at: start + .milliseconds(500)) == [])
        for repeated in 1...50 { #expect(held.activated(.ask, at: start + .milliseconds(500 + 30 * repeated)) == []) }
        #expect(held.activated(.stop, at: start + .seconds(2)) == [.pressed])
        #expect(held.deactivated(.ask) == [.released])
        #expect(held.deactivated(.ask) == [])
        #expect(held.activated(.ask, at: start + .seconds(2.1)) == [.pressed])
    }

    @Test func aPressAfterAReleaseThatWasNeverToldCounts() {
        var held = HeldShortcuts()
        let start = ContinuousClock.now
        #expect(held.activated(.ask, at: start) == [.pressed])
        #expect(held.activated(.ask, at: start + .seconds(5)) == [.released, .pressed])
    }

    @Test(arguments: [([true, true, false], true), ([false, true, false], false), ([nil], false), ([true, nil], false)])
    func modifiersThatGoUpEndAPress(told: [Bool?], isLetGo: Bool) async {
        let left = Mutex(told)
        #expect(await LinuxShortcuts.areLetGo(every: .milliseconds(1)) { left.withLock { $0.isEmpty ? nil : $0.removeFirst() } } == isLetGo)
    }

    @Test func modifiersMayBeDownForAMomentAfterAShortcut() {
        var held = HeldShortcuts()
        let start = ContinuousClock.now
        #expect(!held.mayHoldModifiers(at: start, repeats: true))
        _ = held.activated(.ask, at: start)
        #expect(held.mayHoldModifiers(at: start + .seconds(2), repeats: true))
        #expect(!held.mayHoldModifiers(at: start + .seconds(3), repeats: true))
        #expect(held.mayHoldModifiers(at: start + .seconds(60), repeats: false))
        _ = held.deactivated(.ask, at: start + .seconds(4))
        #expect(held.mayHoldModifiers(at: start + .seconds(4.2), repeats: false))
        #expect(!held.mayHoldModifiers(at: start + .seconds(4.5), repeats: false))
    }

    @Test func keysHeldWhenTheDesktopLetsGoAreToldOnce() {
        var held = HeldShortcuts()
        #expect(held.lost() == [])
        #expect(held.activated(.ask) == [.pressed])
        #expect(held.lost() == [.ask])
        #expect(held.lost() == [])
        #expect(held.deactivated(.ask) == [])
        #expect(held.activated(.ask) == [.pressed])
    }

    @Test func saysThatShortcutsAreGoneForNow() {
        let stop = ShortcutTrouble.gone.text(for: .stop, keys: nil, on: .gnome, command: "otto")
        #expect(stop == "GNOME has let go of Otto's shortcuts, so no keys stop agents just now. Otto is adding them again; the button in its panel works all the while.")
        let ask = ShortcutTrouble.gone.text(for: .ask, keys: nil, on: .kde, command: "otto")
        #expect(ask == "KDE has let go of Otto's shortcuts, so the bar's keys do nothing just now. Otto is adding them again.")
    }

    @Test func aPortalWithoutShortcutsSaysWhatTheUserCanDo() {
        let gnome = LinuxPermissions.noPortal(on: .gnome)
        #expect(gnome == "GNOME's portal runs without its shortcuts, so no keys stop agents. Log out and in, or run systemctl --user restart xdg-desktop-portal.")
        #expect(LinuxPermissions.noPortal(on: .other("Cosmic")).hasPrefix("Cosmic has no shortcuts portal; bind"))
    }

    @Test func aDesktopThatTakesTooLongMayStillHaveShortcuts() {
        #expect(LinuxShortcuts.offer(after: DBusError.timedOut) == .silent)
        #expect(LinuxShortcuts.offer(after: DBusError.failed(name: "org.freedesktop.DBus.Error.ServiceUnknown", message: "")) == .no)
        let stop = ShortcutTrouble.silent.text(for: .stop, keys: nil, on: .gnome, command: "otto")
        #expect(stop == "GNOME isn't answering yet, so the stop shortcut may not work. Try again shortly.")
        let ask = ShortcutTrouble.silent.text(for: .ask, keys: nil, on: .kde, command: "otto")
        #expect(ask == "KDE isn't answering yet, so the bar's shortcut may not work. Try again shortly.")
    }

    @Test func aDesktopThatIsSlowOrGoneHasTurnedNothingDown() {
        #expect(LinuxShortcuts.isAnswer(RPCError(code: RPCErrorCode.failed, message: "")))
        #expect(LinuxShortcuts.isAnswer(DBusError.failed(name: "org.freedesktop.DBus.Error.AccessDenied", message: "")))
        for error in [DBusError.timedOut, .closed, .failed(name: "org.freedesktop.DBus.Error.NoReply", message: "")] {
            #expect(!LinuxShortcuts.isAnswer(error))
        }
    }

    @Test func onlyAnAnswerOfTheUserIsARefusal() {
        #expect(LinuxShortcuts.isRefusal(RPCError(code: RPCErrorCode.permissionMissing, message: "")))
        #expect(LinuxShortcuts.isRefusal(DBusError.timedOut))
        #expect(!LinuxShortcuts.isRefusal(DBusError.closed))
        #expect(!LinuxShortcuts.isRefusal(LinuxShortcuts.unready(DBusError.timedOut)))
        #expect(!LinuxShortcuts.isRefusal(RPCError(code: RPCErrorCode.failed, message: "")))
    }

    @Test func writesShortcutsAsPeopleDo() {
        #expect(ShortcutKeys("<Control><Alt><Super>period").text == "Ctrl+Alt+Super+.")
        #expect(ShortcutKeys("CTRL+ALT+LOGO+period").text == "Ctrl+Alt+Super+.")
        #expect(ShortcutKeys("Meta+Ctrl+Alt+.").text == "Super+Ctrl+Alt+.")
        #expect(ShortcutKeys("Ctrl++").text == "Ctrl++")
        #expect(ShortcutKeys("F9").text == "F9")
        #expect(LinuxShortcut.ask.suggestedKeys == "Ctrl+Alt+Space")
    }

    @Test func keysAreTheSameHoweverTheyAreWritten() {
        let keys = ShortcutKeys("<Control><Alt>o")
        for other in ["<Alt><Control>o", "<Primary><Alt>o", "<Ctrl><Alt>O", "CTRL+ALT+o", "Alt+Ctrl+O"] { #expect(ShortcutKeys(other) == keys, "\(other)") }
        for other in ["<Control>o", "<Control><Alt><Shift>o", "<Control><Alt>p", "<Super><Alt>o"] { #expect(ShortcutKeys(other) != keys, "\(other)") }
    }

    @Test func writesAHiddenDesktopEntryOnlyWhereNoneIsInstalled() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("entry-\(UUID())").path
        defer { try? FileManager.default.removeItem(atPath: root) }
        let shortcuts = LinuxShortcuts()
        await shortcuts.configure(appID: "io.example.Harness", appName: "Example Harness", command: "/opt/example/macos-harness")
        let environment = ["XDG_DATA_HOME": "\(root)/user", "XDG_DATA_DIRS": "\(root)/system"]
        #expect(try await shortcuts.installDesktopEntry(environment: environment))
        let written = try String(contentsOfFile: "\(root)/user/applications/io.example.Harness.desktop", encoding: .utf8)
        #expect(written.contains("Name=Example Harness"))
        #expect(written.contains("Exec=/opt/example/macos-harness doctor"))
        #expect(written.contains("NoDisplay=true"))
        #expect(try await !shortcuts.installDesktopEntry(environment: environment))
    }

    @Test func removesTheHiddenDesktopEntryOnlyOnceOneIsInstalled() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("entry-\(UUID())").path
        defer { try? FileManager.default.removeItem(atPath: root) }
        let shortcuts = LinuxShortcuts()
        await shortcuts.configure(appID: "io.example.Harness", appName: "Example Harness", command: "/opt/example/macos-harness")
        let user = "\(root)/user/applications/io.example.Harness.desktop", installed = "\(root)/system/applications/io.example.Harness.desktop"
        let environment = ["XDG_DATA_HOME": "\(root)/user", "XDG_DATA_DIRS": "\(root)/user:\(root)/system"]
        #expect(try await shortcuts.installDesktopEntry(environment: environment))
        #expect(await !shortcuts.removeDesktopEntry(environment: environment))
        try FileManager.default.createDirectory(atPath: "\(root)/system/applications", withIntermediateDirectories: true)
        try Data("[Desktop Entry]\nName=Example Harness\n".utf8).write(to: URL(fileURLWithPath: installed))
        let written = try String(contentsOfFile: user, encoding: .utf8)
        for changed in [written + "Icon=mine\n", written.replacingOccurrences(of: "NoDisplay=true\n", with: ""), written.replacingOccurrences(of: " doctor", with: ""), "\n" + written] {
            try Data(changed.utf8).write(to: URL(fileURLWithPath: user))
            #expect(await !shortcuts.removeDesktopEntry(environment: environment), "\(changed)")
        }
        try Data(written.replacingOccurrences(of: "/opt/example/macos-harness", with: "/home/sam/old bin/otto").utf8).write(to: URL(fileURLWithPath: user))
        #expect(await shortcuts.removeDesktopEntry(environment: environment))
        #expect(!FileManager.default.fileExists(atPath: user))
        #expect(FileManager.default.fileExists(atPath: installed))
        #expect(await !shortcuts.removeDesktopEntry(environment: environment))
    }
}

struct GnomeShortcutsTests {
    @Test func readsTheKeysGnomeKeepsForAnApp() {
        let stored = """
        [('quick', {'description': <'Quick note'>, 'shortcuts': <['<Control><Alt>space']>}), ('list', {'shortcuts': <['<Super>l', '<Control>F9']>, \
        'description': <"Today's list">})]
        """
        #expect(GnomeShortcuts.keys(in: stored) == [ShortcutKeys("<Control><Alt>space"), ShortcutKeys("<Super>l"), ShortcutKeys("<Control>F9")])
    }

    @Test func shortcutsWithoutKeysHaveNone() {
        #expect(GnomeShortcuts.keys(in: "@a(sa{sv}) []").isEmpty)
        #expect(GnomeShortcuts.keys(in: "[('a', {'description': <'A'>}), ('b', {'shortcuts': <@as []>}), ('c', {'shortcuts': <['']>})]").isEmpty)
    }

    @Test func textsThatLookLikeKeysAreNotTakenForThem() {
        let stored = #"[('shortcuts', {'description': <'Say \'shortcuts\': <[\'<Super>x\']>'>, 'shortcuts': <['<Super>y']>})]"#
        #expect(GnomeShortcuts.keys(in: stored) == [ShortcutKeys("<Super>y")])
    }

    @Test func namesOnlyAppsThatAreStillInstalled() {
        let installed = [
            InstalledApp(id: "org.example.NotesQuick", name: "Notes Quick", program: "/usr/bin/notes-quick"),
            InstalledApp(id: "org.example.Gone", name: "Gone", program: ""),
            InstalledApp(id: "sketch_sketch", name: "Sketch", program: "/usr/bin/snap", snap: "sketch"),
        ]
        let ids = GnomeShortcuts.strings(in: "['org.example.NotesQuick', 'org.example.Gone', 'org.example.Removed', 'snap.sketch']")
        #expect(ids.count == 4)
        #expect(GnomeShortcuts.names(of: ids, among: installed).map(\.name) == ["Notes Quick", "Sketch"])
        #expect(GnomeShortcuts.strings(in: "@as []").isEmpty)
    }
}
