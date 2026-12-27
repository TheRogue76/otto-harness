import Foundation
import HarnessCore
@testable import HarnessLinux
import HarnessProtocol
import HarnessWayland
import Testing

struct AddressBarKeyTests {
    @Test func theKeyForTheBarIsKnownToEveryDesktop() {
        #expect(PortalInput.keysym(AddressLine.barKey) == 0x6C)
        #expect(XKBKeymap(keys: [AddressLine.barKey]).codes[AddressLine.barKey] != nil)
    }
}

struct TabVerdictTests {
    private func state(
        _ page: String?, _ url: String = "", among pages: Set<String> = [], loading: Bool? = false, busy: Bool = false, bar: String? = nil, tabs: Int = 1
    ) -> BrowserState {
        BrowserState(page: page, pages: pages, url: url, title: "Title", isBusy: busy, isLoading: loading, bar: bar ?? url, tab: "tab", tabs: tabs)
    }

    private func verdict(_ url: String, newTab: Bool = false, before: BrowserState? = nil) throws -> TabVerdict {
        TabVerdict(asked: try WebAddress(url), isNewTab: newTab, before: before ?? state("old", "https://example.com/old", among: ["old"]))
    }

    @Test func anotherPageHasLoaded() throws {
        let verdict = try verdict("https://example.com/new")
        #expect(verdict.of(state("new", "https://example.com/new"), elapsed: .zero) == .loaded)
        #expect(verdict.of(state("new", "https://example.com/elsewhere"), elapsed: .zero) == .loaded)
        #expect(verdict.of(state("new", "https://example.com/new", busy: true), elapsed: .seconds(5)) == nil)
    }

    @Test func theOldPageShowsUntilTheNewOneComes() throws {
        let verdict = try verdict("https://example.com/new")
        let onItsWay = state("old", "https://example.com/old", loading: true, bar: "example.com/new")
        #expect(verdict.of(onItsWay, elapsed: .seconds(5)) == nil)
        #expect(verdict.page(onItsWay, nil).state == .loading)
        let stayed = state("old", "https://example.com/old")
        #expect(verdict.of(stayed, elapsed: .milliseconds(100)) == nil)
        #expect(verdict.of(stayed, elapsed: .milliseconds(500)) == .stayed)
        #expect(verdict.of(state("old", "https://example.com/old", loading: nil), elapsed: .milliseconds(500)) == nil)
    }

    @Test func aPlaceInThePageShowsAtOnceByTheAddressBar() throws {
        let before = state("old", "https://example.com/old#a", among: ["old"], bar: "example.com/old#a")
        let verdict = try verdict("https://example.com/old#b", before: before)
        let moved = state("old", "https://example.com/old#a", bar: "example.com/old#b")
        #expect(verdict.of(moved, elapsed: .zero) == .loaded)
        #expect(verdict.page(moved, .loaded).url == "https://example.com/old#b")
        #expect(verdict.of(before, elapsed: .milliseconds(500)) == nil)
    }

    @Test func aNewTabThatStaysEmptyOrCloses() throws {
        let verdict = try verdict("https://example.com/file.zip", newTab: true)
        #expect(verdict.of(state("blank", tabs: 2), elapsed: .milliseconds(500)) == .stayed)
        #expect(verdict.page(state("blank", tabs: 2), .stayed).url.isEmpty)
        #expect(verdict.of(state("old", "https://example.com/old"), elapsed: .milliseconds(500)) == .closed)
        #expect(verdict.page(state("old", "https://example.com/old"), .closed).isNewTab == false)
        #expect(verdict.of(state("new", "https://example.com/file.zip", tabs: 2), elapsed: .zero) == .loaded)
    }

    @Test func theEmptyPageHasNoAddressOfItsOwn() throws {
        let verdict = try verdict("about:blank")
        #expect(verdict.of(state("new", bar: "about:blank"), elapsed: .milliseconds(500)) == .loaded)
        #expect(verdict.page(state("new", bar: "about:blank"), .loaded).url == "about:blank")
    }

    @Test func aWindowOffTheScreenIsBelievedOnlyForTheAddressAskedFor() throws {
        let verdict = try verdict("https://example.com/new", newTab: true)
        var late = state("other", "https://example.com/other", tabs: 2)
        late.isHidden = true
        #expect(verdict.of(late, elapsed: .seconds(1)) == nil)
        #expect(verdict.of(late, elapsed: .seconds(3)) == .loaded)
        var new = state("new", "https://example.com/new", tabs: 2)
        new.isHidden = true
        #expect(verdict.of(new, elapsed: .zero) == .loaded)
        #expect(BrowserWindow.isPage("News", at: "https://example.com", of: "News"))
        #expect(!BrowserWindow.isPage("News", at: "https://example.com", of: "Mail"))
        #expect(BrowserWindow.isPage("", at: "https://example.com/a", of: "example.com/a"))
    }

    @Test func aBrowserHasTakenAnAddressOnceItsBarHoldsSomethingElse() throws {
        let verdict = try verdict("https://example.com/new")
        #expect(!verdict.isTaken(state("old", bar: "https://example.com/new "), sent: "https://example.com/new "))
        #expect(verdict.isTaken(state("old", bar: "example.com/new"), sent: "https://example.com/new "))
        #expect(verdict.isTaken(state("new", bar: nil), sent: "https://example.com/new "))
    }
}

struct AddressRowTests {
    private let icon = "chrome://global/skin/icons/defaultFavicon.svg"

    @Test func onlyARowThatLoadsJustTheAddressIsPressed() throws {
        let address = try WebAddress("http://example.com/one?q=a%20b#c")
        #expect(AddressRow(path: "", title: "http://example.com/one?q=a b#c", icon: icon).loads(address))
        #expect(!AddressRow(path: "", title: "http://example.com/onetwo?q=a b#c", icon: icon).loads(address))
        #expect(!AddressRow(path: "", title: "http://example.com/one?q=a b", icon: icon).loads(address))
        #expect(!AddressRow(path: "", title: "http://example.com/one?q=a b#c", icon: "chrome://global/skin/icons/search-glass.svg").loads(address))
        #expect(!AddressRow(path: "", title: "http://example.com/one?q=a b#c", icon: icon, showsTab: true).loads(address))
    }

    @Test func aKnownPageIsMatchedByItsAddressAndNotItsTitle() throws {
        let address = try WebAddress("https://example.com/one")
        #expect(AddressRow(path: "", url: "example.com/one", title: "One", icon: "page-icon:https://example.com/one").loads(address))
        #expect(!AddressRow(path: "", url: "example.com/one", title: "One").loads(try WebAddress("http://example.com/one")))
        #expect(!AddressRow(path: "", url: "example.com/two", title: "https://example.com/one", icon: "page-icon:https://example.com/two").loads(address))
    }

    @Test func aLongAddressIsCutInTheRow() throws {
        let long = "http://example.com/" + String(repeating: "a", count: 400)
        #expect(AddressRow(path: "", title: String(long.prefix(AddressRow.longest)), icon: icon).loads(try WebAddress(long)))
        #expect(!AddressRow(path: "", title: "http://example.com/aaaa", icon: icon).loads(try WebAddress(long)))
    }
}

struct ErrorPageTests {
    @Test func theCodeIsSaidOrElseTheFirstLines() {
        #expect(ErrorPage.words(of: "This site can’t be reached\nexample.com refused to connect.\nERR_CONNECTION_REFUSED") == "ERR_CONNECTION_REFUSED")
        #expect(ErrorPage.words(of: "This page isn’t working\nHTTP ERROR 500") == "HTTP ERROR 500")
        #expect(ErrorPage.words(of: "Unable to connect\nNothing answers at example.com.\nMore") == "Unable to connect. Nothing answers at example.com")
        #expect(ErrorPage.words(of: "\n") == nil)
    }

    private let card = [["tag": "net-error-card"]]
    private let inside = [["tag": "article", "class": "felt-privacy-container"]]
    private let plain = [["tag": "div", "id": "text-container"], ["tag": "div", "id": "netErrorButtonContainer"], ["tag": "div", "class": "advanced-panel-container"]]

    @Test func firefoxsPageIsKnownByWhatItHoldsAndWhatTheToolbarSays() {
        let (address, warning) = ("http://example.com/", "entry-page secure warning")
        #expect(ErrorPage.isFirefoxs(card, inside: inside, at: address, shield: warning))
        #expect(ErrorPage.isFirefoxs(plain, inside: [], at: address, shield: warning))
        #expect(ErrorPage.isFirefoxs(card, inside: inside, at: "https://example.com/", shield: "insecure entry-page"))
        #expect(ErrorPage.isFirefoxs(card, inside: inside, at: address, shield: nil))
    }

    @Test func aWebsiteWithElementsLikeThemIsNoErrorPage() {
        let (address, warning) = ("http://example.com/", "entry-page secure warning")
        #expect(ErrorPage.maybeFirefoxs(plain) && ErrorPage.maybeFirefoxs(card))
        #expect(!ErrorPage.isFirefoxs(plain, inside: [], at: address, shield: "entry-page secure"))
        #expect(!ErrorPage.isFirefoxs(card, inside: inside, at: address, shield: "insecure entry-page"))
        #expect(!ErrorPage.isFirefoxs(card, inside: [["tag": "p"]], at: address, shield: warning))
        #expect(!ErrorPage.isFirefoxs([["tag": "div", "id": "text-container"], ["tag": "p"]], inside: [], at: address, shield: nil))
        #expect(!ErrorPage.maybeFirefoxs([["tag": "p", "id": "main"]]))
    }

    @Test func chromiumsPageIsKnownByItsAddress() {
        #expect(ErrorPage.isAddress("chrome-error://chromewebdata/"))
        #expect(!ErrorPage.isAddress("https://example.com/chrome-error:"))
    }
}

struct AddressLineTests {
    @Test func aDialogIsToldByItsTextsAndButtons() {
        let dialog = RawNode(role: "AXWindow", subrole: "AXDialog", title: "Leave site?", children: [
            RawNode(role: "AXHeading", title: "Leave site?"),
            RawNode(role: "AXStaticText", value: "Changes you made may not be saved."),
            RawNode(role: "AXButton", title: "Cancel"), RawNode(role: "AXButton", title: "Leave"),
        ])
        #expect(AddressLine.words(of: dialog) == "“Leave site? Changes you made may not be saved.”, with “Cancel” and “Leave”")
        #expect(AddressLine.words(of: RawNode(role: "AXWindow")) == "it says nothing")
    }
}
