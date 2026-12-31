import Foundation
import Testing
@testable import HarnessLinux

struct PlainWindowsTests {
    private func item(_ path: String, index: Int = 0, role: UInt32 = 20, name: String = "", parent: String = ATSPI.root, _ states: ATSPIState...) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: index, childCount: 0, interfaces: [], name: name, role: role, description: "",
            states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: nil
        )
    }

    private func placed(_ title: String) -> CompositorWindow {
        CompositorWindow(pid: 7, title: title, frame: CGRect(x: 0, y: 0, width: 300, height: 200), focused: false, visible: true)
    }

    private func windows(_ items: [ATSPIItem], placed: [CompositorWindow]?) -> Set<String> {
        PlainWindows.windows(among: PlainWindows.candidates(in: items), items: items, placed: placed)
    }

    @Test func aPlainWindowBecomesAFrameThatIsAWindow() {
        let items = [item("/w", name: "Trailchat", .showing, .active), item("/w/box", parent: "/w", .showing)]
        let marked = PlainWindows.framed(items, windows: windows(items, placed: [placed("Trailchat")]))
        #expect(marked.map(\.role) == [PlainWindows.frame, PlainWindows.filler])
        #expect(AppWindows(items: marked, bus: ":1.1").windows.map(\.title) == ["Trailchat"])
    }

    @Test func hiddenAndUntitledOnesAndWhatIsInAWindowAreNoCandidates() {
        let items = [
            item("/hidden", name: "Helper"), item("/untitled", .showing), item("/inside", name: "Chats", parent: "/w", .showing),
            item("/tip", role: 64, name: "Tip", .showing),
        ]
        #expect(PlainWindows.candidates(in: items).isEmpty)
    }

    @Test func aTooltipTheCompositorHasNoWindowForIsNone() {
        let items = [item("/w", name: "Trailchat", .showing), item("/tip", index: 1, name: "Send a message", .showing)]
        #expect(windows(items, placed: [placed("Trailchat")]) == ["/w"])
    }

    @Test func aTooltipCalledLikeTheWindowIsNone() {
        let tip = item("/tip", index: 0, name: "Trailchat", .showing)
        #expect(windows([tip, item("/w", index: 1, name: "Trailchat", .showing, .active)], placed: [placed("Trailchat")]) == ["/w"])
        #expect(windows([tip, item("/w", index: 1, role: 23, name: "Trailchat", .showing)], placed: [placed("Trailchat")]).isEmpty)
        #expect(windows([item("/w", index: 1, name: "Trailchat", .showing), item("/tip", index: 2, name: "Trailchat", .showing)], placed: [placed("Trailchat")]) == ["/w"])
    }

    @Test func twoWindowsWithOneTitleBothCount() {
        let items = [item("/a", name: "Trailchat", .showing), item("/b", index: 1, name: "Trailchat", .showing)]
        #expect(windows(items, placed: [placed("Trailchat"), placed("Trailchat")]) == ["/a", "/b"])
    }

    @Test func withoutACompositorToAskTheTitledOnesCount() {
        let items = [item("/w", name: "Trailchat", .showing)]
        #expect(windows(items, placed: nil) == ["/w"])
        #expect(windows(items, placed: []) == ["/w"])
    }

    @Test func whatIsInAClosedPlainWindowIsGone() {
        let shown = item("/other", role: 23, name: "Other", .showing)
        let items = [item("/w", name: "Trailchat"), item("/w/button", role: 43, parent: "/w"), shown]
        #expect(ElementStanding(of: "/w/button", in: items) == .gone)
    }
}

struct DoubleAppsTests {
    private let gtk = ATSPIApp(bus: ":1.1", name: "trail", pid: 7), qt = ATSPIApp(bus: ":1.2", name: "Trailchat", pid: 7)
    private let other = ATSPIApp(bus: ":1.3", name: "Notes", pid: 8), unknown = ATSPIApp(bus: ":1.4", name: "Untold", pid: nil)

    @Test func theEntryWithWindowsStandsForTheProcess() {
        let apps = ATSPI.ordered([gtk, other, qt, unknown], showing: [gtk.bus: .nothing, qt.bus: .window])
        #expect(apps == [qt, other, unknown])
    }

    @Test func theEntryWithTheActiveWindowComesFirst() {
        #expect(ATSPI.ordered([gtk, qt], showing: [gtk.bus: .activeWindow, qt.bus: .window]) == [gtk, qt])
        #expect(ATSPI.ordered([gtk, qt], showing: [gtk.bus: .something, qt.bus: .window]) == [qt, gtk])
        #expect(ATSPI.ordered([gtk, qt], showing: [gtk.bus: .window, qt.bus: .window]) == [gtk, qt])
    }

    @Test func anEntryWithADialogComesBeforeTheWindowBehindIt() throws {
        let apps = ATSPI.ordered([qt, gtk], showing: [gtk.bus: .modalWindow, qt.bus: .activeWindow])
        #expect(apps == [gtk, qt])
        #expect(try LinuxDesktop.pick("Trailchat", from: apps) == gtk)
    }

    @Test func appsThatShowNothingStay() {
        #expect(ATSPI.ordered([gtk, qt, other], showing: [gtk.bus: .nothing, qt.bus: .nothing]) == [gtk, qt, other])
    }
}
