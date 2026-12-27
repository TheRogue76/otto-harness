import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinux

/// An element of a made-up AT-SPI tree.
private func item(
    _ path: String, in parent: String, _ index: Int = 0, role: UInt32, name: String = "", interfaces: Set<String> = [], _ states: ATSPIState...
) -> ATSPIItem {
    ATSPIItem(
        path: path, parent: parent, index: index, childCount: 0, interfaces: interfaces, name: name, role: role, description: "",
        states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: nil
    )
}

/// A browser's window with two tabs, an address bar, and a page that has a tab and a toolbar of its
/// own.
private let browser = [
    item("/w", in: ATSPI.root, role: 23, name: "Orders - Google Chrome", .showing),
    item("/tabs", in: "/w", 0, role: 38, .showing),
    item("/t1", in: "/tabs", 0, role: 37, name: "Orders - Memory usage - 22.4 MB", .showing, .selected), item("/t2", in: "/tabs", 1, role: 37, .showing),
    item("/bar", in: "/w", 1, role: 63, .showing), item("/group", in: "/bar", role: 39, .showing),
    item("/address", in: "/group", role: 11, interfaces: [LinuxDesktop.Element.editableText], .showing, .editable),
    item("/page", in: "/w", 2, role: 95, .showing), item("/ptab", in: "/page", 0, role: 37, .showing, .selected),
    item("/pbar", in: "/page", 1, role: 63, .showing), item("/pfield", in: "/pbar", role: 79, .showing, .editable),
    item("/editor", in: "/page", 2, role: 79, interfaces: [LinuxDesktop.Element.editableText], .showing, .editable, .multiLine),
]

struct TreeWatchTests {
    @Test func aWindowWithoutATreeIsWaitedForOnceAndSaidOnceItLasts() {
        var watch = TreeWatch()
        let start = ContinuousClock.now
        #expect(watch.next(window: 1, of: ":1.5", now: start) == .wait(.seconds(2)))
        #expect(watch.next(window: 1, of: ":1.5", now: start + .seconds(1)) == .fine)
        #expect(watch.next(window: 1, of: ":1.5", now: start + .seconds(2)) == .say)
        #expect(watch.next(window: 1, of: ":1.5", now: start + .seconds(60)) == .say)
        #expect(watch.next(window: 2, of: ":1.5", now: start) == .wait(.seconds(2)))
    }

    @Test func anAppThatGaveATreeIsWaitedForBriefly() {
        var watch = TreeWatch()
        let start = ContinuousClock.now
        _ = watch.next(window: 1, of: ":1.5", now: start)
        watch.saw(window: 1, of: ":1.5")
        #expect(watch.hasGiven(":1.5") && !watch.hasGiven(":1.6"))
        #expect(watch.next(window: 1, of: ":1.5", now: start + .seconds(9)) == .wait(.milliseconds(500)))
        #expect(watch.next(window: 1, of: ":1.5", now: start + .seconds(10)) == .fine)
        #expect(watch.next(window: 1, of: ":1.5", now: start + .seconds(11)) == .say)
    }

    @Test func onlyAWindowWithNextToNothingIsBare() {
        let bare = [item("/root", in: "", role: 75), item("/w", in: ATSPI.root, role: 23)]
        #expect(HiddenTrees.isBare(bare[1], in: bare))
        #expect(!HiddenTrees.isBare(browser[0], in: browser))
        var second = bare[1]
        second.path = "/w2"
        #expect(HiddenTrees.isBare(second, in: browser + [second]))
    }

    @Test func aProcessStartedWithTheFlagIsKnownHoweverItsArgumentsAreWritten() {
        #expect(HiddenTrees.givesTree(["/opt/chrome", HiddenTrees.flag]))
        #expect(HiddenTrees.givesTree(["/opt/chrome --no-first-run \(HiddenTrees.flag) --user-data-dir=/tmp/a b"]))
        #expect(HiddenTrees.givesTree(["/opt/chrome", HiddenTrees.flag + "=complete"]))
        #expect(!HiddenTrees.givesTree(["/opt/chrome --no-first-run"]) && !HiddenTrees.givesTree([]))
    }

    @Test func browsersAreKnownByTheirExecutable() {
        #expect(LinuxBrowser.engine(of: "/opt/google/chrome/chrome") == .chromium && LinuxBrowser.engine(of: "/snap/firefox/1/firefox") == .gecko)
        #expect(LinuxBrowser.engine(of: "/usr/share/code/code") == nil && LinuxBrowser.engine(of: "") == nil)
    }

    @Test func noMessageAdvisesQuittingABrowser() {
        for (hasGiven, wasAsked) in [(false, false), (true, false), (false, true)] {
            let message = HiddenTrees.missing(of: "Google Chrome", isBrowser: true, hasGiven: hasGiven, wasAsked: wasAsked)
            #expect(!message.contains("quit") && message.contains("work from pictures: see, then click <x>,<y>"))
        }
        #expect(HiddenTrees.missing(of: "Google Chrome", isBrowser: true, hasGiven: false).contains("open <url>"))
        #expect(HiddenTrees.missing(of: "Notes", isBrowser: false, hasGiven: false).contains("ask the user whether it may be quit"))
    }
}

struct WakingTests {
    private let bare = [item("/root", in: "", role: 75), item("/w", in: ATSPI.root, role: 23)]
    /// What the browser has once its toolbar has come, and its page not yet.
    private let toolbar = browser.filter { !$0.path.hasPrefix("/p") && $0.path != "/editor" } + [item("/page", in: "/w", 2, role: 95, .showing)]
        + (0..<6).map { item("/b\($0)", in: "/bar", $0 + 1, role: 43, .showing) }

    /// What comes of waiting for `window` when it's read as each of `reads`, and then as the last.
    private func woken(_ reads: [[ATSPIItem]?], page: Duration = .seconds(5)) async -> (items: Int?, reads: Int) {
        var count = 0
        let items = await HiddenTrees.woken(browser[0], within: .milliseconds(200), page: page) {
            count += 1
            return reads[min(count, reads.count) - 1]
        }
        return (items?.count, count)
    }

    @Test func thePageIsWaitedForAndNotOnlyTheToolbar() async {
        #expect(await woken([bare, toolbar, toolbar, browser]) == (browser.count, 4))
        #expect(await woken([nil, browser]) == (browser.count, 2))
    }

    @Test func aPageThatStaysEmptyAndAWindowThatStaysBareEndTheWait() async {
        #expect(await woken([toolbar], page: .milliseconds(100)).items == toolbar.count)
        #expect(await woken([bare]).items == nil)
    }

    @Test func onlyAWindowWithNothingInItIsAskedForItsTree() {
        #expect(HiddenTrees.isEmpty(bare[1], in: bare))
        #expect(!HiddenTrees.isEmpty(bare[1], in: bare + [item("/ok", in: "/w", role: 43)]))
        #expect(!HiddenTrees.isEmpty(browser[0], in: browser))
    }

    @Test func aPageCountsOnceSomethingIsInIt() {
        #expect(HiddenTrees.hasPage(browser[0], in: browser) && !HiddenTrees.hasPage(browser[0], in: toolbar) && !HiddenTrees.hasPage(bare[1], in: bare))
    }
}

struct BrowserWatchTests {
    private let one = BrowserWatch.Tab(path: "/t1", title: "Orders"), two = BrowserWatch.Tab(path: "/t2", title: "News")
    private let hidden = Notice(kind: "treeHidden", message: "None.")

    /// What a request of the session `owner` is told when it asks `times` times; the request fails
    /// when `fails`.
    private func ask(
        _ watch: BrowserWatch, owner: String = "a", finding: HiddenTrees.Finding = .fine, tab: BrowserWatch.Tab? = nil, times: Int = 1, fails: Bool = false
    ) async -> [String?] {
        let failure = FailureSteps()
        let told = await RequestCaller.$owner.withValue(owner) {
            await RequestCaller.$failure.withValue(failure) {
                var told: [String?] = []
                for _ in 0..<times { told.append(await watch.due(in: 1, finding: finding, tab: tab)?.kind) }
                return told
            }
        }
        if fails { await failure.run() }
        return told
    }

    private func act(_ watch: BrowserWatch, owner: String = "a", leaving tab: BrowserWatch.Tab?) async {
        await RequestCaller.$owner.withValue(owner) { await watch.acted(in: 1, showing: tab) }
    }

    @Test func anotherTabIsToldOnceToTheSessionThatActed() async {
        let watch = BrowserWatch()
        #expect(await ask(watch, tab: two) == [nil])
        await act(watch, leaving: one)
        #expect(await ask(watch, owner: "b", tab: two) == [nil])
        #expect(await ask(watch, tab: two, times: 2) == ["tabChanged", "tabChanged"])
        #expect(await ask(watch, tab: two) == [nil])
    }

    @Test func aFailedRequestLeavesItsNoticeForTheNextWhileItIsSo() async {
        let watch = BrowserWatch()
        await act(watch, leaving: one)
        #expect(await ask(watch, tab: two, fails: true) == ["tabChanged"])
        #expect(await ask(watch, tab: two, fails: true) == ["tabChanged"])
        #expect(await ask(watch, tab: one) == [nil])
        #expect(await ask(watch, finding: .missing(hidden), fails: true) == ["treeHidden"])
        #expect(await ask(watch, finding: .missing(hidden)) == ["treeHidden"])
        #expect(await ask(watch, finding: .missing(hidden)) == [nil])
    }

    @Test func aMissingTreeIsToldAgainAfterItCameAndWent() async {
        let watch = BrowserWatch()
        #expect(await ask(watch, finding: .missing(hidden)) == ["treeHidden"])
        #expect(await ask(watch, finding: .bare) == [nil])
        #expect(await ask(watch, finding: .missing(hidden)) == [nil])
        #expect(await ask(watch, owner: "b", finding: .missing(hidden)) == ["treeHidden"])
        #expect(await ask(watch) == [nil])
        #expect(await ask(watch, finding: .missing(hidden)) == ["treeHidden"])
    }

    @Test func whatOneRequestCouldNotPassOnComesWithTheNext() async {
        let watch = BrowserWatch()
        await RequestCaller.$owner.withValue("a") { await watch.keep(Notice(kind: "treeEnabled", message: "On."), in: 1) }
        #expect(await ask(watch, owner: "b") == [nil])
        #expect(await ask(watch) == ["treeEnabled"])
        #expect(await ask(watch) == [nil])
    }

    @Test func theSameTabOrTheSameTitleIsNoOtherTab() {
        #expect(!BrowserWatch.isAnother(.init(path: "/t1", title: "News"), than: one) && !BrowserWatch.isAnother(.init(path: "/t2", title: "Orders"), than: one))
        #expect(BrowserWatch.isAnother(two, than: one))
        #expect(BrowserWatch.changed(to: two, from: one).message == "The tab showing is “News”, not “Orders” as after your last action in this window.")
    }

    @Test func theShowingTabIsTheBrowsersOwnByItsPagesTitle() {
        #expect(BrowserWatch.showingTab(in: "/w", of: browser) == one)
        #expect(BrowserWatch.showingTab(in: "/other", of: browser) == nil)
        #expect(BrowserWatch.title(ofPageIn: "A - B — Mozilla Firefox") == "A - B" && BrowserWatch.title(ofPageIn: "Mozilla Firefox") == "Mozilla Firefox")
        let both = browser.map { item in
            var item = item
            if item.path == "/t2" { item.states = browser[2].states }
            return item
        }
        #expect(BrowserWatch.showingTab(in: "/w", of: both) == nil)
    }
}

struct LinuxAddressBarTests {
    private func isBar(_ path: String) -> Bool {
        browser.first { $0.path == path }.map { AddressBar.isInBrowsersBar($0, in: "/w", of: browser) } ?? false
    }

    @Test func theBarIsTheBrowsersOwnAndNotAPages() {
        #expect(isBar("/address"))
        #expect(!isBar("/pfield") && !isBar("/editor") && !isBar("/bar"))
    }

    @Test func theNoticeNamesWhatLoadsTheAddress() {
        let notice = AddressBar.notLoaded("example.com", asked: "example.com")
        #expect(notice?.kind == "addressNotLoaded" && notice?.message.contains("key return") == true)
        #expect(notice?.message.contains("launch https://example.com") == true && AddressBar.notLoaded("", asked: "") == nil)
        #expect(AddressBar.refusal(of: "example.com", name: "textfield “Address”").message.contains("launch https://example.com opens"))
    }

    @Test func onlyAnEditorInAPageCanHoldFormatting() {
        let editor = browser[11]
        #expect(FormattedEditor.canHold(editor, in: browser))
        #expect(!FormattedEditor.canHold(browser[6], in: browser) && !FormattedEditor.canHold(browser[10], in: browser))
        let native = [browser[0], item("/view", in: "/w", role: 61, interfaces: [LinuxDesktop.Element.editableText], .showing, .editable, .multiLine)]
        #expect(!FormattedEditor.canHold(native[1], in: native))
    }
}

struct MenuItemClickTests {
    private let items = [
        item("/w", in: ATSPI.root, role: 23, .showing), item("/bar", in: "/w", 0, role: 34, .showing), item("/file", in: "/bar", role: 35, .showing),
        item("/menu", in: "/w", 1, role: 33, .showing), item("/group", in: "/menu", role: 99, .showing), item("/copy", in: "/group", role: 35, .showing),
        item("/page", in: "/w", 2, role: 95, .showing), item("/pmenu", in: "/page", role: 33, .showing), item("/pcopy", in: "/pmenu", role: 35, .showing),
    ]

    private func node(_ path: String, role: String = "AXMenuItem", enabled: Bool = true, actions: [String] = ["AXPress"]) -> RawNode {
        var node = RawNode(key: AnyHashable(ATSPIKey(bus: ":1.5", path: path)), role: role)
        (node.enabled, node.actions) = (enabled, actions)
        return node
    }

    @Test func anItemOfAnOpenMenuIsPressed() {
        #expect(LinuxDesktop.isMenuChoice(node("/copy"), in: items))
        #expect(LinuxDesktop.isMenuChoice(node("/copy", enabled: false, actions: []), in: items))
        #expect(!LinuxDesktop.isMenuChoice(node("/copy", actions: []), in: items))
        #expect(!LinuxDesktop.isMenuChoice(node("/copy", role: "AXButton"), in: items))
        #expect(!LinuxDesktop.isMenuChoice(node("/file"), in: items) && !LinuxDesktop.isMenuChoice(node("/pcopy"), in: items))
    }

    @Test func onlyAPlainClickOnAnElementMayBeAPress() {
        let target = Target(app: "Fixture"), copy = ElementSelector(text: "Copy")
        #expect(LinuxDesktop.mayChooseFromMenu(PointerMethod.Params(target: target, action: .click, element: copy)))
        #expect(!LinuxDesktop.mayChooseFromMenu(PointerMethod.Params(target: target, action: .rightClick, element: copy)))
        #expect(!LinuxDesktop.mayChooseFromMenu(PointerMethod.Params(target: target, action: .click, point: Point(x: 1, y: 1))))
        var held = PointerMethod.Params(target: target, action: .click, element: copy)
        held.modifiers = ["shift"]
        #expect(!LinuxDesktop.mayChooseFromMenu(held))
        (held.modifiers, held.real) = ([], true)
        #expect(!LinuxDesktop.mayChooseFromMenu(held))
    }
}
