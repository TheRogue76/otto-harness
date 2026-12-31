import Foundation
import HarnessProtocol

/// The user's own OpenCode, signed in as they are, over the Agent Client Protocol and kept running
/// between requests. It gets Otto's instructions in place of its own and none of its tools, and its
/// conversations are deleted, so they don't show among the user's.
public final class OpenCodeThinker: Thinker, @unchecked Sendable {
    public let name = "OpenCode"
    private let program: URL
    private let model: String
    private let directory: URL
    private let lock = NSLock()
    /// Held while something is asked, so that nothing else is meanwhile.
    private let asking = NSLock()
    private var running: Running?

    private struct Running {
        var process: Process
        var input: FileHandle
        var output: LineReader
        var session: String?
    }

    private var lastID = 0

    /// Where the program may be, since an app doesn't have the shell's list of folders.
    public static func find(home: String = HarnessPaths.homeDirectory) -> URL? {
        #if os(Linux)
        UserPrograms.find("opencode", home: home)
        #else
        ["\(home)/.opencode/bin", "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.bun/bin", "\(home)/.npm-global/bin", "/usr/bin"]
            .map { "\($0)/opencode" }.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
        #endif
    }

    /// The program at `program`, answering with `model`, or with its own choice when that is empty,
    /// and working in the empty folder `directory`.
    public init(program: URL, model: String, directory: URL) {
        (self.program, self.model, self.directory) = (program, model, directory)
    }

    deinit { running?.process.terminate() }

    /// The models it can use, each as provider/name.
    public static func models(of program: URL) throws -> [String] {
        try CommandRunner.run(program.path, ["models"], timeout: 20).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains("/") && !$0.contains(" ") }
    }

    /// The settings it runs with, over the user's own: one agent with Otto's instructions, and no
    /// tool of any kind.
    static var configuration: JSONValue {
        let nothing: [String: JSONValue] = ["tools": .object(["*": .bool(false)]), "permission": .object(["*": .string("deny")])]
        let agent = nothing.merging([
            "mode": .string("primary"), "description": .string("Writes lines for Otto"), "prompt": .string(ThinkingLoop.instructions),
        ]) { $1 }
        return .object(nothing.merging(["share": .string("disabled"), "default_agent": .string("otto"), "agent": .object(["otto": .object(agent)])]) { $1 })
    }

    public func prepare() {
        asking.withLock { _ = try? started() }
    }

    public func cancel() {
        let stopped = lock.withLock {
            defer { running = nil }
            return running
        }
        stopped?.process.terminate()
    }

    /// Whether the program said that it passes pictures on, taken to be so until it is asked.
    public var takesPictures: Bool { lock.withLock { passesPictures } }
    private var passesPictures = true

    public func ask(_ message: String, picture: String?, startsAnew: Bool, hear: (String) throws -> Void) throws {
        asking.lock()
        defer { asking.unlock() }
        let agent = try started()
        if startsAnew || agent.session == nil { try openSession(agent) }
        guard let session = lock.withLock({ running?.session }) else { throw stopped }
        let shown = takesPictures ? picture : nil
        let text = picture != nil && shown == nil ? message + Self.unseen : message
        let image: [JSONValue] = shown.map { [.object(["type": .string("image"), "mimeType": .string("image/png"), "data": .string($0)])] } ?? []
        let prompt: JSONValue = .array([.object(["type": .string("text"), "text": .string(text)])] + image)
        let result = try call("session/prompt", ["sessionId": .string(session), "prompt": prompt], on: agent) { event in
            if let text = Self.text(in: event) { try hear(text) }
        }
        if result["stopReason"]?.stringValue == "refusal" { throw ThinkerProblem("OpenCode: the model refused.") }
    }

    /// Deletes the conversation before and starts another, with the model asked for.
    private func openSession(_ agent: Running) throws {
        if let old = agent.session { _ = try? call("session/delete", ["sessionId": .string(old)], on: agent) }
        let made = try call("session/new", ["cwd": .string(directory.path), "mcpServers": .array([])], on: agent)
        guard let id = made["sessionId"]?.stringValue else { throw stopped }
        lock.withLock { running?.session = id }
        guard Self.mode(in: made) == "otto" else {
            cancel()
            throw ThinkerProblem("This OpenCode can't be kept from using its own tools, so Otto doesn't use it. A newer version may.")
        }
        if !model.isEmpty { _ = try call("session/set_config_option", ["sessionId": .string(id), "configId": .string("model"), "value": .string(model)], on: agent) }
    }

    /// The agent a new conversation has, which has to be the one without tools.
    static func mode(in made: JSONValue) -> String? {
        made["configOptions"]?.arrayValue?.first { $0["id"]?.stringValue == "mode" }?["currentValue"]?.stringValue
    }

    /// The text an event adds to the answer; nil when it adds none, as for the model's thoughts.
    static func text(in event: JSONValue) -> String? {
        guard event["method"]?.stringValue == "session/update", let update = event["params"]?["update"],
              update["sessionUpdate"]?.stringValue == "agent_message_chunk" else { return nil }
        return update["content"]?["text"]?.stringValue
    }

    private var stopped: ThinkerProblem { ThinkerProblem("OpenCode stopped. Run opencode in Terminal once to see that it works and that you are signed in.") }

    /// Sends a request and gives its result, passing on what comes before it and turning down
    /// everything it asks for.
    private func call(_ method: String, _ params: [String: JSONValue], on agent: Running, event: (JSONValue) throws -> Void = { _ in }) throws -> JSONValue {
        let id = lock.withLock {
            lastID += 1
            return lastID
        }
        try Self.send(["id": .number(Double(id)), "method": .string(method), "params": .object(params)], to: agent)
        while let line = agent.output.next() {
            guard let message = try? JSONDecoder().decode(JSONValue.self, from: line) else { continue }
            if message["method"] != nil {
                if let asked = message["id"] { try Self.send(["id": asked, "result": .object(["outcome": .object(["outcome": .string("cancelled")])])], to: agent) }
                try event(message)
            } else if message["id"]?.numberValue == Double(id) {
                if let problem = message["error"] { throw ThinkerProblem("OpenCode: \(problem["message"]?.stringValue ?? "it couldn't answer")") }
                return message["result"] ?? .object([:])
            }
        }
        cancel()
        throw stopped
    }

    private static func send(_ fields: [String: JSONValue], to agent: Running) throws {
        try agent.input.write(contentsOf: try JSONEncoder().encode(JSONValue.object(fields.merging(["jsonrpc": .string("2.0")]) { $1 })) + Data("\n".utf8))
    }

    private func started() throws -> Running {
        if let running = lock.withLock({ running }), running.process.isRunning { return running }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let process = Process()
        process.executableURL = program
        process.arguments = ["acp"]
        process.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        #if os(Linux)
        environment["PATH"] = UserPrograms.path(for: program, home: HarnessPaths.homeDirectory)
        #else
        environment["PATH"] = "\(program.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        #endif
        environment["OPENCODE_CONFIG_CONTENT"] = String(decoding: try JSONEncoder().encode(Self.configuration), as: UTF8.self)
        process.environment = environment
        let (input, output) = (Pipe(), Pipe())
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw ThinkerProblem("OpenCode couldn't be started: \(error.localizedDescription)")
        }
        let new = Running(process: process, input: input.fileHandleForWriting, output: LineReader(output.fileHandleForReading))
        lock.withLock { running = new }
        let client: JSONValue = .object(["name": .string("otto"), "version": .string(HarnessVersion.string)])
        let able = try call("initialize", ["protocolVersion": .number(1), "clientCapabilities": .object([:]), "clientInfo": client], on: new)
        let takes = able["agentCapabilities"]?["promptCapabilities"]?["image"]
        lock.withLock { if case .bool(true)? = takes { passesPictures = true } else { passesPictures = false } }
        deleteLeftovers(on: new)
        return new
    }

    /// Deletes the conversations in Otto's own folder that an earlier run was stopped before it could.
    private func deleteLeftovers(on agent: Running) {
        guard let listed = try? call("session/list", ["cwd": .string(directory.path)], on: agent)["sessions"]?.arrayValue else { return }
        for session in listed where session["cwd"]?.stringValue == directory.path {
            if let id = session["sessionId"] { _ = try? call("session/delete", ["sessionId": id], on: agent) }
        }
    }
}
