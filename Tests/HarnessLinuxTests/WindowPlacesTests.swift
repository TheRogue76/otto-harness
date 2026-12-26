import Foundation
import Testing
@testable import HarnessLinux

struct WindowPlacesTests {
    private func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    private func item(_ path: String, in parent: String, role: UInt32) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: 0, childCount: 0, interfaces: [], name: "", role: role, description: "",
            states: ATSPIStates(bits: 1 << ATSPIState.showing.rawValue)
        )
    }

    @Test func aBoxAsLargeAsTheWindowStartsWhereTheWindowDoes() {
        let frame = box(38, 14, 1204, 772)
        #expect(WindowPlaces.origin(box: box(26, 23, 1204, 772), frame: frame, surface: nil) == CGPoint(x: 26, y: 23))
        #expect(WindowPlaces.origin(box: box(0, 0, 1204, 771), frame: frame, surface: box(12, -9, 1256, 824)) == .zero)
    }

    @Test func aBoxAsLargeAsTheSurfaceStartsABorderBeforeTheWindow() {
        let frame = box(131, 31, 1018, 738), surface = box(115, 21, 1050, 780)
        #expect(WindowPlaces.origin(box: box(0, 0, 1050, 780), frame: frame, surface: surface) == CGPoint(x: 16, y: 10))
        #expect(WindowPlaces.origin(box: box(0, 0, 1050, 780), frame: frame, surface: nil) == nil)
        #expect(WindowPlaces.origin(box: box(0, 0, 500, 360), frame: frame, surface: surface) == nil)
    }

    @Test func theElementThatFillsTheWindowSaysWhereItStarts() {
        let window = box(0, 0, 1050, 780), size = CGSize(width: 1026, height: 755)
        let boxes = [box(930, 18, 30, 24), box(0, 0, 0, 0), box(12, 10, 1026, 755)]
        #expect(WindowPlaces.origin(filling: size, boxes: boxes, in: window) == CGPoint(x: 12, y: 10))
        #expect(WindowPlaces.origin(filling: CGSize(width: 1276, height: 773), boxes: boxes, in: window) == nil)
        #expect(WindowPlaces.origin(filling: size, boxes: [box(30, 40, 1026, 755)], in: window) == nil)
    }

    @Test func aHeaderBarAndTheContentBelowItFillTheWindowTogether() {
        let window = box(0, 0, 552, 459), size = CGSize(width: 500, height: 407)
        let header = box(26, 23, 500, 47), content = box(26, 70, 500, 360), popover = box(0, 0, 90, 60)
        #expect(WindowPlaces.origin(filling: size, boxes: [header, content, popover], in: window) == CGPoint(x: 26, y: 23))
        #expect(WindowPlaces.origin(filling: size, boxes: [content, popover], in: window) == nil)
        #expect(WindowPlaces.origin(filling: size, boxes: [], in: window) == nil)
    }

    @Test func chromeDrawnSmallerThanItsWindowStillStartsInsideItsBorder() {
        let window = box(0, 0, 1278, 775)
        #expect(WindowPlaces.origin(insideBorderOf: window, boxes: [box(1160, 18, 30, 24), box(10, 10, 1258, 755)]) == CGPoint(x: 10, y: 10))
        #expect(WindowPlaces.origin(insideBorderOf: window, boxes: [box(10, 43, 1258, 722)]) == nil)
        #expect(WindowPlaces.origin(insideBorderOf: window, boxes: [box(10, 10, 1200, 755), box(0, 0, 1278, 775)]) == nil)
    }

    @Test func qtsTitleBarIsAboveWhatItsWindowHolds() {
        let contents = box(0, 0, 500, 360)
        #expect(WindowPlaces.origin(belowTitleBarOf: CGSize(width: 502, height: 400), contents: contents) == CGPoint(x: -1, y: -39))
        #expect(WindowPlaces.origin(belowTitleBarOf: CGSize(width: 506, height: 393), contents: contents) == CGPoint(x: -3, y: -30))
        #expect(WindowPlaces.origin(belowTitleBarOf: CGSize(width: 500, height: 398), contents: contents) == CGPoint(x: 0, y: -38))
        #expect(WindowPlaces.origin(belowTitleBarOf: CGSize(width: 1280, height: 768), contents: contents) == nil)
        #expect(WindowPlaces.origin(belowTitleBarOf: CGSize(width: 480, height: 400), contents: contents) == nil)
    }

    @Test func placesAreMovedButForThoseThatSayNone() {
        let places = WindowPlaces(origin: CGPoint(x: 10, y: 10))
        #expect(places.place(box(110, 197, 60, 30)) == box(100, 187, 60, 30))
        #expect(places.place(box(110, 197, 60, 30), isApart: true) == box(110, 197, 60, 30))
        #expect(places.place(box(-1, -1, -1, -1)).origin == CGPoint(x: -1, y: -1))
        #expect(LinuxLists.isUntold(places.place(box(CGFloat(Int32.min), CGFloat(Int32.min), 1, 1))))
        #expect(WindowPlaces.asGiven.place(box(5, 6, 7, 8)) == box(5, 6, 7, 8))
    }

    @Test func whatIsInAnOpenMenuIsApart() {
        let items = [
            item("/w", in: ATSPI.root, role: 23), item("/bar", in: "/w", role: 34), item("/file", in: "/bar", role: 33),
            item("/open", in: "/file", role: 35), item("/recent", in: "/file", role: 33), item("/last", in: "/recent", role: 35),
            item("/combo", in: "/w", role: 11), item("/list", in: "/combo", role: 33), item("/oak", in: "/list", role: 35),
            item("/button", in: "/w", role: 43),
        ]
        let gtk = WindowPlaces(origin: CGPoint(x: 26, y: 23), coordinates: WindowPlaces.screen, menusAreApart: true)
        #expect(gtk.apart(items.map(\.path), in: items) == ["/open", "/recent", "/last", "/list", "/oak"])
        #expect(WindowPlaces(origin: CGPoint(x: 10, y: 10)).apart(items.map(\.path), in: items).isEmpty)
    }

    @Test func compositorsSayHowFarAWindowsSurfaceReaches() throws {
        let window = #"{"id": 1, "x": 12, "y": 10, "width": 1026, "height": 755, "surface": [0, 0, 1050, 780]}"#
        let bare = #"{"id": 2, "x": 0, "y": 0, "width": 10, "height": 10, "surface": null}"#
        let list = try JSONSerialization.jsonObject(with: Data("[\(window), \(bare)]".utf8))
        #expect(GnomeCompositor.windows(from: list).map(\.surface) == [box(0, 0, 1050, 780), nil])
        #expect(KWinCompositor.windows(from: ["windows": list]).map(\.surface) == [box(0, 0, 1050, 780), nil])
    }
}
