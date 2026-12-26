import Foundation
import HarnessProtocol
import Testing

struct RefAdviceTests {
    @Test func theMessagesStayAsTheyWere() {
        #expect(
            RefAdvice.unknown("e12", for: "Calculator")
                == "Unknown ref e12 for Calculator. Refs come from look or find on the same app and end when the app quits; look again."
        )
        #expect(
            RefAdvice.unknown("e12", for: "Pixel 8", device: true)
                == "Unknown ref e12 for Pixel 8. Refs come from look or find on the same device; look again."
        )
        #expect(RefAdvice.stale("e12", of: "Calculator") == "e12 is from before the helper restarted; look again at Calculator.")
        #expect(RefAdvice.gone("e12", in: "Calculator") == "e12 no longer exists in Calculator; look again.")
    }

    @Test func eachIsKnownByItsFixedParts() {
        let unknown = RefAdvice.unknown("e3", for: "A; B")
        #expect(unknown.hasPrefix(RefAdvice.unknownStart) && unknown.hasSuffix(RefAdvice.ending))
        #expect(RefAdvice.stale("e3", of: "A").contains(RefAdvice.staleMiddle))
        let gone = RefAdvice.gone("e3", in: "A")
        #expect(gone.contains(RefAdvice.goneMiddle) && gone.hasSuffix(RefAdvice.ending))
    }
}
