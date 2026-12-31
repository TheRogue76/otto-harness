import Foundation
import Testing
@testable import HarnessLinux

struct UnlistedWindowsTests {
    private func window(_ id: Int, pid: Int32, _ title: String, appID: String? = nil, focused: Bool = false, minimized: Bool = false) -> CompositorWindow {
        var window = CompositorWindow(id: id, pid: pid, title: title, appID: appID, frame: CGRect(x: 0, y: 0, width: 300, height: 200), focused: focused, visible: true)
        window.minimized = minimized
        return window
    }

    private func app(_ pid: Int32, _ name: String) -> ATSPIApp { ATSPIApp(bus: ":1.\(pid)", name: name, pid: pid) }

    private func frame(_ title: String) -> ATSPIItem {
        ATSPIItem(
            path: "/w", parent: ATSPI.root, index: 0, childCount: 0, interfaces: [], name: title, role: 23, description: "",
            states: ATSPIStates(bits: 1 << ATSPIState.showing.rawValue), children: nil
        )
    }

    @Test func aStandInHasABusNameOfItsOwn() {
        #expect(UnlistedWindows.pid(of: UnlistedWindows.bus(of: 42)) == 42)
        #expect(UnlistedWindows.pid(of: ":1.42") == nil)
    }

    @Test func itsItemsAreItsWindowsWithNothingInThem() {
        let items = UnlistedWindows.items(of: 7, in: [window(1, pid: 7, "Trail", focused: true), window(2, pid: 8, "Lake"), window(3, pid: 7, "Notes", minimized: true)])
        let windows = items.filter(AppWindows.isWindow)
        #expect(windows.map(\.name) == ["Trail", "Notes"])
        #expect(windows[0].states.contains(.active) && windows[0].states.contains(.showing))
        #expect(windows[1].states.contains(.iconified) && !windows[1].states.contains(.showing))
        #expect(items.count == 3 && ATSPI.incomplete(items).isEmpty)
    }

    @Test func anAppThatPublishesNoWindowIsListedWithTheCompositors() {
        let listed = [(app: app(7, "trail-desktop"), windows: [ATSPIItem]()), (app: app(8, "Lake"), windows: [frame("Lake")]), (app: app(9, "portal"), windows: [])]
        let all = UnlistedWindows.completed(listed, with: [window(1, pid: 7, "Trail"), window(2, pid: 8, "Lake")], isWhole: true)
        #expect(all.map(\.app.name) == ["trail-desktop", "Lake", "portal"])
        #expect(all.map(\.app.bus) == [UnlistedWindows.bus(of: 7), ":1.8", ":1.9"])
        #expect(all.map(\.windows.count) == [1, 1, 0])
    }

    @Test func anAppThatIsNotOnTheBusIsListedOnce() {
        let windows = [window(1, pid: 7, "One", appID: "org.example.Trail"), window(2, pid: 7, "Two", appID: "org.example.Trail")]
        let others = UnlistedWindows.apps(besides: [app(8, "Lake")], windows: windows, installed: InstalledApps(environment: [:]), program: { _ in nil })
        #expect(others == [ATSPIApp(bus: UnlistedWindows.bus(of: 7), name: "org.example.Trail", pid: 7)])
        #expect(UnlistedWindows.completed([], with: windows, isWhole: false).isEmpty)
        #expect(UnlistedWindows.completed([], with: windows, isWhole: true).map(\.windows.count) == [2])
    }

    @Test func aSandboxedAppWithAnotherProcessOnTheBusIsNotListedTwice() {
        let all = UnlistedWindows.completed([(app: app(70, "Trail"), windows: [frame("Trail Maps")])], with: [window(1, pid: 7, "Trail Maps")], isWhole: true)
        #expect(all.map(\.app.pid) == [70])
    }

    @Test func aProcessWithTwoEntriesGetsOneStandIn() {
        let listed = [(app: app(7, "trail"), windows: [ATSPIItem]()), (app: ATSPIApp(bus: ":1.99", name: "Trail", pid: 7), windows: [ATSPIItem]())]
        #expect(UnlistedWindows.completed(listed, with: [window(1, pid: 7, "Trail")], isWhole: true).map(\.windows.count) == [1, 0])
    }

    @Test func whatIsStartedPublishesItsWindowsUnlessToldNotTo() {
        let name = "QT_LINUX_ACCESSIBILITY_ALWAYS_ON"
        #expect(UnlistedWindows.launchEnvironment(["A": "2"], own: ["A": "1", "B": "1"]) == ["A": "2", "B": "1", name: "1"])
        #expect(UnlistedWindows.launchEnvironment([:], own: [name: "0"])[name] == "0")
        #expect(UnlistedWindows.launchEnvironment([name: "0"], own: [:])[name] == "0")
    }
}
