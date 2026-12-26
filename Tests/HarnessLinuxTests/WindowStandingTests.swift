import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct WindowStandingTests {
    private func window(_ id: Int, title: String = "Fixture", pid: Int32 = 7, x: Double = 0, focused: Bool = false, minimized: Bool = false) -> CompositorWindow {
        CompositorWindow(
            id: id, pid: pid, title: title, appID: pid == 7 ? "fixture" : "org.gnome.Nautilus", frame: CGRect(x: x, y: 0, width: 400, height: 300),
            focused: focused, visible: !minimized, minimized: minimized
        )
    }

    private func info(_ placed: CompositorWindow) -> WindowInfo {
        LinuxDesktop.info(
            WindowInfo(
                id: 42, app: AppRef(name: "fixture", bundleIdentifier: nil, pid: 7), title: placed.title, frame: Rect(x: 0, y: 0, width: 0, height: 0),
                onScreen: false, minimized: false, focused: false, main: false, subrole: nil, hasSheet: false
            ),
            placedAs: placed
        )
    }

    private func effect(_ action: WindowActionMethod.Action, x: Double? = nil, before: CompositorWindow, now: CompositorWindow?, fullScreen: Bool? = nil) -> String {
        var params = WindowActionMethod.Params(target: Target(app: "fixture"), action: action)
        params.x = x
        params.y = x.map { _ in 0 }
        return ActionEffect.window(params, before: info(before), now: now.map(info), fullScreen: fullScreen).effect
    }

    @Test func aWindowIsFoundByItsIdentity() {
        let moved = window(1, x: 50)
        #expect(WindowStanding(of: window(1), in: [window(2), moved]) == .there(moved))
        #expect(WindowStanding(of: window(1), in: [window(2)]) == .gone)
        #expect(WindowStanding(of: window(1), in: [window(2)]).window == nil)
        #expect(WindowStanding(of: window(1), in: nil) == .unknown)
        var keyed = window(1)
        keyed.key = "a"
        #expect(WindowStanding(of: window(1), in: [keyed]) == .gone)
    }

    @Test func aClosedWindowIsConfirmedThoughAnotherOfTheAppIsLeft() {
        let now = WindowStanding(of: window(1), in: [window(2)]).window
        #expect(effect(.close, before: window(1), now: now) == "confirmed")
        #expect(effect(.close, before: window(1), now: window(1)) == "noChange")
    }

    @Test func whatTheCompositorShowsDecidesTheEffect() {
        #expect(effect(.move, x: 50, before: window(1), now: window(1, x: 50)) == "confirmed")
        #expect(effect(.move, x: 50, before: window(1), now: window(1)) == "noChange")
        #expect(effect(.minimize, before: window(1), now: window(1, minimized: true)) == "confirmed")
        #expect(effect(.minimize, before: window(1), now: window(1)) == "noChange")
        #expect(effect(.fullscreen, before: window(1), now: window(1), fullScreen: true) == "confirmed")
        #expect(effect(.fullscreen, before: window(1), now: window(1)) == "unverifiable")
    }

    @Test func aWindowMissingFromOneListIsLookedForAgainWhileItsAppHasIt() async {
        var lists: [[CompositorWindow]] = [[], [window(1)]]
        #expect(await WindowStanding.look(for: window(1), list: { lists.removeFirst() }, isListed: { true }, sleep: { _ in }) == .there(window(1)))
        var looks = 0
        #expect(await WindowStanding.look(for: window(1), list: { looks += 1; return [] }, isListed: { false }, sleep: { _ in }) == .gone)
        #expect(looks == 1)
        #expect(await WindowStanding.look(for: window(1), list: { looks += 1; return [] }, isListed: { true }, sleep: { _ in }) == .gone)
        #expect(looks == 4)
    }

    @Test func aWindowThatComesForwardIsSeenAtOnceOrSoon() async {
        var waited = Duration.zero
        #expect(await WindowStanding.watchFront(window(1), list: { [window(1, focused: true)] }, sleep: { waited += $0 }) == .asked)
        #expect(waited == .zero)
        let front = await WindowStanding.watchFront(
            window(1), list: { [window(1, focused: waited >= .milliseconds(150)), window(2, focused: waited < .milliseconds(150))] },
            sleep: { waited += $0 }
        )
        #expect(front == .asked && waited == .milliseconds(150))
    }

    @Test func oneThatDoesNotIsReportedWithWhatIsInFront() async {
        var waited = Duration.zero
        let sheet = window(2, title: "Sheet", focused: true)
        #expect(await WindowStanding.watchFront(window(1), list: { [window(1), sheet] }, sleep: { waited += $0 }) == .other(sheet))
        #expect(waited == .milliseconds(500))
        #expect(await WindowStanding.watchFront(window(1), list: { [window(1)] }, sleep: { _ in }) == .other(nil))
        #expect(await WindowStanding.watchFront(window(1), list: { nil }, sleep: { _ in }) == .unknown)
        #expect(WindowStanding.describe(front: sheet, insteadOf: window(1)) == "its window “Sheet” is in front")
        #expect(WindowStanding.describe(front: window(3, pid: 9), insteadOf: window(1)) == "org.gnome.Nautilus is in front")
        #expect(WindowStanding.describe(front: nil, insteadOf: window(1)) == "no window has the focus")
    }

    private func item(_ path: String, name: String, role: UInt32 = 23, states: [ATSPIState] = [.showing]) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: ATSPI.root, index: 0, childCount: 0, interfaces: [], name: name, role: role, description: "",
            states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: nil
        )
    }

    private func dialog(_ front: CompositorWindow, in items: [ATSPIItem], others: [CompositorWindow] = []) -> String? {
        WindowStanding.dialog(front, insteadOf: window(1), at: "/w1", in: [item("/w1", name: "Fixture")] + items, listed: [window(1), front] + others)
    }

    @Test func theAppsOwnDialogOrModalWindowMayHoldTheFocus() {
        let sheet = window(2, title: "Sheet", focused: true)
        #expect(dialog(sheet, in: [item("/w2", name: "Sheet", role: 16)]) == "“Sheet”")
        #expect(dialog(sheet, in: [item("/w2", name: "Sheet", role: 2)]) == "“Sheet”")
        #expect(dialog(sheet, in: [item("/w2", name: "Sheet", states: [.showing, .modal])]) == "“Sheet”")
        #expect(dialog(window(2, title: "Save?", focused: true), in: [item("/w2", name: "", role: 16)]) == "“Save?”")
        #expect(dialog(window(2, title: "", focused: true), in: [item("/w2", name: "", role: 16)]) == "dialog")
    }

    @Test func anyOtherWindowInFrontIsNotTheAppsDialog() {
        let second = window(2, title: "Second", focused: true)
        #expect(dialog(second, in: [item("/w2", name: "Second")]) == nil)
        #expect(dialog(second, in: [item("/w2", name: "Second"), item("/w3", name: "Closed", role: 16, states: [])]) == nil)
        #expect(dialog(window(2, title: "Sheet", pid: 9, focused: true), in: [item("/w2", name: "Sheet", role: 16)]) == nil)
        #expect(dialog(window(1, focused: true), in: [item("/w2", name: "Sheet", role: 16)]) == nil)
        #expect(dialog(second, in: []) == nil)
    }

    @Test func aDialogBehindAPlainWindowIsNotTakenForIt() {
        let second = window(2, title: "Second", focused: true)
        let items = [item("/w2", name: "Second"), item("/w3", name: "Sheet", role: 16)]
        #expect(dialog(second, in: items, others: [window(3, title: "Sheet")]) == nil)
    }
}
