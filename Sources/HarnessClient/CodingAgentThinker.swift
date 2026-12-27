import Foundation
import HarnessProtocol

/// The user's own Claude Code, started as they installed it and signed in as they are, and kept
/// running between requests. It gets none of its tools, settings or servers: it only writes lines.
public final class CodingAgentThinker: Thinker, @unchecked Sendable {
    public let name = "Claude Code"
    private let program: URL
    private let model: String
    private let directory: URL
    private let lock = NSLock()
    private var running: Running?

    /// A started process and its pipes.
    private struct Running {
        var process: Process
        var input: FileHandle
        var output: LineReader
        var requests = 0
    }

    /// How many requests one process answers before a new one takes over, since each is kept in
    /// its conversation.
    private static let requestsKept = 20

    /// Where the program may be, since an app doesn't have the shell's list of folders.
    public static func find(home: String = HarnessPaths.homeDirectory) -> URL? {
        #if os(Linux)
        UserPrograms.find("claude", home: home)
        #else
        ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude", "/usr/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
        #endif
    }

    /// The agent at `program`, answering with `model` and working in the empty folder `directory`.
    public init(program: URL, model: String, directory: URL) {
        (self.program, self.model, self.directory) = (program, model, directory)
    }

    deinit { running?.process.terminate() }

    /// What the program is started with.
    static func arguments(model: String) -> [String] {
        [
            "--print", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
            "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence",
            "--system-prompt", ThinkingLoop.instructions, "--model", model,
        ]
    }

    public func prepare() { _ = try? started() }

    public func cancel() {
        let stopped = lock.withLock {
            defer { running = nil }
            return running
        }
        stopped?.process.terminate()
    }

    public let takesPictures = true

    public var remembers: Int {
        lock.withLock { running.map { $0.process.isRunning && $0.requests < Self.requestsKept ? $0.requests : 0 } ?? 0 }
    }

    public func ask(_ message: String, picture: String?, startsAnew: Bool, hear: (String) throws -> Void) throws {
        if startsAnew, lock.withLock({ (running?.requests ?? 0) >= Self.requestsKept }) { cancel() }
        let agent = try started()
        if startsAnew { lock.withLock { running?.requests += 1 } }
        let content: JSONValue = .array([.object(["type": .string("text"), "text": .string(message)])] + (picture.map { [ModelThinker.image($0, isAnthropic: true)] } ?? []))
        let sent: JSONValue = .object(["type": .string("user"), "message": .object(["role": .string("user"), "content": content])])
        try agent.input.write(contentsOf: try JSONEncoder().encode(sent) + Data("\n".utf8))
        while let line = agent.output.next() {
            guard let event = try? JSONDecoder().decode(JSONValue.self, from: line) else { continue }
            if let text = Self.text(in: event) { try hear(text) }
            if event["type"]?.stringValue == "result" {
                if case .bool(true)? = event["is_error"] { throw ThinkerProblem("Claude Code: \(event["result"]?.stringValue ?? "it couldn't answer")") }
                return
            }
        }
        cancel()
        throw ThinkerProblem("Claude Code stopped. Run claude in Terminal once to see that it works and that you are signed in.")
    }

    /// The text a line of the program's output adds to the answer; nil when it adds none.
    static func text(in event: JSONValue) -> String? {
        guard event["type"]?.stringValue == "stream_event", let delta = event["event"]?["delta"], delta["type"]?.stringValue == "text_delta" else { return nil }
        return delta["text"]?.stringValue
    }

    private func started() throws -> Running {
        try lock.withLock {
            if let running, running.process.isRunning { return running }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let process = Process()
            process.executableURL = program
            process.arguments = Self.arguments(model: model)
            process.currentDirectoryURL = directory
            var environment = ProcessInfo.processInfo.environment
            #if os(Linux)
            environment["PATH"] = UserPrograms.path(for: program, home: HarnessPaths.homeDirectory)
            #else
            environment["PATH"] = "\(program.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            #endif
            process.environment = environment
            let (input, output) = (Pipe(), Pipe())
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                throw ThinkerProblem("Claude Code couldn't be started: \(error.localizedDescription)")
            }
            let new = Running(process: process, input: input.fileHandleForWriting, output: LineReader(output.fileHandleForReading))
            running = new
            return new
        }
    }
}

/// Reads lines from a pipe as they come.
final class LineReader {
    private let handle: FileHandle
    private var unread = Data()

    init(_ handle: FileHandle) { self.handle = handle }

    /// The next line, waiting for it; nil at the end.
    func next() -> Data? {
        while true {
            if let end = unread.firstIndex(of: UInt8(ascii: "\n")) {
                defer { unread = Data(unread[unread.index(after: end)...]) }
                return Data(unread[..<end])
            }
            let more = handle.availableData
            guard !more.isEmpty else { return nil }
            unread += more
        }
    }
}
