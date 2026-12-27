import Foundation
@testable import HarnessCore
import HarnessProtocol
import Testing

@Suite struct StepsTodayTests {
    @Test func onlyTodaysStepsAreCounted() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("steps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        func entry(_ method: String, _ time: Date, afterwards: String? = nil) -> JournalEntry {
            var entry = JournalEntry(time: time, session: "s", agent: "Test", agentKey: "k", method: method, milliseconds: 1)
            entry.afterwards = afterwards
            return entry
        }
        let entries = [
            entry(ActMethod.name, now), entry(PointerMethod.name, now), entry(SnapshotMethod.name, now), entry(ActMethod.name, now, afterwards: "changed"),
            entry(ActMethod.name, now.addingTimeInterval(-2 * 86_400)),
        ]
        let lines = try entries.map { String(decoding: try JournalEntry.lineEncoder.encode($0), as: UTF8.self) } + ["not an entry"]
        try lines.joined(separator: "\n").write(to: folder.appendingPathComponent("s.jsonl"), atomically: true, encoding: .utf8)
        #expect(Journal.steps(in: folder.path, on: now) == 2)
        #expect(Journal.steps(in: folder.path + "/none", on: now) == 0)
    }

    @Test func theKeysForTheTalkBarAreKept() throws {
        let name = "talk-shortcut-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(SettingsStore(defaults: defaults).talkShortcut == .controlSpace)
        SettingsStore(defaults: defaults).talkShortcut = .optionSpace
        #expect(SettingsStore(defaults: defaults).talkShortcut == .optionSpace)
    }
}
