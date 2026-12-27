import Foundation
import Glibc
@testable import HarnessLinux
import HarnessProtocol
import Testing

struct DisplaySearchTests {
    private typealias Display = DisplaySearch.Display
    private typealias Keeper = DisplaySearch.Keeper

    private let shell = Keeper(desktop: .gnome, pid: 100, parent: 10)
    private let kwin = Keeper(desktop: .kde, pid: 200, parent: 20)

    private func search(_ displays: [(String, pid_t?)], _ keepers: [Keeper] = []) -> DisplaySearch {
        DisplaySearch(displays: displays.map { Display(name: $0.0, listener: $0.1) }, keepers: keepers)
    }

    @Test func theDesktopsOwnDisplayWinsAmongSeveral() {
        #expect(search([("wayland-0", 7), ("wayland-1", 100)], [shell]).display(for: .gnome) == "wayland-1")
        #expect(search([("wayland-0", 100)], [shell]).display(for: .gnome) == "wayland-0")
    }

    @Test func kwinsWrapperListensInItsPlace() {
        #expect(search([("wayland-0", 20), ("wayland-1", 7)], [kwin]).display(for: .kde) == "wayland-0")
        #expect(search([("wayland-0", 20), ("wayland-1", 200)], [kwin]).display(for: .kde) == "wayland-1")
    }

    @Test func aDisplayOfAnotherProgramIsntTheDesktops() {
        #expect(search([("wayland-1", 7)], [shell]).display(for: .gnome) == nil)
        #expect(search([("wayland-1", nil)], [Keeper(desktop: .gnome, pid: 100, parent: nil)]).display(for: .gnome) == nil)
    }

    @Test func withoutADesktopOnTheBusOnlyOneDisplayIsTaken() {
        #expect(search([("wayland-1", 7)]).display(for: .sway) == "wayland-1")
        #expect(search([("wayland-0", 7), ("wayland-1", 8)]).display(for: .sway) == nil)
        #expect(search([]).display(for: .gnome) == nil)
    }

    @Test func aDesktopInAWindowOfAnotherDoesntTakeItsPlace() {
        let both = search([("wayland-0", 100), ("wayland-1", 200)], [shell, kwin])
        #expect(both.display(for: .gnome) == "wayland-0")
        #expect(both.display(for: .kde) == "wayland-1")
        #expect(both.display(for: .sway) == nil)
    }

    @Test func takesTheDesktopFromTheOneThatRuns() {
        let known = ["WAYLAND_DISPLAY": "wayland-1", "XDG_CURRENT_DESKTOP": "sway", "DISPLAY": ":0"]
        let found = search([("wayland-0", 100)], [shell]).session(from: known)
        #expect(found == ["WAYLAND_DISPLAY": "wayland-0", "XDG_CURRENT_DESKTOP": "GNOME", "DISPLAY": ":0"])
        let named = search([("wayland-0", 100)], [shell]).session(from: ["XDG_CURRENT_DESKTOP": "ubuntu:GNOME"])
        #expect(named == ["WAYLAND_DISPLAY": "wayland-0", "XDG_CURRENT_DESKTOP": "ubuntu:GNOME"])
        #expect(search([], [shell]).session(from: known) == nil)
    }

    @Test func saysWhyNoDisplayWasSettledOn() {
        let several = search([("wayland-0", 7), ("wayland-2", 8)])
        #expect(several.trouble(given: "wayland-1") == "Otto can't tell which display is yours. It was given wayland-1, which isn't there, and wayland-0 and wayland-2 answer.")
        #expect(search([("wayland-0", 7)], [shell]).trouble(given: nil) == "GNOME runs, but Otto can't tell which display is yours. It was given no name, and wayland-0 answers.")
        #expect(search([], [kwin]).trouble(given: "wayland-1") == "KDE runs, but Otto can't tell which display is yours. It was given wayland-1, which isn't there, and no display answers.")
    }

    @Test func saysNothingWhereNothingRunsOrTheDisplayAnswers() {
        #expect(search([]).trouble(given: "wayland-1") == nil)
        #expect(search([("wayland-1", 7)], [shell]).trouble(given: "wayland-1") == nil)
    }

    @Test(arguments: [("wayland-0", true), ("wayland-12", true), ("wayland-0.lock", false), ("wayland-", false), ("pipewire-0", false)])
    func knowsADisplayByItsName(_ name: String, _ isDisplay: Bool) {
        #expect(DisplaySearch.isDisplay(name) == isDisplay)
    }

    @Test func findsOnlySocketsThatAnswer() throws {
        let folder = "/tmp/otto-displays-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let listening = socket(AF_UNIX, POSIX.streamSocket, 0)
        defer { close(listening) }
        #expect(try POSIX.bind(listening, to: LineSocket.makeAddress("\(folder)/wayland-1")) == 0 && listen(listening, 1) == 0)
        #expect(FileManager.default.createFile(atPath: "\(folder)/wayland-0", contents: nil))
        try FileManager.default.createSymbolicLink(atPath: "\(folder)/wayland-2", withDestinationPath: "\(folder)/wayland-1")
        #expect(DisplaySearch.displays(in: folder) == [Display(name: "wayland-1", listener: getpid())])
    }
}
