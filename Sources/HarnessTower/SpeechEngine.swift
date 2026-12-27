import Foundation

/// Turns sound into words, a request at a time. It is used from one thread, in a process of its own, so a
/// fault in it doesn't take the bar along.
protocol SpeechEngine: AnyObject {
    /// The silence it needs around what is said, without which it loses the first or the last word.
    var silence: SpeechSilence { get }
    /// Takes the next samples, 16,000 a second, and gives all the words of the request so far.
    func hear(_ samples: [Int16]) throws -> String
    /// Gives all the words of the request, now that no more sound comes, and is ready for the next one.
    func finish() throws -> String
    /// Forgets the request and is ready for the next one.
    func reset()
}

/// How much silence an engine is given before the first sound of a request and after the last, in seconds of
/// sound. It is handed over at once, so it takes no such time.
struct SpeechSilence: Equatable, Sendable {
    var before = 0.0
    var after = 0.0

    /// As many samples as last `seconds`.
    static func samples(_ seconds: Double) -> [Int16] { [Int16](repeating: 0, count: Int(max(0, seconds) * Double(Samples.rate))) }
}

/// The engines there are.
enum SpeechEngines {
    /// The folder with the engine's files, for the process that runs it.
    static let folderVariable = "SPEECH_FOLDER"

    struct Missing: LocalizedError {
        var errorDescription: String? { "This version of Otto comes with no speech engine." }
    }

    /// Loads the engine whose files are in `folder`, which can take seconds.
    static func load(from folder: String?, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> any SpeechEngine {
        #if DEBUG
        if let script = StandInEngine.script(in: environment) { return try StandInEngine(script: script) }
        #endif
        throw Missing()
    }
}

/// What the bar sends to the process that listens: a length and as many bytes of sound, or a length that
/// says that a request has ended or isn't wanted any more.
enum SoundFrame: Equatable, Sendable {
    case sound(Data)
    /// The user has finished.
    case end
    /// What was said is dropped.
    case drop

    private static let dropped = UInt32.max
    /// The most bytes in one.
    static let most = 1 << 20

    var data: Data {
        switch self {
        case .sound(let sound): Self.length(UInt32(sound.count)) + sound
        case .end: Self.length(0)
        case .drop: Self.length(Self.dropped)
        }
    }

    private static func length(_ count: UInt32) -> Data { Data((0..<4).map { UInt8(truncatingIfNeeded: count >> ($0 * 8)) }) }

    /// Takes the next one off `bytes`; nil when it isn't all there yet. Throws for what can't be one.
    static func next(in bytes: inout Data) throws -> SoundFrame? {
        guard bytes.count >= 4 else { return nil }
        let count = bytes.prefix(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        if count == 0 || count == dropped {
            bytes = Data(bytes.dropFirst(4))
            return count == 0 ? .end : .drop
        }
        guard count <= most else { throw POSIXError(.EMSGSIZE) }
        guard bytes.count >= 4 + Int(count) else { return nil }
        defer { bytes = Data(bytes.dropFirst(4 + Int(count))) }
        return .sound(Data(bytes.dropFirst(4).prefix(Int(count))))
    }
}

/// A line that the process that listens writes.
struct SpeechLine: Codable, Equatable, Sendable {
    /// Which request it is about, counted from one.
    var request = 0
    /// All the words of it so far.
    var words: String?
    /// Whether no more will come for it.
    var isFinal: Bool?
    /// Whether the engine is loaded.
    var isReady: Bool?
    /// Why there will be no words at all.
    var problem: String?

    var data: Data { ((try? JSONEncoder().encode(self)) ?? Data()) + Data("\n".utf8) }
}
