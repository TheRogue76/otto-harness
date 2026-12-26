#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
@testable import HarnessLinux

struct OptionListsTests {
    private static func item(_ path: String, in parent: String, _ index: Int, role: UInt32, name: String = "", _ states: ATSPIState...) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: index, childCount: 0, interfaces: [], name: name, role: role, description: "",
            states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue })
        )
    }

    /// Firefox's window: a pop-up with its closed list, the copy it shows once open, and another
    /// menu that is open.
    private static let firefox: [ATSPIItem] = [
        item("/w", in: ATSPI.root, 0, role: 23, .showing), item("/page", in: "/w", 0, role: 95, .showing),
        item("/size", in: "/page", 0, role: 11, name: "Size", .showing), item("/own", in: "/size", 0, role: 33, .showing),
        item("/own/s", in: "/own", 0, role: 35, name: "Small", .showing, .selected), item("/own/l", in: "/own", 1, role: 35, name: "Large"),
        item("/copy", in: "/w", 1, role: 33, .showing), item("/copy/s", in: "/copy", 0, role: 35, name: "Small", .showing),
        item("/copy/l", in: "/copy", 1, role: 35, name: "Large", .showing),
        item("/other", in: "/w", 2, role: 33, .showing), item("/other/a", in: "/other", 0, role: 35, name: "Large", .showing),
    ]

    @Test func aClosedPopUpsOwnListIsNotOpen() {
        let lists = OptionLists(Self.firefox)
        #expect(!lists.isShown("/own") && lists.isShown("/copy"))
        #expect(lists.closedOptions(of: "/size").map(\.name) == ["Small", "Large"])
        #expect(lists.shown.map(\.path) == ["/copy", "/other"])
        #expect(lists.isInPage("/size") && !lists.isInPage("/copy"))
    }

    @Test func onlyALinkedListOrOneInsideIsTheControlsOwn() {
        let lists = OptionLists(Self.firefox)
        #expect(lists.ownList(of: "/size", linked: []) == nil)
        #expect(lists.ownList(of: "/size", linked: ["/gone", "/other"])?.path == "/other")
        #expect(OptionLists.isCopy(["Small", "Large"], of: ["Small", "Large"]) && OptionLists.isCopy(["Sizes", "Small", "Large"], of: ["Small", "Large"]))
        #expect(!OptionLists.isCopy(["Large"], of: ["Small", "Large"]) && !OptionLists.isCopy(["Large"], of: []))
    }

    @Test func menusOverTheWindowAreOpenAndThoseOfAPageArePartOfIt() {
        #expect(OptionLists(Self.firefox).openMenus.map(\.path) == ["/copy", "/other"])
        let page = [
            Self.item("/w", in: ATSPI.root, 0, role: 23, .showing), Self.item("/page", in: "/w", 0, role: 95, .showing),
            Self.item("/nav", in: "/page", 0, role: 33, .showing), Self.item("/nav/a", in: "/nav", 0, role: 35, name: "Home", .showing, .focused),
            Self.item("/side", in: "/w", 1, role: 98, .showing), Self.item("/side/a", in: "/side", 0, role: 32, name: "Files", .showing),
            Self.item("/drop", in: "/w", 2, role: 11, .showing), Self.item("/pop", in: "/drop", 0, role: 98, .showing),
            Self.item("/pop/a", in: "/pop", 0, role: 32, name: "Small", .showing),
        ]
        let lists = OptionLists(page)
        #expect(lists.openMenus.map(\.path) == ["/pop"])
        #expect(lists.hasFocus("/nav") && !lists.hasFocus("/side"))
    }

    @Test func aListInsideTheControlComesFirst() {
        let items = [
            Self.item("/drop", in: "/w", 0, role: 11, .showing), Self.item("/toggle", in: "/drop", 0, role: 62, .showing),
            Self.item("/popover", in: "/drop", 1, role: 98, .showing), Self.item("/list", in: "/popover", 0, role: 31, .showing),
            Self.item("/1", in: "/list", 0, role: 32, .showing), Self.item("/1/t", in: "/1", 0, role: 29, name: "Small", .showing),
            Self.item("/2", in: "/list", 1, role: 32, .showing), Self.item("/2/t", in: "/2", 0, role: 29, name: "Large", .showing),
        ]
        let lists = OptionLists(items)
        #expect(lists.ownList(of: "/drop", linked: [])?.path == "/popover")
        #expect(lists.options(in: "/popover").compactMap(lists.label) == ["Small", "Large"])
    }

    @Test func aSubmenusItemsAreNotOptions() {
        let items = [
            Self.item("/m", in: "/w", 0, role: 33, .showing), Self.item("/a", in: "/m", 0, role: 35, name: "Copy", .showing),
            Self.item("/b", in: "/m", 1, role: 35, name: "More", .showing), Self.item("/sub", in: "/b", 0, role: 33, .showing),
            Self.item("/c", in: "/sub", 0, role: 35, name: "Deep", .showing),
        ]
        #expect(OptionLists(items).options(in: "/m").map(\.name) == ["Copy", "More"])
    }

    @Test func aLabelLosesItsBullet() {
        #expect(OptionLists.label("• Oslo") == "Oslo" && OptionLists.label(" Oslo ") == "Oslo")
        #expect(OptionLists.label("•") == "•" && OptionLists.label("  ") == nil)
    }

    @Test func theNearestListBesideAControlIsItsOwn() {
        let control = CGRect(x: 100, y: 100, width: 120, height: 30)
        let below = CGRect(x: 100, y: 134, width: 200, height: 300)
        let above = CGRect(x: 90, y: 20, width: 200, height: 70)
        #expect(OptionLists.nearest(to: control, among: [above, below]) == 1 && OptionLists.nearest(to: control, among: [nil, above]) == 1)
        #expect(OptionLists.nearest(to: control, among: [CGRect(x: 90, y: 110, width: 300, height: 200)]) == 0)
        let far = CGRect(x: 100, y: 211, width: 200, height: 300)
        let aside = CGRect(x: 221, y: 100, width: 200, height: 300)
        #expect(OptionLists.nearest(to: control, among: [far, aside, .zero, nil]) == nil && OptionLists.nearest(to: control, among: []) == nil)
    }

    @Test func pagesThroughAListWithoutPassingAnyOver() {
        let (count, shown) = (300, 12)
        let (top, bottom) = (0.0, 10_000.0)
        var value = top
        var last = shown - 1
        var pages = 0
        while last < count - 1, pages < 200 {
            pages += 1
            let next = ListPager.next(after: value, first: last - shown + 1, last: last, count: count, top: top, bottom: bottom)
            #expect(next > value && next <= bottom)
            let first = Int((next / (bottom - top) * Double(count - shown)).rounded(.down))
            #expect(first <= last + 1)
            (value, last) = (next, first + shown - 1)
        }
        #expect(last == count - 1 && pages < 60)
    }
}
