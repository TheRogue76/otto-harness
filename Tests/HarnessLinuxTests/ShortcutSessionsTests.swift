import Foundation
import HarnessDBus
@testable import HarnessLinux
import HarnessProtocol
import Testing

struct ShortcutSessionsTests {
    private let first = "/org/freedesktop/portal/desktop/session/1_56/harness2813955539"
    private let second = "/org/freedesktop/portal/desktop/session/1_204/harness7"

    /// Runs `body` with the path of a file in a new folder, which goes afterwards.
    private func withFile(_ body: (String) throws -> Void) rethrows {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sessions-\(UUID())").path
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try body("\(folder)/otto/sessions")
    }

    @Test func onlyOttosSessionsCount() {
        #expect(ShortcutSessions.isOurs(first) && ShortcutSessions.isOurs(second))
        #expect(ShortcutSessions.isOurs("/org/freedesktop/portal/desktop/session/1_5/\(ShortcutSessions.token())"))
        for other in [
            "", "/", "/org/freedesktop/portal/desktop", "/org/freedesktop/portal/desktop/session/1_56/gtk12", "/org/freedesktop/portal/desktop/session/1_56/harness",
            "/org/freedesktop/portal/desktop/session/1_56/harness12x", "/org/freedesktop/portal/desktop/session/1_56/harness12/more",
            "/org/freedesktop/portal/desktop/session/a_b/harness12", "/org/freedesktop/portal/desktop/session/harness12",
            "/org/freedesktop/portal/desktop/request/1_56/harness12", " \(first)", "\(first) ", "\(first)\n", "\(first)\(first)",
            "/org/freedesktop/portal/desktop/session/1_56/harness99999999999", "/org/freedesktop/portal/desktop/session/1_56/harness١٢",
        ] { #expect(!ShortcutSessions.isOurs(other), "\(other)") }
    }

    @Test func readsTheLinesThatAreSessionsAndNoOthers() {
        #expect(ShortcutSessions.handles(in: Data("\(first)\n\(second)\n".utf8)) == [first, second])
        #expect(ShortcutSessions.handles(in: Data("\n\(first)\nrubbish\n\(first)\n/org/example/Other\n\(second)".utf8)) == [first, second])
        #expect(ShortcutSessions.handles(in: Data([0xFF, 0x00, 0xFE, 0x0A]) + Data(first.utf8)) == [first])
        #expect(ShortcutSessions.handles(in: Data()) == [])
        let many = (1...50).map { "/org/freedesktop/portal/desktop/session/1_\($0)/harness\($0)" }
        #expect(ShortcutSessions.handles(in: Data(many.joined(separator: "\n").utf8)) == Array(many.suffix(ShortcutSessions.most)))
    }

    @Test func theNextHelperFindsWhatWasLeft() throws {
        try withFile { path in
            var sessions = ShortcutSessions(path: path)
            #expect(sessions.handles == [])
            sessions.add(first)
            sessions.add(second)
            sessions.add(first)
            sessions.add("/org/example/Other")
            #expect(ShortcutSessions(path: path).handles == [first, second])
            let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
            #expect(mode == 0o600)
            sessions.remove(first)
            #expect(ShortcutSessions(path: path).handles == [second])
            sessions.remove(second)
            #expect(!FileManager.default.fileExists(atPath: path))
        }
    }

    @Test func aFileThatIsNoUseIsPassedOverAndReplaced() throws {
        try withFile { path in
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(repeating: 0x41, count: 100_000).write(to: URL(fileURLWithPath: path))
            var sessions = ShortcutSessions(path: path)
            #expect(sessions.handles == [])
            sessions.add(first)
            #expect(ShortcutSessions(path: path).handles == [first])
        }
    }

    @Test func aFolderInItsPlaceIsLeftAlone() throws {
        try withFile { path in
            try FileManager.default.createDirectory(atPath: "\(path)/kept", withIntermediateDirectories: true)
            var sessions = ShortcutSessions(path: path)
            sessions.add(first)
            #expect(sessions.handles == [first])
            sessions.remove(first)
            #expect(FileManager.default.fileExists(atPath: "\(path)/kept"))
        }
    }

    @Test func theReleaseAndDevBuildsKeepTheirsApart() async {
        var paths: Set<String> = []
        for variant in HarnessVariant.allCases {
            let shortcuts = LinuxShortcuts()
            await shortcuts.configure(appID: variant.linuxAppID, appName: "Otto", command: "otto")
            paths.insert(await shortcuts.statePath("shortcut-sessions"))
        }
        #expect(paths.count == HarnessVariant.allCases.count)
    }

    @Test func aSessionIsForgottenOnlyWhenItIsCertainlyGone() {
        for name in ["UnknownObject", "UnknownMethod", "ServiceUnknown"] {
            #expect(LinuxShortcuts.closing(after: DBusError.failed(name: "org.freedesktop.DBus.Error.\(name)", message: "")) == .unknown)
        }
        #expect(LinuxShortcuts.closing(after: DBusError.failed(name: "org.freedesktop.DBus.Error.AccessDenied", message: "")) == .unanswered)
        #expect(LinuxShortcuts.closing(after: DBusError.failed(name: "org.freedesktop.DBus.Error.NoReply", message: "")) == .unanswered)
        #expect(LinuxShortcuts.closing(after: DBusError.timedOut) == .unanswered)
        #expect(LinuxShortcuts.closing(after: DBusError.closed) == .unanswered)
    }
}
