import Testing
@testable import HarnessLinux

struct ElementStandingTests {
    private func states(_ states: ATSPIState...) -> ATSPIStates {
        ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue })
    }

    private func item(_ path: String, parent: String, role: UInt32 = 39, states: ATSPIStates? = nil) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: 0, childCount: 0, interfaces: [], name: "", role: role, description: "",
            states: states ?? self.states(.showing), children: nil
        )
    }

    private var window: ATSPIItem { item("/w1", parent: ATSPI.root, role: 23) }

    @Test func anElementInAnOpenWindowIsShown() {
        let items = [window, item("/g", parent: "/w1"), item("/b", parent: "/g", role: 43)]
        #expect(ElementStanding(of: "/b", in: items) == .shown(window: window))
        #expect(ElementStanding(of: "/w1", in: items) == .shown(window: window))
    }

    @Test func oneScrolledOutOfViewIsShown() {
        let items = [window, item("/g", parent: "/w1", states: states(.visible)), item("/b", parent: "/g", role: 43, states: states(.visible))]
        #expect(ElementStanding(of: "/b", in: items) == .shown(window: window))
    }

    @Test func oneInAMinimizedWindowOrAPopupOfTheAppIsShown() {
        let minimized = item("/w2", parent: ATSPI.root, role: 23, states: states(.iconified))
        let popup = item("/m", parent: ATSPI.root, role: 33)
        let items = [window, minimized, popup, item("/b", parent: "/w2"), item("/i", parent: "/m", role: 35)]
        #expect(ElementStanding(of: "/b", in: items) == .shown(window: nil))
        #expect(ElementStanding(of: "/i", in: items) == .shown(window: nil))
    }

    @Test func oneWhoseParentsEndNowhereIsGone() {
        let page = item("/page", parent: "/org/a11y/atspi/null", role: 95)
        let items = [window, page, item("/b", parent: "/page", role: 43), item("/loose", parent: "", role: 43)]
        #expect(ElementStanding(of: "/b", in: items) == .gone)
        #expect(ElementStanding(of: "/loose", in: items) == .gone)
        #expect(ElementStanding(of: "/missing", in: items) == .gone)
    }

    @Test func oneInAClosedWindowIsGone() {
        let closed = item("/w2", parent: ATSPI.root, role: 16, states: states())
        #expect(ElementStanding(of: "/b", in: [window, closed, item("/b", parent: "/w2", role: 43)]) == .gone)
        #expect(ElementStanding(of: "/b", in: [closed, item("/b", parent: "/w2", role: 43, states: states())]) == .shown(window: closed))
    }

    @Test func oneInAPageThatIsNotShowingIsGone() {
        let hidden = item("/page", parent: "/w1", role: 95, states: states(.visible))
        #expect(ElementStanding(of: "/b", in: [window, hidden, item("/b", parent: "/page", role: 43, states: states(.visible))]) == .gone)
    }

    @Test func aFrameScrolledOutOfAShowingPageIsStillInIt() {
        let page = item("/page", parent: "/w1", role: 95)
        let frame = item("/frame", parent: "/page", role: 95, states: states(.visible))
        let items = [window, page, frame, item("/b", parent: "/frame", role: 43, states: states(.visible))]
        #expect(ElementStanding(of: "/b", in: items) == .shown(window: window))
    }

    @Test func aDefunctElementIsGone() {
        #expect(ElementStanding(of: "/b", in: [window, item("/b", parent: "/w1", states: states(.showing, .defunct))]) == .gone)
    }

    @Test func aParentTheItemsLackIsAskedAbout() async {
        #expect(ElementStanding(of: "/b", in: [window, item("/b", parent: "/g", role: 43)]) == .unlisted(parent: "/g"))
        let parents: [String: ElementStanding.Above] = [
            "/g": .parent("/w1"), "/w1": .parent(ATSPI.root), "/lost": .parent("/org/a11y/atspi/null"), "/dead": .none, "/slow": .unknown,
            "/loop": .parent("/loop"),
        ]
        let above: (String) async -> ElementStanding.Above = { parents[$0] ?? .none }
        #expect(await ElementStanding.leadsToApp("/g", above: above))
        #expect(await ElementStanding.leadsToApp("/slow", above: above))
        #expect(await ElementStanding.leadsToApp("/loop", above: above))
        #expect(await !ElementStanding.leadsToApp("/lost", above: above))
        #expect(await !ElementStanding.leadsToApp("/dead", above: above))
    }
}
