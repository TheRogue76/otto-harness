import Testing
@testable import HarnessLinuxHelper

struct AgentStepsTests {
    @Test func aStepIsRecentForAWhile() async throws {
        let steps = AgentSteps()
        #expect(!steps.isRecent())
        steps.note()
        #expect(steps.isRecent())
        try await Task.sleep(for: .milliseconds(20))
        #expect(!steps.isRecent(.milliseconds(10)))
    }
}
