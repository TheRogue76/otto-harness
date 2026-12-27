@testable import HarnessLinux
import Testing

struct DesktopPresenceTests {
    @Test(arguments: [LinuxPermissions.Desktop.gnome, .kde]) func needsItsDisplayAndItsKeeper(_ desktop: LinuxPermissions.Desktop) {
        #expect(DesktopPresence.isThere(desktop, displayAnswers: true, keeperRuns: true))
        #expect(!DesktopPresence.isThere(desktop, displayAnswers: false, keeperRuns: true))
        #expect(!DesktopPresence.isThere(desktop, displayAnswers: true, keeperRuns: false))
    }

    @Test(arguments: [LinuxPermissions.Desktop.sway, .other("this desktop")]) func othersNeedOnlyTheirDisplay(_ desktop: LinuxPermissions.Desktop) {
        #expect(DesktopPresence.isThere(desktop, displayAnswers: true, keeperRuns: false))
        #expect(!DesktopPresence.isThere(desktop, displayAnswers: false, keeperRuns: true))
    }

    @Test(arguments: [LinuxPermissions.Desktop.gnome, .kde, .sway]) func whatCantBeToldLocksNobodyOut(_ desktop: LinuxPermissions.Desktop) {
        #expect(DesktopPresence.isThere(desktop, displayAnswers: nil, keeperRuns: nil))
        #expect(DesktopPresence.isThere(desktop, displayAnswers: true, keeperRuns: nil))
    }

    @Test func withoutASessionThereIsNoDesktop() {
        #expect(!DesktopPresence.isThere(.none, displayAnswers: nil, keeperRuns: nil))
        #expect(!DesktopPresence.isThere(.none, displayAnswers: true, keeperRuns: true))
    }
}
