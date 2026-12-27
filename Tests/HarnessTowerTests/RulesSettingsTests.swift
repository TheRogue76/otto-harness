import Foundation
import HarnessProtocol
import Testing
@testable import HarnessTower

struct RulesSettingsTests {
    @Test func theChoicesAreTheOnesInTheSettings() {
        #expect(RulesSettings.modes.map(\.id) == ["nothing", "chosen", "everything"])
        #expect(RulesSettings.kinds.map(\.id) == ["send", "delete", "pay", "signIn"])
    }

    @Test func aPanelReadsAHelperWithoutRules() throws {
        var state = TowerState(appName: "Otto", allStopped: false, sessions: [], stopped: [], recent: [], requests: [], paired: [], missing: [], stopShortcut: nil)
        #expect(try JSONDecoder().decode(TowerState.self, from: JSONEncoder().encode(state)).rules == nil)
        state.rules = TowerState.Rules(mode: "chosen", kinds: ["send"], dryRun: true, hidesPasswords: false)
        #expect(try JSONDecoder().decode(TowerState.self, from: JSONEncoder().encode(state)).rules == state.rules)
    }
}
