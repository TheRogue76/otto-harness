import Foundation
import Testing
@testable import HarnessLinux

struct ScrollScaleTests {
    @Test func everyToolkitHasItsOwnScale() {
        let sent = ["GTK", "Chromium", "Gecko", "Qt"].map { 300 / ScrollScale.points(toolkit: $0, extent: 500, asWheel: false) }
        #expect(sent == [120, 25, 75, 50])
    }

    @Test func gtk3ScrollsFurtherInAHighView() {
        #expect((ScrollScale.points(toolkit: "gtk", extent: 773, asWheel: false) - 8.42).magnitude < 0.01)
        #expect((ScrollScale.points(toolkit: "gtk", extent: 373, asWheel: false) - 5.18).magnitude < 0.01)
        #expect(ScrollScale.points(toolkit: "gtk", extent: 0, asWheel: false) > 0)
    }

    @Test func firefoxReadsAWheelInLines() {
        #expect(ScrollScale.points(toolkit: "Gecko", extent: 500, asWheel: true) == 13.8)
        #expect(ScrollScale.points(toolkit: "Chromium", extent: 500, asWheel: true) == 12)
    }

    @Test func aScrollGoesInSmallPartsThatAddUp() {
        let parts = ScrollScale.parts(dx: -10, dy: 121)
        #expect(parts.count == 31)
        #expect((parts.dx * 31 + 10).magnitude < 0.001)
        #expect((parts.dy * 31 - 121).magnitude < 0.001)
    }

    @Test(arguments: [(0.0, -25.0), (12, 0), (0, 3.4), (-2.5, 25)])
    func aTinyPartGoesFirstAndTheRestAreWholeUnits(dx: Double, dy: Double) {
        let parts = ScrollScale.primed(dx: dx, dy: dy)
        #expect(hypot(parts[0].dx, parts[0].dy) < 0.02)
        for (part, distance) in [(parts.map(\.dx), dx), (parts.map(\.dy), dy)] {
            #expect((part.reduce(0, +) - distance).magnitude < 0.05)
            #expect(part.allSatisfy { $0 * distance >= 0 })
            #expect(part.dropFirst().dropLast().allSatisfy { ($0 - $0.rounded()).magnitude < 0.005 && $0.magnitude >= $0.rounded().magnitude })
        }
    }

    @Test func aLongScrollStillEnds() {
        #expect(ScrollScale.parts(dx: 0, dy: 1_000_000).count == 500)
        #expect(ScrollScale.steps(-1_000_000).reduce(0, +) == -1_000_000)
    }

    @Test(arguments: [(125.0, 125), (-24.6, -25), (0.2, 1), (-0.2, -1), (3, 3)])
    func wholeStepsAddUp(distance: Double, total: Int32) {
        let steps = ScrollScale.steps(distance)
        #expect(steps.reduce(0, +) == total)
        #expect(steps.allSatisfy { $0 != 0 && $0.magnitude <= 5 })
    }
}
