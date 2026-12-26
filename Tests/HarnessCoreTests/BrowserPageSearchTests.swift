#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

struct BrowserPageSearchTests {
    private let clip = CGRect(x: 0, y: 0, width: 1200, height: 900)

    private func window(pageText: String?) -> RawNode {
        let address = RawNode(key: "address", role: "AXTextField", title: "Address and search bar", value: "example.com/settings/alerts", frame: CGRect(x: 200, y: 40, width: 600, height: 30))
        let toolbar = RawNode(key: "toolbar", role: "AXToolbar", frame: CGRect(x: 0, y: 30, width: 1200, height: 50), children: [address])
        let content = pageText.map { [RawNode(key: "heading", role: "AXStaticText", value: $0, frame: CGRect(x: 40, y: 200, width: 300, height: 30))] } ?? []
        let page = RawNode(key: "page", role: "AXWebArea", title: "Settings", frame: CGRect(x: 0, y: 90, width: 1200, height: 800), children: content)
        return RawNode(key: "window", role: "AXWindow", frame: clip, children: [toolbar, page])
    }

    @Test func thePageIsTheWebArea() {
        #expect(ElementSearch.page(in: window(pageText: nil))?.key == AnyHashable("page"))
        #expect(ElementSearch.page(in: RawNode(role: "AXWindow")) == nil)
    }

    @Test func matchesAreSplitIntoPageAndToolbar() {
        let root = window(pageText: "Alerts page")
        let hits = ElementSearch.search(root, for: ElementSelector(text: "alerts"), clip: clip, limit: 10)
        let split = ElementSearch.split(hits, page: ElementSearch.page(in: root)!)
        #expect(split.page.map(\.raw.key) == [AnyHashable("heading")])
        #expect(split.toolbar.map(\.raw.key) == [AnyHashable("address")])
    }

    @Test func anAddressBarMatchAloneIsOnlyInTheToolbar() {
        let root = window(pageText: nil)
        let page = ElementSearch.page(in: root)!
        #expect(ElementSearch.search(page, for: ElementSelector(text: "alerts"), clip: clip, limit: 1).isEmpty)
        let split = ElementSearch.split(ElementSearch.search(root, for: ElementSelector(text: "alerts"), clip: clip, limit: 10), page: page)
        #expect(split.page.isEmpty && split.toolbar.count == 1)
    }
}

struct BrowserTabsTests {
    private func browser() -> RawNode {
        let inbox = RawNode(key: "t1", role: "AXRadioButton", subrole: "AXTabButton", title: "Inbox", value: "0")
        let dns = RawNode(key: "t2", role: "AXRadioButton", subrole: "AXTabButton", title: "DNS records", value: "1")
        let strip = RawNode(key: "strip", role: "AXTabGroup", children: [inbox, dns])
        let inPage = RawNode(key: "p1", role: "AXRadioButton", subrole: "AXTabButton", title: "A page's own tab")
        let page = RawNode(key: "page", role: "AXWebArea", url: "https://dash.example.com/dns", children: [inPage])
        return RawNode(key: "window", role: "AXWindow", children: [strip, page])
    }

    @Test func tabsAreTheBrowsersOwnInOrder() {
        let tabs = ElementSearch.tabs(in: browser())
        #expect(tabs.map(\.title) == ["Inbox", "DNS records"])
        #expect(tabs.map(ElementSearch.isSelected) == [false, true])
        #expect(ElementSearch.page(in: browser())?.url == "https://dash.example.com/dns")
    }
}

struct BrowsersOwnPageTests {
    @Test func theAddressBarsSuggestionsAreNotThePage() {
        let suggestions = RawNode(key: "s", role: "AXWebArea", url: "chrome://omnibox-popup.top-chrome/", children: [RawNode(role: "AXStaticText", value: "example")])
        let page = RawNode(key: "page", role: "AXWebArea", url: "https://example.com/")
        let window = RawNode(role: "AXWindow", children: [suggestions, RawNode(role: "AXGroup", children: [page])])
        #expect(ElementSearch.page(in: window)?.key == AnyHashable("page"))
        #expect(ElementSearch.page(in: RawNode(role: "AXWindow", children: [suggestions])) == nil)
        #expect(!ElementSearch.isBrowsersOwn(address: "chrome://settings/") && !ElementSearch.isBrowsersOwn(address: nil))
        #expect(ElementSearch.isBrowsersOwn(address: "chrome://tab-search.top-chrome/"))
    }
}

struct BrowserProfileTests {
    @Test func theProfileStandsAfterTheBrowsersName() {
        func profile(_ title: String) -> String? { ElementSearch.profile(inTitle: title, of: "Google Chrome") }
        #expect(profile("Inbox - Google Chrome - Work") == "Work")
        #expect(profile("Inbox - Google Chrome – Person 1") == "Person 1")
        #expect(profile("On - Google Chrome - tips - Google Chrome - Work") == "Work")
        #expect(profile("Inbox - Google Chrome") == nil && profile("Inbox - Work") == nil && profile("Google Chrome") == nil)
    }
}

struct SearchPathTests {
    @Test func aGroupNamedLikeTheWindowIsNoPlace() {
        let back = RawNode(key: "back", role: "AXButton", title: "Back")
        let apple = RawNode(key: "apple", role: "AXButton", title: "Apple")
        let fruit = RawNode(role: "AXGroup", title: "Fruit", children: [apple])
        let all = RawNode(role: "AXGroup", title: "Plan - Browser", children: [back, fruit])
        let window = RawNode(role: "AXWindow", title: "Plan - Browser", children: [all])
        func path(_ text: String) -> [String]? {
            ElementSearch.search(window, for: ElementSelector(text: text), clip: clip, limit: 5).first?.path
        }
        #expect(path("Back") == [])
        #expect(path("Apple") == ["group \"Fruit\""])
        let unnamed = RawNode(role: "AXWindow", children: [RawNode(role: "AXGroup", children: [fruit])])
        #expect(ElementSearch.search(unnamed, for: ElementSelector(text: "Apple"), clip: clip, limit: 5).first?.path == ["group \"Fruit\""])
    }

    private var clip: CGRect { CGRect(x: 0, y: 0, width: 100, height: 100) }
}

@Suite struct OnScreenOrderTests {
    private func hit(_ name: String, _ frame: CGRect?) -> ElementSearch.Hit {
        ElementSearch.Hit(raw: RawNode(role: "AXStaticText", value: name), path: [], visible: frame)
    }

    @Test func pageHitsComeTopToBottomThenLeftToRight() {
        let hits = [
            hit("sidebar label", CGRect(x: 0, y: 400, width: 80, height: 16)),
            hit("offscreen", nil),
            hit("second word", CGRect(x: 300, y: 101, width: 60, height: 16)),
            hit("first word", CGRect(x: 100, y: 100, width: 60, height: 16)),
            hit("heading", CGRect(x: 100, y: 40, width: 200, height: 24)),
        ]
        let names = ElementSearch.onScreenOrder(hits).map { $0.raw.value ?? "" }
        #expect(names == ["heading", "first word", "second word", "sidebar label", "offscreen"])
    }
}

@Suite struct PageOnlySearchTests {
    @Test func aWindowIsFoundByItsTitleOutsideThePage() {
        #expect(ElementSearch.pageOnly(ElementSelector(text: "Inbox")))
        #expect(ElementSearch.pageOnly(ElementSelector(text: "Inbox", role: "button")))
        #expect(!ElementSearch.pageOnly(ElementSelector(text: "vscode-test", role: "window")))
        #expect(!ElementSearch.pageOnly(ElementSelector(role: "button")))
    }
}
