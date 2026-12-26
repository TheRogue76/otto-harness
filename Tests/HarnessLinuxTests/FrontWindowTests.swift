import Foundation
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct FrontWindowTests {
    private func window(_ pid: Int32, appID: String, focused: Bool = false) -> CompositorWindow {
        CompositorWindow(
            id: Int(pid), pid: pid, title: "", appID: appID, frame: CGRect(x: 0, y: 0, width: 100, height: 100), focused: focused, visible: true,
            minimized: false
        )
    }

    @Test func theFrontIsTakenOnceAWindowOfTheBrowserHasIt() {
        let windows = [window(7, appID: "firefox"), window(8, appID: "org.gnome.Calculator", focused: true)]
        #expect(!FrontWindow.isTaken(windows, by: 7))
        #expect(FrontWindow.isTaken([window(7, appID: "firefox", focused: true)], by: 7))
        #expect(!FrontWindow.isTaken([], by: 7))
    }

    @Test func ottosMarkerIsNotTheUsersWindow() {
        #expect(FrontWindow.isMarker(window(9, appID: "\(HarnessProduct.linuxAppID).Marker")))
        #expect(!FrontWindow.isMarker(window(9, appID: HarnessProduct.linuxAppID)))
        #expect(!FrontWindow.isMarker(window(9, appID: "org.example.Marker")))
    }
}
