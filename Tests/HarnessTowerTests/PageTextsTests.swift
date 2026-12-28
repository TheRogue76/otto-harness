import Foundation
import HarnessProtocol
@testable import HarnessTower
import Testing

struct PageTextsTests {
    private func session(quietFor: Double = 2, runningFor: Double = 75, stopped: Bool = false) -> TowerState.Session {
        .init(key: "a", name: "Trail Agent", app: nil, steps: 4, lastStep: "press \"Save\"", quietFor: quietFor, runningFor: runningFor, stopped: stopped)
    }

    private func tower(_ sessions: [TowerState.Session] = [], allStopped: Bool = false, missing: [PermissionsMethod.Item] = []) -> TowerState {
        .init(appName: "Otto", allStopped: allStopped, sessions: sessions, stopped: [], recent: [], requests: [], paired: [], missing: missing, stopShortcut: nil)
    }

    private func window(_ apps: TowerWindowState.Apps = .init(), stepsToday: Int? = nil) -> TowerWindowState {
        .init(tower: tower(), stepsToday: stepsToday, steps: [], apps: apps, onScreen: .init(outline: true, outlinesReads: false, drivingPanel: true))
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 5) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    @Test func homeSaysWhetherOttoCanWork() {
        #expect(PageTexts.readiness(tower()).title == "Otto is ready")
        let one = PermissionsMethod.Item(id: "a", name: "Screenshots", state: .missing, detail: "")
        let two = PermissionsMethod.Item(id: "b", name: "Input", state: .missing, detail: "")
        #expect(PageTexts.readiness(tower(missing: [one])).title == "Otto needs one permission")
        #expect(PageTexts.readiness(tower(missing: [one, two])).title == "Otto needs 2 permissions")
        #expect(PageTexts.readiness(tower(missing: [one, two])).detail == "Missing: Screenshots, Input")
    }

    @Test func onlyAgentsThatAreNotStoppedAreDriving() {
        #expect(PageTexts.driving(tower()) == nil)
        #expect(PageTexts.driving(tower([session(), session(stopped: true)])) == "1 driving")
        #expect(PageTexts.driving(tower([session()], allStopped: true)) == nil)
    }

    @Test func theNumbersSayWhenThereIsNothing() {
        #expect(PageTexts.steps(window()) == "–")
        #expect(PageTexts.steps(window(stepsToday: 7)) == "7")
        #expect(PageTexts.rules(window()) == "None")
        #expect(PageTexts.rules(window(.init(blocked: ["Vault"], readOnly: ["Mail", "Chat"]))) == "3")
        var state = window(.init(blocked: ["Vault"]))
        for (mode, count) in [("nothing", "1"), ("chosen", "3"), ("everything", "2")] {
            state.tower.rules = .init(mode: mode, kinds: ["send", "pay"], dryRun: false, hidesPasswords: true)
            #expect(PageTexts.rules(state) == count)
        }
    }

    @Test func appsAreListedWithHowTheyAreKept() {
        let apps = PageTexts.apps(.init(blocked: ["Vault"], readOnly: ["Mail"]))
        #expect(apps.map(\.name) == ["Vault", "Mail"])
        #expect(apps.map(\.how) == ["Hidden from agents", "Read only"])
    }

    @Test func timesNameTheDayAndYearOnlyWhenNeeded() throws {
        let now = try date(2026, 5, 4, 18)
        #expect(PageTexts.time(try date(2026, 5, 4), now: now) == "09:05")
        #expect(PageTexts.time(try date(2026, 5, 3), now: now).hasPrefix("3 "))
        #expect(!PageTexts.allowed(.init(key: "a", name: "Trail Agent", allowedAt: try date(2026, 2, 3)), now: now).contains("2026"))
        #expect(PageTexts.allowed(.init(key: "a", name: "Trail Agent", allowedAt: try date(2025, 2, 3)), now: now).contains("2025"))
    }

    @Test func anAgentsLineSaysWhenHowManyAndForHowLong() {
        #expect(PageTexts.progress(session()) == "now · step 4 · 01:15")
        #expect(PageTexts.progress(session(quietFor: 40, runningFor: 3700)) == "40 s ago · step 4 · 1:01:40")
        #expect(PageTexts.progress(session(stopped: true)) == "stopped · step 4 · 01:15")
        #expect(PageTexts.ago(200) == "3 min ago")
        #expect(PageTexts.ago(7300) == "2 h ago")
    }

    @Test func aThinkerThatIsNotReadySaysWhy() {
        let thinker = UnreadyThinker(name: "trail-large-1", problem: "The keyring is locked.")
        #expect(throws: (any Error).self) { try thinker.ask("hello", picture: nil, startsAnew: true) { _ in } }
        do { try thinker.ask("hello", picture: nil, startsAnew: true) { _ in } } catch { #expect(error.localizedDescription == "The keyring is locked.") }
    }
}
