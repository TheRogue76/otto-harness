import Foundation
import HarnessProtocol

/// Writes every agent request to a JSON Lines file per agent session, and deletes old sessions.
public actor Journal {
    public nonisolated let directory: String
    /// Quiet time after which an agent's next request starts a new session.
    public static let idleTimeout: TimeInterval = 120
    private var sessions: [String: (id: String, last: Date)] = [:]

    public init(directory: String) {
        self.directory = directory
    }

    /// Records one handled request taken at `time`; bookkeeping calls (hello, doctor, spikes, the
    /// Control Tower panel's reads) are skipped.
    public func record(
        _ request: RPCRequest, response: RPCResponse, caller: CallerIdentity, milliseconds: Int, waited: Int = 0, at time: Date = Date()
    ) {
        guard !Self.skipped.contains(request.method) else { return }
        let session = sessionID(for: caller, at: time)
        var entry = Self.entry(
            for: request, response: response, caller: caller, session: session, milliseconds: milliseconds, at: time
        )
        if waited > 0 { entry.waited = waited }
        append(entry)
    }

    /// Records what an action came to after its response, when that is more than the response said
    /// or not what it was for.
    public func record(_ line: LaterChanges, of request: RPCRequest, caller: CallerIdentity, at time: Date = Date()) {
        guard let entry = Self.entry(for: line, of: request, caller: caller, session: sessionID(for: caller, at: time), at: time) else { return }
        append(entry)
    }

    /// The entry for an action's last line; nil when it adds nothing.
    package static func entry(for line: LaterChanges, of request: RPCRequest, caller: CallerIdentity, session: String, at time: Date) -> JournalEntry? {
        let hasFailed = line.notices.contains { $0.kind == "failed" }
        guard line.done, !line.notices.isEmpty || line.effect == "noChange" else { return nil }
        var entry = JournalEntry(
            time: time, session: session, agent: caller.displayName, agentKey: caller.key, method: request.method,
            app: PolicyEnforcer.targetApp(of: request), milliseconds: line.milliseconds
        )
        entry.action = request.params?["action"]?.stringValue
        entry.notices = line.notices.isEmpty ? nil : line.notices.map(\.kind)
        entry.afterwards = hasFailed ? "failed" : line.effect ?? "unverifiable"
        return entry
    }

    /// How many steps agents and the user had Otto take on `day`, by the files in `directory`.
    public nonisolated static func steps(in directory: String, on day: Date = Date()) -> Int {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        let decoder = JournalEntry.lineDecoder
        var count = 0
        for file in (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [] where file.hasSuffix(".jsonl") {
            let path = (directory as NSString).appendingPathComponent(file)
            guard let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date, modified >= start,
                  let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                guard let entry = try? decoder.decode(JournalEntry.self, from: Data(line.utf8)) else { continue }
                if entry.time >= start, entry.time < end, entry.afterwards == nil, PolicyEnforcer.actionMethods.contains(entry.method) { count += 1 }
            }
        }
        return count
    }

    /// Deletes session files last written more than `days` days ago.
    public func prune(olderThan days: Int = 30, now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        for file in files where file.hasSuffix(".jsonl") {
            let path = (directory as NSString).appendingPathComponent(file)
            guard let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
                  modified < cutoff else { continue }
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    package static let skipped: Set<String> = [
        HelloMethod.name, DoctorMethod.name, SpikeMethod.name, TowerStateMethod.name, TowerMarkMethod.name, TowerTalkMethod.name,
        TowerBarJoinMethod.name, TowerBarTicketMethod.name, TowerBarMethod.name, TowerBarSayMethod.name, TowerPracticeMethod.name,
        TowerWindowMethod.name, TowerOnScreenMethod.name, TowerModelsMethod.name, TowerOpenMethod.name,
        TowerAnswerMethod.name, TowerRulesMethod.name, TowerPointedMethod.name,
    ]

    /// The session for this agent process: two runs of the same agent are separate sessions.
    package func sessionID(for caller: CallerIdentity, at time: Date) -> String {
        let process = "\(caller.key)#\(caller.agentPID ?? 0)"
        if let current = sessions[process], time.timeIntervalSince(current.last) < Self.idleTimeout {
            sessions[process] = (current.id, max(current.last, time))
            return current.id
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        var id = "\(formatter.string(from: time))-\(Self.slug(caller.displayName))"
        if sessions.values.contains(where: { $0.id == id }) { id += "-\(caller.agentPID ?? 0)" }
        sessions[process] = (id, time)
        return id
    }

    package static func slug(_ name: String) -> String {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.isEmpty ? "agent" : words.joined(separator: "-")
    }

    private func append(_ entry: JournalEntry) {
        guard var line = try? JournalEntry.lineEncoder.encode(entry) else { return }
        line.append(0x0A)
        let manager = FileManager.default
        try? manager.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let path = (directory as NSString).appendingPathComponent("\(entry.session).jsonl")
        if !manager.fileExists(atPath: path) {
            _ = manager.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
    }

    /// The journal entry for a request and its response, with typed and set text left out.
    public static func entry(
        for request: RPCRequest, response: RPCResponse, caller: CallerIdentity, session: String, milliseconds: Int,
        at time: Date
    ) -> JournalEntry {
        let params = request.params
        let result = response.result
        var entry = JournalEntry(
            time: time, session: session, agent: caller.displayName, agentKey: caller.key, method: request.method,
            app: simulatorTarget(of: request) ?? result?["app"]?["name"]?.stringValue ?? PolicyEnforcer.targetApp(of: request),
            window: (result?["window"]?["id"]?.numberValue ?? params?["target"]?["window"]?.numberValue).map { UInt32(windowID: $0) },
            via: result?["via"]?.stringValue, error: response.error, milliseconds: milliseconds
        )
        entry.selector = (params?["element"]).flatMap { try? $0.decode(as: ElementSelector.self) }
        if let node = result?["element"], let ref = node["ref"]?.stringValue, let role = node["role"]?.stringValue {
            entry.element = .init(ref: ref, role: role, label: node["label"]?.stringValue, identifier: node["identifier"]?.stringValue)
        }
        if result?["changes"]?.arrayValue != nil {
            entry.changes = changeCount(in: result) + changeCount(in: result?["destination"])
        }
        if let notices = result?["notices"]?.arrayValue, !notices.isEmpty {
            entry.notices = notices.compactMap { $0["kind"]?.stringValue }
        }

        entry.params = params
        switch request.method {
        case ActMethod.name:
            let action = params?["action"]?.stringValue
            entry.action = action
            if action == ElementAction.key.rawValue {
                entry.value = params?["value"]?.stringValue
            } else if case .object(var fields) = params {
                let given = Self.givenTexts.compactMap { fields.removeValue(forKey: $0)?.stringValue }
                if !given.isEmpty { entry.redactedLength = given.reduce(0) { $0 + $1.count } }
                entry.params = .object(fields)
            }
        case LaunchMethod.name:
            if case .object(var fields) = params {
                let names = fields["environment"]?.objectValue?.keys.sorted() ?? []
                fields["environment"] = .array(names.map(JSONValue.string))
                fields["arguments"] = .number(Double(fields["arguments"]?.arrayValue?.count ?? 0))
                if let open = fields["open"]?.arrayValue {
                    fields["open"] = .array(open.map { item in item.stringValue.map { .string(LaunchMethod.isURL($0) ? WebAddress.recorded($0) : $0) } ?? item })
                }
                entry.params = .object(fields)
            }
            entry.error = response.error.map { RPCError(code: $0.code, message: WebAddress.recording(in: $0.message)) }
        case NavigateMethod.name:
            entry.action = params?["newTab"]?.boolValue == true ? "open" : "go"
            if case .object(var fields) = params, let address = fields["url"]?.stringValue {
                fields["url"] = .string(WebAddress.recorded(address))
                entry.params = .object(fields)
            }
            entry.error = response.error.map { RPCError(code: $0.code, message: WebAddress.recording(in: $0.message)) }
        case AndroidMethod.name:
            entry.action = params?["action"]?.stringValue
        case SimulatorMethod.name:
            entry.action = params?["action"]?.stringValue
            if case .object(var fields) = params {
                if let text = fields["text"]?.stringValue {
                    entry.redactedLength = text.count
                    fields.removeValue(forKey: "text")
                }
                let names = fields["environment"]?.objectValue?.keys.sorted() ?? []
                fields["environment"] = .array(names.map(JSONValue.string))
                fields["arguments"] = .number(Double(fields["arguments"]?.arrayValue?.count ?? 0))
                entry.params = .object(fields)
            }
        case PointerMethod.name, WindowActionMethod.name:
            entry.action = params?["action"]?.stringValue
        case MenuSelectMethod.name, MenuMethod.name:
            let path = params?["path"]?.arrayValue?.compactMap(\.stringValue).joined(separator: " › ") ?? ""
            entry.value = path.isEmpty ? nil : path
            if params?["extras"]?.boolValue == true { entry.action = "extras" }
        case CollectMethod.name:
            entry.selector = (params?["item"]).flatMap { try? $0.decode(as: ElementSelector.self) }
        case FindMethod.name:
            entry.selector = ElementSelector(
                text: params?["text"]?.stringValue, role: params?["role"]?.stringValue,
                identifier: params?["identifier"]?.stringValue, exact: params?["exact"]?.boolValue ?? false
            )
        default:
            break
        }
        if entry.redactedLength != nil, let error = entry.error, !Self.plainErrors.contains(error.code) {
            entry.error?.message = Self.unrecordedMessage
        }
        return entry
    }

    /// The parameters of an action that hold text the agent gave: what it types, sets, chooses or
    /// opens. Only a key combination is recorded.
    private static let givenTexts = ["value", "option"]

    /// The errors whose message is kept for a request that gave a text: those about the agent or
    /// the window and not about what was asked, which can quote it.
    private static let plainErrors: Set<Int> = [
        RPCErrorCode.pairingDenied, RPCErrorCode.permissionMissing, RPCErrorCode.stoppedByUser, RPCErrorCode.blockedByPolicy,
        RPCErrorCode.windowClaimed, RPCErrorCode.inputBusy,
    ]

    /// What stands for any other error's message.
    package static let unrecordedMessage = "The message isn't recorded, since it can hold the text the agent gave."

    /// How many changes an action result, or its destination window's part, lists, counting the
    /// ones left out.
    package static func changeCount(in result: JSONValue?) -> Int {
        let listed = result?["changes"]?.arrayValue?.count ?? 0
        let more = result?["moreChanges"]?.numberValue ?? 0
        return listed + Int(bounded: more)
    }

    /// The `sim:` target a request named, which is what a replay needs rather than Device Hub's name.
    package static func simulatorTarget(of request: RPCRequest) -> String? {
        guard let target = PolicyEnforcer.targetApp(of: request),
              Target.simulatorDevice(in: target) != nil || Target.androidDevice(in: target) != nil else { return nil }
        return target
    }
}
