#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
@testable import HarnessCore

struct WindowCoverTests {
    private let frame = CGRect(x: 100, y: 100, width: 800, height: 600)

    @Test func aWindowUnderOneAsLargeIsHidden() {
        #expect(WindowCover.hides(frame, under: [frame]))
        #expect(WindowCover.hides(frame, under: [CGRect(x: 0, y: 0, width: 2000, height: 1200)]))
        #expect(!WindowCover.hides(frame, under: []))
    }

    @Test func severalWindowsHideItTogether() {
        let left = CGRect(x: 0, y: 0, width: 500, height: 900)
        let right = CGRect(x: 450, y: 50, width: 700, height: 900)
        #expect(!WindowCover.hides(frame, under: [left]))
        #expect(!WindowCover.hides(frame, under: [right]))
        #expect(WindowCover.hides(frame, under: [left, right]))
    }

    @Test func aStripThatStillShowsCounts() {
        #expect(!WindowCover.hides(frame, under: [CGRect(x: 100, y: 130, width: 800, height: 570)]))
        #expect(!WindowCover.hides(frame, under: [CGRect(x: 0, y: 0, width: 890, height: 1200)]))
        #expect(WindowCover.hides(frame, under: [CGRect(x: 101, y: 101, width: 798, height: 598)]))
        #expect(!WindowCover.hides(frame, under: [CGRect(x: 300, y: 300, width: 100, height: 100)]))
    }
}
