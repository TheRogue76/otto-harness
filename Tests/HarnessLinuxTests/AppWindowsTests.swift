import Foundation
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct AppWindowsTests {
    private static let bus = ":1.42"

    private func states(_ states: ATSPIState...) -> ATSPIStates {
        ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue })
    }

    private func item(
        _ path: String, parent: String, index: Int = 0, role: UInt32 = 39, name: String = "", interfaces: Set<String> = [],
        states: ATSPIStates = ATSPIStates(bits: 1 << ATSPIState.showing.rawValue)
    ) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: index, childCount: 0, interfaces: interfaces, name: name, role: role,
            description: "", states: states, children: nil
        )
    }

    private func id(_ path: String) -> UInt32 { LinuxDesktop.windowID(bus: Self.bus, path: path) }

    private var mainWindow: ATSPIItem { item("/w1", parent: ATSPI.root, role: 23, name: "Fixture", states: states(.showing, .active)) }

    @Test func notesWindowsThatOpenedAndClosed() {
        let sheet = item("/w2", parent: ATSPI.root, index: 1, role: 16, name: "Sheet")
        let about = item("/w3", parent: ATSPI.root, index: 2, role: 16, name: "About")
        let before = AppWindows(items: [mainWindow, about], bus: Self.bus)
        let after = AppWindows(items: [mainWindow, sheet], bus: Self.bus)
        #expect(AppWindows.notices(before: before, after: after, acted: id("/w1")) == [
            Notice(kind: "windowOpened", message: "Opened window \(id("/w2")) “Sheet”."),
            Notice(kind: "windowClosed", message: "Closed window \(id("/w3")) “About”."),
        ])
        #expect(AppWindows.notices(before: before, after: before, acted: id("/w1")).isEmpty)
    }

    @Test func theActedOnWindowClosingIsSaidPlainly() {
        let sheet = item("/w2", parent: ATSPI.root, index: 1, role: 16, name: "Sheet")
        let before = AppWindows(items: [mainWindow, sheet], bus: Self.bus)
        let after = AppWindows(items: [mainWindow], bus: Self.bus)
        #expect(AppWindows.notices(before: before, after: after, acted: id("/w2")) == [Notice(kind: "windowClosed", message: "The window closed.")])
    }

    @Test func leavesOutWhatIsNotAWindowOrIsHidden() {
        let tooltip = item("/t", parent: ATSPI.root, index: 1, role: 23, name: "")
        let toolTipRole = item("/t2", parent: ATSPI.root, index: 2, role: 64, name: "Tip")
        let hidden = item("/w4", parent: ATSPI.root, index: 3, role: 16, name: "Gone", states: ATSPIStates(bits: 0))
        let minimized = item("/w5", parent: ATSPI.root, index: 4, role: 23, name: "Small", states: states(.iconified))
        let nested = item("/w6", parent: "/w1", role: 16, name: "Inside")
        let windows = AppWindows(items: [mainWindow, tooltip, toolTipRole, hidden, minimized, nested], bus: Self.bus)
        #expect(windows.windows.map(\.title) == ["Fixture", "Small"])
        #expect(windows.windows.map(\.id) == [id("/w1"), id("/w5")])
        #expect(AppWindows.shown([mainWindow, tooltip, toolTipRole, hidden, minimized, nested], bus: Self.bus) == [id("/w1"), id("/t"), id("/w5")])
    }

    @Test func findsTheFocusInTheActiveWindow() {
        let field = item("/f1", parent: "/w1", role: 79, states: states(.showing, .focused))
        let dialog = item("/w2", parent: ATSPI.root, index: 1, role: 16, name: "Sheet", states: states(.showing, .active))
        let entry = item("/f2", parent: "/g", role: 79, states: states(.showing, .focused))
        let group = item("/g", parent: "/w2")
        var main = mainWindow
        main.states = states(.showing)
        let windows = AppWindows(items: [main, field, dialog, group, entry], bus: Self.bus)
        #expect(windows.focus == "/f2")
        #expect(windows.focusWindow == "/w2")
        let unsure = AppWindows(items: [main, field, item("/w2", parent: ATSPI.root, index: 1, role: 16, name: "Sheet"), group, entry], bus: Self.bus)
        #expect(unsure.focus == nil)
        let one = AppWindows(items: [main, field], bus: Self.bus)
        #expect(one.focus == "/f1" && one.focusWindow == "/w1")
    }

    @Test func aWindowThatGetsItsTitleCountsAsOpening() {
        let before = AppWindows(items: [mainWindow, item("/w2", parent: ATSPI.root, index: 1, role: 23)], bus: Self.bus)
        let after = AppWindows(items: [mainWindow, item("/w2", parent: ATSPI.root, index: 1, role: 23, name: "Sheet")], bus: Self.bus)
        #expect(AppWindows.notices(before: before, after: after, acted: id("/w1")) == [
            Notice(kind: "windowOpened", message: "Opened window \(id("/w2")) “Sheet”."),
        ])
    }

    @Test func reportsAFocusThatMovedToAnotherWindow() {
        let before = AppWindows(windows: [], focus: "/b", focusWindow: "/w1")
        #expect(AppWindows.movedFocus(before: before, after: AppWindows(windows: [], focus: "/f2", focusWindow: "/w2"), acted: "/w1") == "/f2")
        #expect(AppWindows.movedFocus(before: before, after: AppWindows(windows: [], focus: "/f1", focusWindow: "/w1"), acted: "/w1") == nil)
        #expect(AppWindows.movedFocus(before: AppWindows(windows: [], focus: "/f2", focusWindow: "/w2"),
                                      after: AppWindows(windows: [], focus: "/f2", focusWindow: "/w2"), acted: "/w1") == nil)
        #expect(AppWindows.movedFocus(before: before, after: AppWindows(windows: []), acted: "/w1") == nil)
    }
}

struct SelectionTargetTests {
    private func item(_ path: String, parent: String, index: Int = 0, role: UInt32 = 39, interfaces: Set<String> = []) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: index, childCount: 0, interfaces: interfaces, name: path, role: role,
            description: "", states: ATSPIStates(bits: 0), children: nil
        )
    }

    private let selection: Set<String> = ["org.a11y.atspi.Selection"]

    @Test func selectsTheElementWhenItsParentCan() throws {
        let items = [item("/w", parent: ATSPI.root, role: 23), item("/list", parent: "/w", interfaces: selection), item("/row", parent: "/list", index: 3, role: 32)]
        let found = try #require(LinuxDesktop.selectionTarget(for: items[2], in: items))
        #expect(found.item.path == "/row" && found.container.path == "/list" && found.index == 3)
    }

    @Test func aLabelInARowSelectsTheRow() throws {
        let items = [
            item("/w", parent: ATSPI.root, role: 23), item("/list", parent: "/w", interfaces: selection), item("/row", parent: "/list", index: 2, role: 32),
            item("/box", parent: "/row"), item("/label", parent: "/box", index: 1, role: 29),
        ]
        let found = try #require(LinuxDesktop.selectionTarget(for: items[4], in: items))
        #expect(found.item.path == "/row" && found.container.path == "/list" && found.index == 2)
    }

    @Test func takesThePositionFromAListedParent() throws {
        var list = item("/list", parent: "/w", interfaces: selection)
        list.children = ["/a", "/row"]
        let items = [item("/w", parent: ATSPI.root, role: 23), list, item("/row", parent: "/list", index: -1, role: 32), item("/label", parent: "/row", role: 29)]
        let found = try #require(LinuxDesktop.selectionTarget(for: items[3], in: items))
        #expect(found.item.path == "/row" && found.index == 1)
    }

    @Test func stopsAtTheWindowAndAfterSixAncestors() {
        let flat = [item("/w", parent: ATSPI.root, role: 23), item("/box", parent: "/w"), item("/button", parent: "/box", role: 43)]
        #expect(LinuxDesktop.selectionTarget(for: flat[2], in: flat) == nil)
        var deep = [item("/w", parent: ATSPI.root, role: 23), item("/list", parent: "/w", interfaces: selection), item("/d0", parent: "/list")]
        for level in 1...7 { deep.append(item("/d\(level)", parent: "/d\(level - 1)")) }
        #expect(LinuxDesktop.selectionTarget(for: deep[8], in: deep)?.item.path == "/d0")
        #expect(LinuxDesktop.selectionTarget(for: deep[9], in: deep) == nil)
    }
}
