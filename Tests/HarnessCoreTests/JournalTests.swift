import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore

private let caller = CallerIdentity(displayName: "Claude Code", key: "Claude Code|Q6L2SF6YDW|com.anthropic.claude-code", chain: [])

private func act(_ action: String, value: String?, app: String = "Notes") -> RPCRequest {
    var params: [String: JSONValue] = [
        "target": .object(["app": .string(app)]),
        "action": .string(action),
        "element": .object(["text": .string("Body"), "exact": .bool(false)]),
    ]
    if let value { params["value"] = .string(value) }
    return RPCRequest(id: 1, method: ActMethod.name, params: .object(params))
}

private let pressed = RPCResponse(id: 1, result: .object([
    "app": .object(["name": .string("Notes"), "pid": .number(42)]),
    "window": .object(["id": .number(7)]),
    "element": .object(["ref": .string("k3"), "role": .string("AXTextArea"), "label": .string("Body")]),
    "performed": .string("typed “my secret phrase” into textarea “Body” (k3)"),
    "via": .string("AX"),
    "changes": .array([.object(["kind": .string("changed")])]),
    "moreChanges": .number(2),
    "notices": .array([.object(["kind": .string("editing"), "message": .string("…")])]),
]))

struct JournalTests {
    @Test func aWindowIDKeepsAllItsBitsAndNoNumberIsTooLarge() {
        let cases: [(id: Double, kept: UInt32, more: Double, count: Int)] = [
            (4_141_263_551, 4_141_263_551, 1e300, 2_147_483_647), (4_294_967_295, 4_294_967_295, 2, 2), (1e20, 4_294_967_295, 0, 0),
            (-5, 0, -1e300, -2_147_483_648), (7.9, 7, 3, 3),
        ]
        for (id, kept, more, count) in cases {
            let response = RPCResponse(id: 1, result: .object([
                "window": .object(["id": .number(id)]), "changes": .array([]), "moreChanges": .number(more), "shownCount": .number(more),
            ]))
            let entry = Journal.entry(for: act("press", value: nil), response: response, caller: caller, session: "s", milliseconds: 1, at: Date())
            #expect(entry.window == kept && entry.changes == count)
            for method in [ActMethod.name, SnapshotMethod.name] {
                let activity = ActivityDescriber.entry(for: RPCRequest(id: 1, method: method, params: nil), response: response, agentKey: "k", agentName: "Codex")
                #expect(activity?.windowID == kept)
            }
        }
    }

    @Test func noErrorCarriesATextTheAgentGaveIntoTheJournal() throws {
        let secret = "hunter2 hunter2 hunter2 hunter2 hunter2 hunter2 hunter2 hunter2"
        func thrown(_ body: () throws -> Void) -> RPCError {
            do { try body() } catch { return error as? RPCError ?? RPCError(code: RPCErrorCode.internalError, message: "\(error)") }
            return RPCError(code: RPCErrorCode.internalError, message: secret)
        }
        let errors = [
            SetValue.failure(name: "textfield “Code” (k3)", role: "AXTextField", held: secret),
            thrown { _ = try ControlValue.isOn(secret, for: "switch") }, thrown { _ = try ControlValue.number(secret, for: "slider") },
            OptionChoice.missing(secret, in: [secret], of: "popup"), OptionChoice.ambiguous(secret, [secret, secret], of: "popup"),
            RPCError(code: RPCErrorCode.disabled, message: "“\(secret)” in popup is disabled, so nothing was chosen."),
            RPCError(code: RPCErrorCode.failed, message: "“\(secret)” was pressed in popup."),
            RPCError(code: RPCErrorCode.notFound, message: "There is no file at /tmp/\(secret), so nothing was chosen."),
            RPCError(code: RPCErrorCode.internalError, message: "A message no one has written yet: \(secret)"),
        ]
        for action in ElementAction.allCases where action != .key {
            for field in ["value", "option"] {
                for error in errors {
                    let request = RPCRequest(id: 1, method: ActMethod.name, params: .object([
                        "target": .object(["app": .string("Notes")]), "action": .string(action.rawValue), field: .string(secret),
                    ]))
                    let entry = Journal.entry(for: request, response: RPCResponse(id: 1, error: error), caller: caller, session: "s", milliseconds: 1, at: Date())
                    let line = String(decoding: try JournalEntry.lineEncoder.encode(entry), as: UTF8.self)
                    #expect(!line.contains("hunter2"), "\(action) \(field): \(error.message)")
                    #expect(entry.redactedLength == secret.count && entry.error?.code == error.code)
                }
            }
        }
    }

    @Test func anAddressIsRecordedWithoutWhatCanHoldASecret() throws {
        func entry(_ method: String, _ params: [String: JSONValue], error: String? = nil) throws -> (entry: JournalEntry, line: String) {
            let request = RPCRequest(id: 1, method: method, params: .object(params.merging(["target": .object(["app": .string("Browser")])]) { $1 }))
            let response = error.map { RPCResponse(id: 1, error: RPCError(code: RPCErrorCode.failed, message: $0)) } ?? RPCResponse(id: 1, result: .object([:]))
            let entry = Journal.entry(for: request, response: response, caller: caller, session: "s", milliseconds: 1, at: Date())
            return (entry, String(decoding: try JournalEntry.lineEncoder.encode(entry), as: UTF8.self))
        }
        let address = "https://ada:hunter2@example.com/a?token=hunter2#hunter2"
        let go = try entry(NavigateMethod.name, ["url": .string(address)], error: "https://example.com/a?token=hunter2 didn't load: “https://example.com/a?token=hunter2”")
        #expect(go.entry.params?["url"]?.stringValue == "https://example.com/a?…" && go.entry.action == "go" && !go.line.contains("hunter2"))
        #expect(go.entry.error?.message == "https://example.com/a?… didn't load: “https://example.com/a?…”")
        #expect(try entry(NavigateMethod.name, ["url": .string("https://example.com/"), "newTab": .bool(true)]).entry.action == "open")
        let launch = try entry(LaunchMethod.name, ["app": .string("Browser"), "open": .array([.string(address), .string("/tmp/what?.txt")])], error: "no \(address)")
        #expect(launch.entry.params?["open"]?.arrayValue?.compactMap(\.stringValue) == ["https://example.com/a?…", "/tmp/what?.txt"] && !launch.line.contains("hunter2"))
    }

    @Test func anErrorAboutTheAgentOrTheWindowKeepsItsMessage() {
        let stopped = RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent.")
        let entry = Journal.entry(
            for: act("set-value", value: "x"), response: RPCResponse(id: 1, error: stopped), caller: caller, session: "s", milliseconds: 1, at: Date()
        )
        #expect(entry.error == stopped)
    }

    @Test func typedTextIsNeverRecorded() throws {
        let entry = Journal.entry(
            for: act("type", value: "my secret phrase"), response: pressed, caller: caller, session: "s", milliseconds: 12, at: Date()
        )
        #expect(entry.value == nil)
        #expect(entry.redactedLength == 16)
        #expect(entry.params?["value"] == nil)
        #expect(entry.params?["action"]?.stringValue == "type")
        let line = String(decoding: try JournalEntry.lineEncoder.encode(entry), as: UTF8.self)
        #expect(!line.contains("secret"))
        #expect(!line.contains("\n"))
    }

    @Test func pastedTextIsRedactedToo() throws {
        let entry = Journal.entry(for: act("paste", value: "card 4242"), response: pressed, caller: caller, session: "s", milliseconds: 1, at: Date())
        #expect(entry.value == nil)
        #expect(entry.redactedLength == 9)
        let line = String(decoding: try JournalEntry.lineEncoder.encode(entry), as: UTF8.self)
        #expect(!line.contains("4242"))
    }

    @Test func setValuesAreRedactedToo() {
        let entry = Journal.entry(for: act("set-value", value: "hunter2"), response: pressed, caller: caller, session: "s", milliseconds: 1, at: Date())
        #expect(entry.value == nil)
        #expect(entry.redactedLength == 7)
    }

    @Test func recordsWhatHappened() {
        let entry = Journal.entry(for: act("key", value: "cmd+s"), response: pressed, caller: caller, session: "s", milliseconds: 5, at: Date())
        #expect(entry.value == "cmd+s")
        #expect(entry.app == "Notes")
        #expect(entry.window == 7)
        #expect(entry.action == "key")
        #expect(entry.selector == ElementSelector(text: "Body"))
        #expect(entry.element == .init(ref: "k3", role: "AXTextArea", label: "Body", identifier: nil))
        #expect(entry.via == "AX")
        #expect(entry.changes == 3)
        #expect(entry.notices == ["editing"])
    }

    @Test func whatAnActionCameToAfterItsAnswerIsRecorded() {
        let request = act("set-value", value: "secret")
        func entry(_ line: LaterChanges) -> JournalEntry? {
            Journal.entry(for: line, of: request, caller: caller, session: "s", at: Date())
        }
        #expect(entry(LaterChanges(request: 1, milliseconds: 400, done: true, effect: "confirmed")) == nil)
        let back = Notice(kind: "valueReverted", message: "It holds “old” again.")
        let reverted = entry(LaterChanges(request: 1, notices: [back], milliseconds: 400, done: true, effect: "noChange"))
        #expect(reverted?.afterwards == "noChange" && reverted?.notices == ["valueReverted"] && reverted?.action == "set-value")
        #expect(reverted?.value == nil && reverted?.params == nil)
        let failed = entry(LaterChanges(request: 1, notices: [Notice(kind: "failed", message: "Gone.")], milliseconds: 400, done: true))
        #expect(failed?.afterwards == "failed")
    }

    @Test func failuresKeepTheError() {
        let refused = RPCResponse(id: 1, error: RPCError(code: RPCErrorCode.blockedByPolicy, message: "read-only"))
        let entry = Journal.entry(for: act("press", value: nil, app: "Mail"), response: refused, caller: caller, session: "s", milliseconds: 1, at: Date())
        #expect(entry.app == "Mail")
        #expect(entry.error?.code == RPCErrorCode.blockedByPolicy)
    }

    @Test func launchSecretsAreLeftOut() {
        let request = RPCRequest(id: 1, method: LaunchMethod.name, params: .object([
            "app": .string("MyApp"), "arguments": .array([.string("--token=abc123")]),
            "environment": .object(["API_KEY": .string("sk-secret")]), "open": .array([]), "activate": .bool(false),
        ]))
        let entry = Journal.entry(for: request, response: RPCResponse(id: 1, result: .object([:])), caller: caller, session: "s", milliseconds: 1, at: Date())
        let line = String(decoding: (try? JournalEntry.lineEncoder.encode(entry)) ?? Data(), as: UTF8.self)
        #expect(!line.contains("abc123") && !line.contains("sk-secret"))
        #expect(line.contains("API_KEY"))
    }

    @Test func dragsCountChangesInTheWindowTheyEndedIn() {
        let request = RPCRequest(id: 1, method: PointerMethod.name, params: .object([
            "target": .object(["app": .string("Finder")]), "action": .string("drag"),
            "toTarget": .object(["app": .string("TextEdit"), "window": .number(455)]),
        ]))
        let response = RPCResponse(id: 1, result: .object([
            "app": .object(["name": .string("Finder"), "pid": .number(10)]),
            "changes": .array([.object(["kind": .string("removed")])]), "moreChanges": .number(0),
            "destination": .object(["changes": .array([.object(["kind": .string("added")])]), "moreChanges": .number(2)]),
        ]))
        let entry = Journal.entry(for: request, response: response, caller: caller, session: "s", milliseconds: 1, at: Date())
        #expect(entry.changes == 4)
        #expect(entry.app == "Finder")
        #expect(entry.params?["toTarget"]?["window"]?.numberValue == 455)
    }

    @Test func menuPathsAreJoined() {
        let request = RPCRequest(id: 1, method: MenuSelectMethod.name, params: .object([
            "app": .string("TextEdit"), "path": .array([.string("File"), .string("Save…")]),
        ]))
        let entry = Journal.entry(for: request, response: RPCResponse(id: 1, result: .object([:])), caller: caller, session: "s", milliseconds: 1, at: Date())
        #expect(entry.value == "File › Save…")
    }

    @Test func sessionsSplitAfterQuietTime() async {
        let journal = Journal(directory: NSTemporaryDirectory())
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let first = await journal.sessionID(for: caller, at: start)
        let same = await journal.sessionID(for: caller, at: start.addingTimeInterval(60))
        let next = await journal.sessionID(for: caller, at: start.addingTimeInterval(60 + Journal.idleTimeout + 1))
        #expect(first == same)
        #expect(first != next)
        #expect(first.hasSuffix("-claude-code"))
        var other = caller
        other.agentPID = 4242
        let parallel = await journal.sessionID(for: other, at: start.addingTimeInterval(61))
        #expect(parallel != same)
        #expect(Journal.slug("pi") == "pi")
        #expect(Journal.slug("Terminal (typed by you)") == "terminal-typed-by-you")
    }

    @Test func recordsReadsBackAndPrunes() async throws {
        let directory = NSTemporaryDirectory() + "journal-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: directory) }
        let journal = Journal(directory: directory)
        await journal.record(act("type", value: "hello"), response: pressed, caller: caller, milliseconds: 3)
        await journal.record(act("press", value: nil), response: pressed, caller: caller, milliseconds: 4)
        await journal.record(RPCRequest(id: 9, method: HelloMethod.name, params: nil), response: pressed, caller: caller, milliseconds: 1)

        let sessions = JournalReader.sessions(in: directory)
        #expect(sessions.count == 1)
        #expect(sessions.first?.entries == 2)
        #expect(sessions.first?.apps == ["Notes"])
        let entries = try JournalReader.entries(of: try #require(sessions.first?.id), in: directory)
        #expect(entries.map(\.action) == ["type", "press"])

        let file = (directory as NSString).appendingPathComponent("\(sessions[0].id).jsonl")
        let permissions = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-31 * 86_400)], ofItemAtPath: file)
        await journal.prune()
        #expect(JournalReader.sessions(in: directory).isEmpty)
    }

    @Test func timesKeepTheirMilliseconds() throws {
        let time = Date(timeIntervalSince1970: 1_797_974_102.125)
        let entry = JournalEntry(time: time, session: "s", agent: "Claude Code", agentKey: "k", method: "act", milliseconds: 69)
        let line = String(decoding: try JournalEntry.lineEncoder.encode(entry), as: UTF8.self)
        #expect(line.contains(#""time":"2026-12-22T21:15:02.125Z""#))
        let decoded = try JournalEntry.lineDecoder.decode(JournalEntry.self, from: Data(line.utf8))
        #expect(abs(decoded.time.timeIntervalSince(time)) < 0.0005)
    }

    @Test func linesWithWholeSecondsStillRead() throws {
        let old = #"{"agent":"Claude Code","agentKey":"k","method":"act","milliseconds":321,"session":"s","time":"2026-12-22T21:15:02Z"}"#
        let entry = try JournalEntry.lineDecoder.decode(JournalEntry.self, from: Data(old.utf8))
        #expect(entry.time == Date(timeIntervalSince1970: 1_797_974_102))
        #expect(entry.milliseconds == 321)
    }

    @Test func recordsTheStartItIsGiven() async throws {
        let directory = NSTemporaryDirectory() + "journal-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: directory) }
        let journal = Journal(directory: directory)
        let started = Date(timeIntervalSince1970: 1_797_974_102.456)
        await journal.record(act("press", value: nil), response: pressed, caller: caller, milliseconds: 4, at: started)
        let session = try #require(JournalReader.sessions(in: directory).first)
        let entry = try #require(try JournalReader.entries(of: session.id, in: directory).first)
        #expect(abs(entry.time.timeIntervalSince(started)) < 0.0005)
        #expect(entry.milliseconds == 4)
        #expect(session.started == entry.time)
    }
}
