import Foundation
import Testing
@testable import HarnessLinux

struct PagePlacesTests {
    private func item(_ path: String, in parent: String, role: UInt32, states: [ATSPIState] = [.showing]) -> ATSPIItem {
        ATSPIItem(
            path: path, parent: parent, index: 0, childCount: 0, interfaces: [], name: "", role: role, description: "",
            states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }), children: nil
        )
    }

    @Test func thePageIsTheOneShowingInTheWindow() {
        let items = [
            item("/w1", in: ATSPI.root, role: 23), item("/w2", in: ATSPI.root, role: 23),
            item("/p1", in: "/w1", role: 95, states: []), item("/p2", in: "/w1", role: 95), item("/p3", in: "/w2", role: 95),
        ]
        #expect(PagePlaces.page(in: "/w1", among: items) == "/p2")
        #expect(PagePlaces.page(in: "/w2", among: items) == "/p3")
        #expect(PagePlaces.page(in: "/w1", among: Array(items.prefix(3))) == nil)
    }

    @Test func aBoxOfMinusOnesIsNone() {
        #expect(PagePlaces.isNone(CGRect(origin: CGPoint(x: -1, y: -1), size: CGSize(width: -1, height: -1))))
        #expect(!PagePlaces.isNone(CGRect(x: 0, y: 0, width: 0, height: 0)))
        #expect(!PagePlaces.isNone(nil))
    }
}
