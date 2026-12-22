import Testing
@testable import HarnessCore
@testable import HarnessMac

struct SharedReadTests {
    @Test func aSearchReadsAtLeastWhatACaptureReads() {
        #expect(ElementResolver.searchLimits.covers(Settle.Capture.limits))
    }
}
