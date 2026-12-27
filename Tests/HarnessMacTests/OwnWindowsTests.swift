import AppKit
@testable import HarnessMac
import HarnessProtocol
import Testing

@Suite struct OwnWindowsTests {
    private func window(_ number: Int, of owner: pid_t, layer: Int = 0, _ frame: CGRect) -> [String: Any] {
        [
            kCGWindowNumber as String: number, kCGWindowOwnerPID as String: owner, kCGWindowLayer as String: layer,
            kCGWindowBounds as String: ["X": frame.minX, "Y": frame.minY, "Width": frame.width, "Height": frame.height],
        ]
    }

    private let app = CGRect(x: 0, y: 0, width: 500, height: 500)
    private let card = CGRect(x: 100, y: 100, width: 100, height: 50)
    private let point = CGPoint(x: 150, y: 120)

    private func cover(_ list: [[String: Any]], at point: CGPoint? = nil) -> OwnWindows.Cover {
        OwnWindows.cover(at: point ?? self.point, in: list, own: 7, takingClicks: [1])
    }

    @Test func aCardOverAnAppTakesTheClick() {
        #expect(cover([window(1, of: 7, layer: 25, card), window(2, of: 9, app)]) == .window)
        #expect(cover([window(3, of: 8, layer: 25, app), window(1, of: 7, card), window(2, of: 9, app)]) == .window)
        #expect(cover([window(1, of: 7, layer: 25, card), window(2, of: 9, app)], at: CGPoint(x: 10, y: 10)) == .none)
    }

    @Test func aWindowBehindTheAppDoesNot() {
        #expect(cover([window(2, of: 9, app), window(1, of: 7, card)]) == .none)
    }

    @Test func aRingIsOnlyADrawing() {
        #expect(cover([window(4, of: 7, card), window(2, of: 9, app)]) == .drawing)
        #expect(cover([window(4, of: 7, card), window(1, of: 7, card), window(2, of: 9, app)]) == .window)
    }

    @Test func aPanelOfTheOtherBuildTakesTheClickToo() {
        let list = [window(5, of: 11, layer: 25, card), window(4, of: 7, card), window(2, of: 9, app)]
        #expect(OwnWindows.cover(at: point, in: list, own: 7, takingClicks: [], others: [11]) == .window)
        #expect(OwnWindows.cover(at: point, in: list, own: 7, takingClicks: []) == .drawing)
    }

    @Test func neitherBuildsControlsAreForAgents() {
        for variant in HarnessVariant.allCases {
            #expect(throws: RPCError.self) { try OwnUI.refuse(AppRef(name: "Otto", bundleIdentifier: variant.bundleIdentifier, pid: 1)) }
        }
        #expect(throws: Never.self) { try OwnUI.refuse(AppRef(name: "Fixture", bundleIdentifier: "io.github.therogue76.macos-harness.fixture", pid: 1)) }
        #expect(throws: Never.self) { try OwnUI.refuse(AppRef(name: "Notes", bundleIdentifier: nil, pid: 1)) }
    }
}
