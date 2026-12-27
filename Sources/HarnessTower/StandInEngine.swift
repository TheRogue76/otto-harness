#if DEBUG
import Foundation
import Glibc
import HarnessProtocol

/// Words from a script in place of an engine, for trying the bar without one. Only debug builds have it.
final class StandInEngine: SpeechEngine {
    /// What it says for one request, by how many seconds of sound have come.
    struct Request: Codable {
        struct Heard: Codable {
            var at: Double
            var words: String
        }

        var heard: [Heard] = []
        /// What it says at the end; the last of `heard` when left out.
        var final: String?
        /// How long it takes for that, in seconds.
        var lasts: Double?
        /// When its process ends by itself.
        var endsAt: Double?
    }

    struct Script: Codable {
        /// How long it takes to load, in seconds.
        var loads: Double?
        /// Why it can't be loaded.
        var problem: String?
        /// One for each request, the last one again and again.
        var requests: [Request]
    }

    private struct Problem: LocalizedError {
        let text: String
        var errorDescription: String? { text }
    }

    let silence = SpeechSilence()
    private let requests: [Request]
    private var turn = 0
    private var samples = 0

    /// The script the environment names; nil for none.
    static func script(in environment: [String: String]) -> URL? {
        HarnessProduct.environmentValue("SPEECH_SCRIPT", in: environment).map { URL(fileURLWithPath: $0) }
    }

    init(script: URL) throws {
        let script = try JSONDecoder().decode(Script.self, from: Data(contentsOf: script))
        Thread.sleep(forTimeInterval: script.loads ?? 0)
        if let problem = script.problem { throw Problem(text: problem) }
        requests = script.requests.isEmpty ? [Request()] : script.requests
    }

    private var request: Request { requests[min(turn, requests.count - 1)] }

    func expect(_ names: [String]) {}

    func hear(_ samples: [Int16]) throws -> String {
        self.samples += samples.count
        let now = Double(self.samples) / Double(Samples.rate)
        if let end = request.endsAt, now >= end { kill(getpid(), SIGKILL) }
        return request.heard.last { $0.at <= now }?.words ?? ""
    }

    func finish() throws -> String {
        Thread.sleep(forTimeInterval: request.lasts ?? 0)
        defer { reset() }
        return request.final ?? request.heard.last?.words ?? ""
    }

    func reset() { (turn, samples) = (turn + 1, 0) }
}
#endif
