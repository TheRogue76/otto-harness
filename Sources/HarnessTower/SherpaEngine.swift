import CSpeech
import Foundation

/// The speech engine Otto fetches when the user says so: sherpa-onnx with a streaming model.
@safe final class SherpaEngine: SpeechEngine {
    /// How much likelier names that are expected are. Much more, and they are heard where nobody said them.
    private static let namesScore: Float = 1.5
    /// How much sound is waited for before a request begins, since names can't be added to it later and the
    /// model works out nothing before that anyway.
    private static let waits = Samples.rate * 3 / 10

    let silence = SpeechSilence(before: 0.6, after: 1)
    private let ears: OpaquePointer
    private var names: [String] = []
    private var early: [Int16] = []
    private var hasBegun = false

    struct Problem: LocalizedError {
        var errorDescription: String?
    }

    /// Loads the engine and its model from `folder`.
    init(folder: String, threads: Int = SherpaEngine.threads(cores: ProcessInfo.processInfo.activeProcessorCount)) throws {
        var made: OpaquePointer?
        let problem = unsafe otto_ears_open(folder, Int32(threads), Self.namesScore, &made)
        if let problem = unsafe problem {
            defer { unsafe free(problem) }
            throw Problem(errorDescription: unsafe String(cString: problem))
        }
        guard let made = unsafe made else { throw Problem(errorDescription: nil) }
        unsafe ears = made
    }

    deinit { unsafe otto_ears_close(ears) }

    /// How many threads it uses: half of the computer's, up to four, after which more don't help.
    static func threads(cores: Int) -> Int { min(max(cores / 2, 1), 4) }

    func expect(_ names: [String]) { self.names = names }

    func hear(_ samples: [Int16]) throws -> String {
        early += samples
        guard hasBegun || early.count >= Self.waits + Int(silence.before * Double(Samples.rate)) else { return "" }
        return try listen()
    }

    /// Has it listen to what has come.
    private func listen() throws -> String {
        if !hasBegun {
            guard unsafe otto_ears_begin(ears, names.joined(separator: "\n")) != 0 else { throw Problem(errorDescription: "The engine takes no request.") }
            hasBegun = true
        }
        let floats = early.map { Float($0) / 32_768 }
        early = []
        unsafe otto_ears_hear(ears, floats, Int32(floats.count))
        return words
    }

    private var words: String {
        guard let words = unsafe otto_ears_words(ears) else { return "" }
        defer { unsafe free(words) }
        return unsafe String(cString: words).trimmingCharacters(in: .whitespaces)
    }

    func finish() throws -> String {
        guard hasBegun || !early.isEmpty else { return "" }
        defer { reset() }
        _ = try listen()
        unsafe otto_ears_finish(ears)
        return words
    }

    func reset() {
        unsafe otto_ears_drop(ears)
        (names, early, hasBegun) = ([], [], false)
    }
}
