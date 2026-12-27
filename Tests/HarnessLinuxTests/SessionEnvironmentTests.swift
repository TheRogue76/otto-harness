@testable import HarnessLinux
import Testing

struct SessionEnvironmentTests {
    let before = ["XDG_RUNTIME_DIR": "/run/me", "WAYLAND_DISPLAY": "wayland-0", "SWAYSOCK": "/run/me/sway.1.sock", "PATH": "/bin"]

    @Test func aSessionIsThereWhileItsDisplayAndSwayAnswer() {
        #expect(!SessionEnvironment.hasEnded(before, answers: { _ in true }, exists: { _ in true }))
        #expect(SessionEnvironment.hasEnded(before, answers: { $0 != "/run/me/wayland-0" }, exists: { _ in true }))
        #expect(SessionEnvironment.hasEnded(before, answers: { $0 != "/run/me/sway.1.sock" }, exists: { _ in true }))
        #expect(SessionEnvironment.hasEnded(["XDG_RUNTIME_DIR": "/run/me"], answers: { _ in true }, exists: { _ in true }))
    }

    @Test func aNewKeyToXAppsIsANewSession() {
        let session = ["XDG_RUNTIME_DIR": "/run/me", "WAYLAND_DISPLAY": "wayland-0", "XAUTHORITY": "/run/me/key"]
        #expect(SessionEnvironment.hasEnded(session, answers: { _ in true }, exists: { _ in false }))
        #expect(!SessionEnvironment.hasEnded(session, answers: { _ in true }, exists: { _ in true }))
    }

    @Test func takesOverOnlyWhatASessionHasOfItsOwn() {
        let offered = ["WAYLAND_DISPLAY": "wayland-1", "SWAYSOCK": "/run/me/sway.2.sock", "PATH": "/other"]
        let changes = SessionEnvironment.changes(from: before, to: offered, answers: { _ in true })
        #expect(changes == ["WAYLAND_DISPLAY": "wayland-1", "SWAYSOCK": "/run/me/sway.2.sock"])
    }

    @Test func forgetsASwayThatIsGone() {
        let offered = ["WAYLAND_DISPLAY": "wayland-1", "SWAYSOCK": "/run/me/sway.1.sock", "XDG_CURRENT_DESKTOP": "KDE"]
        let changes = SessionEnvironment.changes(from: before, to: offered, answers: { $0 == "/run/me/wayland-1" })
        #expect(changes == ["WAYLAND_DISPLAY": "wayland-1", "SWAYSOCK": nil, "XDG_CURRENT_DESKTOP": "KDE"])
    }

    @Test func staysWhereItIsWhenTheOtherSessionIsntThereEither() {
        #expect(SessionEnvironment.changes(from: before, to: ["WAYLAND_DISPLAY": "wayland-1"], answers: { _ in false }).isEmpty)
        #expect(SessionEnvironment.changes(from: before, to: [:], answers: { _ in true }).isEmpty)
    }

    @Test func readsVariablesWithSignsInThem() {
        #expect(SessionEnvironment.variables(in: ["A=1", "B=x=y", "C=", "odd"]) == ["A": "1", "B": "x=y", "C": ""])
    }
}
