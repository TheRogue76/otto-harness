import ArgumentParser
import Foundation
import HarnessClient
import HarnessProtocol

/// `otto mcp`: a Model Context Protocol server over stdio.
struct MCP: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mcp",
        abstract: "Run as an MCP server on stdin/stdout (for Claude Code, Codex and other MCP hosts).",
        discussion: "Serves three tools: look, do and see. --background-only keeps the agent off the real mouse and keyboard and stops it bringing apps to the front, for agents that run while you work (a scheduled job, say); lines that would need them are refused instead. \(HarnessProduct.environmentVariable("BACKGROUND_ONLY"))=1 does the same for look, do and see as commands."
    )

    @Flag(help: "Never use the real mouse or keyboard or bring apps to the front; refuse steps that would.")
    var backgroundOnly = false

    @Flag(help: "Leave `see` out, for a model that can't take images.")
    var noPictures = false

    func run() throws {
        if backgroundOnly { unsafe setenv(HarnessConnection.backgroundOnlyVariable, "1", 1) }
        let server = MCPServer(pictures: !noPictures)
        let input = MessageQueue()
        let cancellations = server.cancellations
        Thread {
            while let line = readLine(strippingNewline: true) {
                cancellations.note(line)
                input.append(line)
            }
            input.finish()
        }.start()
        while let line = input.next() {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if let reply = server.handle(line) {
                FileHandle.standardOutput.write(reply + Data("\n".utf8))
            }
        }
    }
}

/// The messages read from standard input, handed from the thread that reads them to the one that
/// answers them, so that a call can be cancelled while it runs.
private final class MessageQueue: @unchecked Sendable {
    private let condition = NSCondition()
    private var messages: [String] = []
    private var ended = false

    /// Adds a message read.
    func append(_ message: String) {
        condition.withLock {
            messages.append(message)
            condition.signal()
        }
    }

    /// Marks the input as ended.
    func finish() {
        condition.withLock {
            ended = true
            condition.signal()
        }
    }

    /// The next message, waiting for one; nil once the input has ended and all are taken.
    func next() -> String? {
        condition.withLock {
            while messages.isEmpty, !ended { condition.wait() }
            return messages.isEmpty ? nil : messages.removeFirst()
        }
    }
}

