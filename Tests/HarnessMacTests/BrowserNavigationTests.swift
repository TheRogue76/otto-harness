import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessMac

private let app = AppRef(name: "Test Browser", bundleIdentifier: "com.example.browser", pid: 1)

/// An element that is the same for the same name.
private func element(_ name: String) -> ElementKey {
    ElementKey(AX.application(pid_t(name.utf8.reduce(0) { $0 * 7 + Int($1) } % 90_000)))
}

private func thrown(_ body: () async throws -> Void) async -> RPCError? {
    do { try await body() } catch { return error as? RPCError }
    return nil
}

private let rest = Data([1])
private let busy = Data([2])
private let late = Duration.milliseconds(500)

struct PageVerdictTests {
    private let chrome = PageState(page: element("old"), url: "https://example.com/1", title: "One", bar: "example.com/1", reload: rest, tabs: 2)
    private let safari = PageState(page: element("old"), url: "https://example.com/1", title: "One", tabs: 2)

    private func verdict(
        _ state: PageState, from before: PageState? = nil, asked: String = "https://example.com/2", isNewTab: Bool = false, idle: Data? = rest,
        after: Duration = .milliseconds(50)
    ) throws -> LoadedPage.State? {
        PageVerdict.of(state, before: before ?? chrome, asked: try WebAddress(asked), isNewTab: isNewTab, idle: idle, elapsed: after)
    }

    @Test func aNewPageCountsOnceItHasLoaded() throws {
        var state = PageState(page: element("new"), url: "https://example.com/2", isLoading: true, bar: "example.com/2", reload: busy)
        #expect(try verdict(state) == nil)
        state.isLoading = false
        #expect(try verdict(state) == .loaded)
        state = PageState(page: element("new"), url: "https://example.com/2")
        #expect(try verdict(state, from: safari) == .loaded)
        #expect(try verdict(PageState(page: element("new"), url: ""), after: late) == nil)
    }

    @Test func aRedirectIsLoadedWhereItLed() throws {
        let asked = "https://example.com/private?id=1"
        let signIn = "https://accounts.example.com/login?continue=https%3A%2F%2Fexample.com%2Fprivate%3Fid%3D1"
        let state = PageState(page: element("new"), url: signIn, bar: "accounts.example.com/login?continue=https%3A%2F%2Fexample.com%2Fprivate%3Fid%3D1", reload: rest)
        #expect(try verdict(state, asked: asked) == .loaded && !PageVerdict.isErrorPage(signIn))
        let back = PageState(page: element("new"), url: chrome.url, bar: "example.com/1", reload: rest)
        #expect(try verdict(back) == .loaded)
        let secure = PageState(page: element("new"), url: "https://www.example.com/2", bar: "example.com/2", reload: rest)
        #expect(try verdict(secure, asked: "http://example.com/2") == .loaded)
    }

    @Test func theSameAddressAgainIsAwaitedAndNoDownload() throws {
        var loading = chrome
        (loading.bar, loading.reload) = ("example.com/2", busy)
        #expect(try verdict(loading, from: loading, idle: nil, after: late) == nil)
        #expect(try verdict(loading, from: loading, idle: nil, after: .seconds(3)) == nil)
        #expect(try verdict(loading, from: loading, idle: rest, after: late) == nil)
        #expect(try verdict(chrome, asked: chrome.url, after: .seconds(3)) == nil)
    }

    @Test func whatTheOldPageDoesIsNotTheNewPage() throws {
        var moved = chrome
        (moved.url, moved.bar) = ("https://example.com/1?step=2", "example.com/2")
        #expect(try verdict(moved, after: .seconds(3)) == nil)
        moved.bar = "example.com/1?step=2"
        #expect(try verdict(moved, after: .seconds(3)) == nil)
        let woken = PageState(page: element("woken"), url: chrome.url, bar: "example.com/2", reload: busy)
        #expect(try verdict(woken, after: .seconds(3)) == nil)
        #expect(try verdict(PageState(page: element("woken"), url: safari.url), from: safari, after: late) == nil)
    }

    @Test func aPlaceInThePageIsLoadedAtOnce() throws {
        var state = chrome
        (state.url, state.bar) = ("https://example.com/1#b", "example.com/1#b")
        #expect(try verdict(state, asked: "https://example.com/1#b") == .loaded)
    }

    @Test func aTabStaysOnlyWhenItsButtonIsAtRest() throws {
        #expect(try verdict(chrome) == nil && verdict(chrome, after: late) == .stayed)
        #expect(try verdict(chrome, idle: busy, after: .seconds(3)) == nil)
        #expect(try verdict(chrome, idle: nil, after: late) == nil && verdict(chrome, idle: nil, after: .seconds(2)) == .stayed)
        #expect(try verdict(safari, from: safari, after: late) == .stayed)
        var unsaid = safari
        unsaid.isLoading = nil
        #expect(try verdict(unsaid, from: unsaid, after: .seconds(3)) == nil)
        var blank = PageState(page: nil, url: "", isLoading: nil)
        #expect(try verdict(blank, from: blank, after: late) == nil)
        blank.isBlank = true
        #expect(try verdict(blank, from: blank, after: late) == .stayed)
    }

    @Test func aTabOpenedForADownloadClosesAgain() throws {
        #expect(try verdict(chrome, isNewTab: true, after: late) == .closed)
        var more = chrome
        more.tabs = 3
        #expect(try verdict(more, isNewTab: true, after: late) == .stayed)
    }

    @Test func aPageThatIsNotGivenCountsOnceTheButtonIsAtRest() throws {
        let hidden = PageState(page: nil, url: "about:blank", isLoading: nil, bar: "about:blank", reload: rest)
        #expect(try verdict(hidden, asked: "about:blank") == nil && verdict(hidden, asked: "about:blank", after: late) == .loaded)
        var busyOne = hidden
        busyOne.reload = busy
        #expect(try verdict(busyOne, asked: "about:blank", after: late) == nil)
    }

    @Test func whatTheButtonSaysAtRestIsLearnedOnlyFromAWindowAtRest() {
        let known = IdleReload()
        var loading = chrome
        (loading.bar, loading.reload) = ("example.com/2", busy)
        #expect(known.content(for: 1, seen: loading) == nil && known.content(for: 1, seen: chrome) == rest)
        #expect(known.content(for: 1, seen: loading) == rest && known.content(for: 2, seen: loading) == nil)
    }
}

struct AddressTakenTests {
    private let before = PageState(page: element("old"), url: "https://example.com/1", reload: rest, tabs: 2)
    private let text = "https://example.com/2 "

    @Test func anySignOfTheAddressCountsAsTaken() {
        func answer(_ bar: String?, _ change: (inout PageState) -> Void = { _ in }) -> AddressTaken {
            var now = before
            change(&now)
            return AddressTaken.by(bar, now, before: before, sent: text)
        }
        #expect(answer("example.com/2") == .yes && answer(text) == .no)
        #expect(answer(text) { $0.reload = busy } == .yes)
        #expect(answer(text) { $0.page = element("new") } == .yes)
        #expect(answer(text) { $0.tabs = 3 } == .yes)
        #expect(answer(nil) == .unknown && answer(nil) { $0.tabs = 3 } == .yes)
    }

    @Test func aSecondOneIsSentOnlyWhenTheFirstIsSurelyLost() {
        #expect(AddressTaken.no.allowsAnother(inNewTab: false, tabs: nil) && AddressTaken.no.allowsAnother(inNewTab: true, tabs: 2))
        #expect(!AddressTaken.no.allowsAnother(inNewTab: true, tabs: nil))
        #expect(!AddressTaken.unknown.allowsAnother(inNewTab: false, tabs: 2) && !AddressTaken.yes.allowsAnother(inNewTab: false, tabs: 2))
    }
}

struct ShownTabTests {
    private func tab(_ tab: String?, page: String?, _ title: String) -> ShownTab {
        ShownTab(tab: tab.map(element), page: page.map(element), title: title)
    }

    /// Safari's window tells nothing for a moment while a page with a video is busy.
    @Test func aWindowThatTellsNothingShowsNoOtherTab() {
        #expect(tab("a", page: "1", "Trail video").change(to: tab(nil, page: nil, "")) == nil)
        #expect(tab("a", page: "1", "Trail video").change(to: tab("b", page: "1", "")) != nil)
    }

    @Test func aTabTheUserSwitchedToIsToldFromAPageThatChanged() {
        let begun = tab("a", page: "1", "Orders")
        #expect(begun.change(to: tab("a", page: "2", "Orders (2)")) == nil)
        let changed = begun.change(to: tab("b", page: "3", "Inbox"))
        #expect(changed?.contains("“Inbox”") == true && changed?.contains("“Orders”") == true)
        #expect(tab(nil, page: "1", "A").change(to: tab(nil, page: "1", "A")) == nil && tab(nil, page: "1", "A").change(to: tab(nil, page: "2", "B")) != nil)
    }

    @Test func theRefusalNamesTheWayToInsist() {
        #expect(BrowserNavigation.insist("The tab showing is “A”, not “B”.").message.contains("go <url> in"))
    }
}

struct BarRestoringTests {
    @Test func theOldTextGoesBackOnEveryWayOutButTheRightOne() async throws {
        struct Stopped: Error {}
        var restored = 0
        _ = try? await BrowserNavigation.leavingAsItWas({ restored += 1 }) { _ in throw Stopped() }
        #expect(restored == 1)
        try await BrowserNavigation.leavingAsItWas({ restored += 1 }) { _ in }
        #expect(restored == 2)
        try await BrowserNavigation.leavingAsItWas({ restored += 1 }) { $0 = true }
        _ = try? await BrowserNavigation.leavingAsItWas({ restored += 1 }) { $0 = true; throw Stopped() }
        #expect(restored == 2)
    }
}

struct BrowserDialogTests {
    @Test func aPagesMessageIsADialogAndAListOfSuggestionsIsNot() {
        #expect(BrowserDialogs.isDialog(subrole: "AXDialog", isFocused: false) && BrowserDialogs.isDialog(subrole: "AXUnknown", isFocused: true))
        #expect(!BrowserDialogs.isDialog(subrole: "AXUnknown", isFocused: false) && !BrowserDialogs.isDialog(subrole: "AXStandardWindow", isFocused: true))
    }

    @Test func aDialogBelongsToTheWindowItsMiddleLiesIn() {
        let window = Rect(x: 0, y: 0, width: 800, height: 600)
        #expect(BrowserDialogs.isOver(Rect(x: 300, y: 80, width: 260, height: 200), window))
        #expect(!BrowserDialogs.isOver(Rect(x: 1200, y: 80, width: 260, height: 200), window))
    }
}

struct PageErrorTests {
    @Test func aBrowsersOwnErrorPageIsKnownByItsAddress() {
        #expect(PageVerdict.isErrorPage("chrome-error://chromewebdata/") && PageVerdict.isErrorPage("safari-resource:/ErrorPage.html"))
        #expect(!PageVerdict.isErrorPage("https://example.com/chrome-error:") && !PageVerdict.isErrorPage(""))
    }

    @Test func theCodeOnItIsFoundAndNothingElse() {
        func page(_ texts: [String]) -> RawNode {
            RawNode(key: "w", role: "AXWebArea", title: "t", children: texts.enumerated().map { RawNode(key: AnyHashable($0), role: "AXStaticText", value: $1) })
        }
        for code in ["ERR_CONNECTION_REFUSED", "DNS_PROBE_FINISHED_NXDOMAIN", "HTTP ERROR 500"] {
            #expect(PageVerdict.errorCode(in: page(["Oops", code])) == code)
        }
        #expect(PageVerdict.errorCode(in: page(["An ERR_CONNECTION_REFUSED explained", "ERRATA"])) == nil)
        #expect(PageVerdict.texts(in: page(["No server.", " ", "Try again."])) == "No server. Try again")
        #expect(PageVerdict.texts(in: page([])) == nil)
    }
}

struct NavigationRefusalTests {
    private func refused(_ params: NavigateMethod.Params) async -> RPCError? {
        await thrown { _ = try await BrowserNavigation.navigate(params) }
    }

    @Test func aRefusedAddressAndADeviceGoNowhere() async {
        #expect(await refused(.init(target: Target(app: "Finder"), url: "javascript:alert(1)"))?.code == RPCErrorCode.invalidParams)
        #expect(await refused(.init(target: Target(app: "sim:booted"), url: "example.com"))?.code == RPCErrorCode.failed)
    }

    @Test func anAppThatIsNoBrowserIsRefusedWithWhatWorks() async {
        let error = await refused(.init(target: Target(app: "Finder"), url: "example.com"))
        #expect(error?.message.contains("launch <url>") == true)
        #expect(await BrowserKind.of(AppRef(name: "Firefox", bundleIdentifier: "org.mozilla.firefox", pid: 999_999)) == nil)
        #expect(await BrowserKind.of(AppRef(name: "Safari", bundleIdentifier: "com.apple.Safari", pid: 999_999)) == .safari)
    }

    @Test func aResultSaysWhatCameOfItWithoutTheQuery() {
        let info = WindowInfo(
            id: 12, app: app, title: "Orders", frame: Rect(x: 0, y: 0, width: 800, height: 600), onScreen: true, minimized: false, focused: true,
            main: true, subrole: nil, hasSheet: false
        )
        let window = WindowService.Window(info: info, element: AX.application(1))
        func result(_ state: LoadedPage.State, isNewTab: Bool = false, url: String = "https://example.com/?t=secret") -> ActionResult {
            let page = LoadedPage(state: state, asked: "https://example.com?t=secret", url: url, title: state == .loaded ? "Example" : nil, isNewTab: isNewTab)
            return BrowserNavigation.result(page, tab: nil, window: window, app: app, notices: [])
        }
        #expect(result(.loaded).performed == "loaded “Example” at https://example.com/?…" && result(.loaded).effect == "confirmed")
        #expect(result(.loading, isNewTab: true).performed == "opened a tab: is loading https://example.com?…")
        #expect(result(.stayed, url: "").performed == "sent https://example.com?…, and the tab is still empty" && result(.closed).effect == "noChange")
        #expect(result(.loaded).page?.url == "https://example.com/?t=secret")
    }

    @Test func whatComesAfterAnEarlyReplyIsSaid() {
        func later(_ state: LoadedPage.State) -> String? {
            BrowserNavigation.later(LoadedPage(state: state, asked: "https://example.com", url: "https://example.com/", title: "Example", isNewTab: false))?.message
        }
        #expect(later(.loaded) == "The page has loaded: “Example”." && later(.stayed) == "The tab is still at https://example.com/." && later(.loading) == nil)
    }
}
