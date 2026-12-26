import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessMac

private let app = AppRef(name: "Test Browser", bundleIdentifier: "com.example.browser", pid: 1)

private func page(_ name: String) -> ElementKey {
    ElementKey(AX.application(pid_t(name.utf8.reduce(0) { $0 + Int($1) })))
}

private func thrown(_ body: () async throws -> Void) async -> RPCError? {
    do { try await body() } catch { return error as? RPCError }
    return nil
}

struct PageVerdictTests {
    private let before = PageState(page: page("one"), url: "https://example.com/1", title: "One", bar: "example.com/1", reload: Data([1]))

    private func judge(_ state: PageState, after: Duration = .milliseconds(50)) -> LoadedPage.State? {
        BrowserNavigation.judge(state, before: before, elapsed: after)
    }

    @Test func aPageCountsOnceItIsAnotherAndHasLoaded() {
        #expect(judge(PageState(page: page("two"), url: "https://example.com/2", title: "Two", reload: Data([1]))) == .loaded)
        #expect(judge(PageState(page: page("two"), url: "https://example.com/2", title: "", isLoading: true)) == nil)
        #expect(judge(PageState(page: page("two"), url: "https://example.com/1", title: "One")) == .loaded)
        #expect(judge(PageState(page: page("one"), url: "https://example.com/1#a", title: "One")) == .loaded)
        #expect(judge(PageState(page: page("two"), url: "", title: "")) == nil)
    }

    @Test func aTabStaysOnlyWhenItsBarAndButtonAreAsTheyWere() {
        let late = Duration.milliseconds(500)
        #expect(judge(before) == nil && judge(before, after: late) == .stayed)
        var pending = before
        pending.bar = "example.com/2"
        #expect(judge(pending, after: late) == nil)
        pending = before
        pending.reload = Data([2])
        #expect(judge(pending, after: late) == nil)
    }

    @Test func aPageThatIsNotGivenCountsOnceTheButtonSaysSo() {
        var hidden = PageState(page: nil, url: "about:blank", title: "", reload: Data([1]))
        #expect(judge(hidden) == nil && judge(hidden, after: .milliseconds(500)) == .loaded)
        hidden.reload = Data([2])
        #expect(judge(hidden, after: .milliseconds(500)) == nil)
    }
}

struct PageErrorTests {
    @Test func aBrowsersOwnErrorPageIsKnownByItsAddress() {
        #expect(BrowserNavigation.isErrorPage("chrome-error://chromewebdata/") && BrowserNavigation.isErrorPage("safari-resource:/ErrorPage.html"))
        #expect(!BrowserNavigation.isErrorPage("https://example.com/chrome-error:") && !BrowserNavigation.isErrorPage(""))
    }

    @Test func theCodeOnItIsFoundAndNothingElse() {
        func page(_ texts: [String]) -> RawNode {
            RawNode(key: "w", role: "AXWebArea", title: "t", children: texts.enumerated().map { RawNode(key: AnyHashable($0), role: "AXStaticText", value: $1) })
        }
        for code in ["ERR_CONNECTION_REFUSED", "DNS_PROBE_FINISHED_NXDOMAIN", "HTTP ERROR 500"] {
            #expect(BrowserNavigation.errorCode(in: page(["Oops", code])) == code)
        }
        #expect(BrowserNavigation.errorCode(in: page(["An ERR_CONNECTION_REFUSED explained", "ERRATA"])) == nil)
        #expect(BrowserNavigation.texts(in: page(["No server.", " ", "Try again."])) == "No server. Try again")
        #expect(BrowserNavigation.texts(in: page([])) == nil)
    }

    @Test func aSearchForTheAddressIsNoPageOfIt() throws {
        let asked = try WebAddress("https://nosuch.example/a?b=c")
        #expect(BrowserNavigation.isSearch("https://www.example.com/search?q=https%3A%2F%2Fnosuch.example%2Fa%3Fb%3Dc&oq=x", for: asked))
        #expect(!BrowserNavigation.isSearch("https://login.example.com/?next=%2Fa", for: asked))
        #expect(!BrowserNavigation.isSearch("https://nosuch.example/a?b=c", for: asked))
        #expect(!BrowserNavigation.isSearch("https://nosuch.example/a?b=c&d=https://nosuch.example/a?b=c", for: asked))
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
    }

    @Test func aResultSaysWhatCameOfIt() {
        let info = WindowInfo(
            id: 12, app: app, title: "Orders", frame: Rect(x: 0, y: 0, width: 800, height: 600), onScreen: true, minimized: false, focused: true,
            main: true, subrole: nil, hasSheet: false
        )
        let window = WindowService.Window(info: info, element: AX.application(1))
        func result(_ state: LoadedPage.State, isNewTab: Bool = false) -> ActionResult {
            let page = LoadedPage(state: state, asked: "https://example.com", url: "https://example.com/", title: state == .loaded ? "Example" : nil, isNewTab: isNewTab)
            return BrowserNavigation.result(page, window: window, app: app, notices: [])
        }
        #expect(result(.loaded).performed == "loaded “Example” at https://example.com/" && result(.loaded).effect == "confirmed")
        #expect(result(.loading, isNewTab: true).performed == "opened a tab: is loading https://example.com")
        #expect(result(.stayed).effect == "noChange")
    }

    @Test func whatComesAfterAnEarlyReplyIsSaid() {
        func later(_ state: LoadedPage.State) -> String? {
            BrowserNavigation.later(LoadedPage(state: state, asked: "https://example.com", url: "https://example.com/", title: "Example", isNewTab: false))?.message
        }
        #expect(later(.loaded) == "The page has loaded: “Example”." && later(.stayed) == "The tab is still at https://example.com/." && later(.loading) == nil)
    }
}
