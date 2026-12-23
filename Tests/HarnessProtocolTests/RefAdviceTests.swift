import Foundation
import HarnessProtocol
import Testing

struct RefAdviceTests {
    @Test func theMessagesStayAsTheyWere() {
        #expect(
            RefAdvice.unknown("e12", for: "Calculator")
                == "Unknown ref e12 for Calculator. Refs come from snapshot or find on the same app and end when the app quits; take a new snapshot."
        )
        #expect(
            RefAdvice.unknown("e12", for: "Pixel 8", device: true)
                == "Unknown ref e12 for Pixel 8. Refs come from snapshot or find on the same device; take a new snapshot."
        )
        #expect(RefAdvice.stale("e12", of: "Calculator") == "e12 is from before the helper restarted; take a new snapshot of Calculator.")
        #expect(RefAdvice.gone("e12", in: "Calculator") == "e12 no longer exists in Calculator; take a new snapshot.")
    }

    @Test func eachIsKnownByItsFixedParts() {
        let unknown = RefAdvice.unknown("e3", for: "A; B")
        #expect(unknown.hasPrefix(RefAdvice.unknownStart) && unknown.hasSuffix(RefAdvice.ending))
        #expect(RefAdvice.stale("e3", of: "A").contains(RefAdvice.staleMiddle))
        let gone = RefAdvice.gone("e3", in: "A")
        #expect(gone.contains(RefAdvice.goneMiddle) && gone.hasSuffix(RefAdvice.ending))
    }
}
