import AVFoundation
import Foundation
import HarnessProtocol
import Speech

/// Turns what is said into text, on this Mac.
@MainActor
protocol Listening: AnyObject {
    /// What has come from the microphone so far; nil when there is none, as for a recording.
    var state: Microphone.State? { get }
    /// The sound that was heard, as a file, where a tester's check keeps it.
    var recording: URL? { get }
    /// Starts listening, passing on the words heard so far each time they change.
    func start(from source: SpeechInput.Source, heard: @escaping @MainActor (String) -> Void)
    /// Ends listening and gives all that was said.
    func finish() async throws -> String
    /// Ends listening and drops what was said.
    func cancel()
}

/// Speech to text for the talk bar: where it is offered, and getting it ready.
enum SpeechInput {
    /// Where the sound comes from.
    enum Source: Sendable {
        case microphone(String, filtersNoise: Bool = false, isKept: Bool = false)
        /// A recording, played at the speed it was made.
        case file(URL)
        /// A microphone that gives no sound at all.
        case nothing
        /// A recording that stops coming after some seconds, as when a headset drops out.
        case cut(URL, after: Double)
        /// Handed on piece by piece, by what has the microphone.
        case handed
    }

    /// Whether this macOS can do it.
    static var isOffered: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    /// Something to listen with; nil where it isn't offered.
    @MainActor static func make() -> (any Listening)? {
        if #available(macOS 26, *) { SpeechListener() } else { nil }
    }

    /// Has the system load what it needs to know its languages, which takes a quarter of a second the
    /// first time.
    static func warmUp() {
        guard #available(macOS 26, *) else { return }
        Task {
            guard let transcriber = await SpeechListener.transcriber() else { return }
            _ = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        }
    }

    /// The language listened for: the user's own kind of English, or American English, since only
    /// requests in English are known.
    static var locale: Locale {
        Locale.current.language.languageCode == .english ? .current : Locale(identifier: "en-US")
    }

    /// Listens to `source` for `seconds` and says when each word came and how it ended, for finding out
    /// what a kind of sound does.
    @MainActor static func trial(_ source: Source, for seconds: Double) async -> String {
        guard let speech = make() else { return "needs macOS 26" }
        let start = ContinuousClock.now
        func time() -> String { ((ContinuousClock.now - start) / .seconds(1)).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_US"))) }
        var lines: [String] = []
        speech.start(from: source) { lines.append("\(time()) heard: \($0)") }
        lines.append("\(time()) started")
        try? await Task.sleep(for: .seconds(seconds))
        lines.append("\(time()) let go")
        let ending = Task { @MainActor in
            do { return "ended with: \(try await speech.finish())" } catch { return "failed: \(error.localizedDescription)" }
        }
        let limit = Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { await MainActor.run { lines.append("\(time()) STILL LISTENING 8 s after letting go") }; await MainActor.run { speech.cancel() } }
        }
        let how = await ending.value
        limit.cancel()
        lines.append("\(time()) \(how)")
        return lines.joined(separator: "\n")
    }

    /// Listens to a recording as when it always listens, and says what each pause gave, from when to when.
    @MainActor static func pauses(in url: URL, for seconds: Double) async -> String {
        guard #available(macOS 26, *) else { return "needs macOS 26" }
        let start = ContinuousClock.now
        func time() -> String { ((ContinuousClock.now - start) / .seconds(1)).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_US"))) }
        var lines: [String] = []
        var first: String?
        let listener = AlwaysListener { _ in first = first ?? time() } paused: {
            lines.append("\(first ?? "-") to \(time()): \($0)")
            first = nil
        }
        listener.start(playing: url)
        try? await Task.sleep(for: .seconds(seconds))
        listener.stop()
        return lines.joined(separator: "\n")
    }

    /// Asks for the microphone and gets the system's speech model if it is missing; says what is
    /// wrong when speaking can't be used.
    static func getReady() async -> String? {
        guard #available(macOS 26, *) else { return "Speaking needs macOS 26." }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            return "\(HarnessProduct.displayName) may not use the microphone. Allow it in System Settings, under Privacy & Security, Microphone."
        }
        do {
            guard let transcriber = await SpeechListener.transcriber() else { return "This Mac has no speech to text for English." }
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await request.downloadAndInstall() }
            return nil
        } catch {
            return "The speech model couldn't be set up: \(error.localizedDescription)"
        }
    }
}

/// Why nothing was understood.
enum SpeechProblem: LocalizedError, Equatable {
    /// The microphone gave no sound at all.
    case noSound(from: String)
    case tooSlow

    var errorDescription: String? {
        switch self {
        case .noSound(let name): "No sound came from \(name.isEmpty ? "the microphone" : name). Pick another microphone under Talk in \(HarnessProduct.displayName)."
        case .tooSlow: "The words took too long to come. Try again."
        }
    }
}

/// Changes sound into the form the recognizer takes and passes it on.
@available(macOS 26, *)
final class SoundFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var format: AVAudioFormat?
    private let input: AsyncStream<AnalyzerInput>.Continuation
    /// The sound that came before the recognizer said which form it takes.
    private var waiting: [AVAudioPCMBuffer] = []
    private var hasEnded = false
    private var converter: AVAudioConverter?
    /// The piece the converter hasn't taken yet.
    private var pending: AVAudioPCMBuffer?
    private var heard = false

    /// Whether any sound has come.
    var hasHeard: Bool { lock.withLock { heard } }

    init(input: AsyncStream<AnalyzerInput>.Continuation) {
        self.input = input
    }

    /// Passes on one piece of sound, or keeps it until the form is known. The pieces come one at a
    /// time.
    func take(_ sound: AVAudioPCMBuffer) {
        lock.withLock {
            heard = true
            guard let format else { return waiting.append(sound) }
            pass(sound, as: format)
        }
    }

    /// Passes on what was kept, and from now on every piece, in this form.
    func begin(_ format: AVAudioFormat) {
        lock.withLock {
            self.format = format
            waiting.forEach { pass($0, as: format) }
            waiting = []
            if hasEnded { input.finish() }
        }
    }

    private func pass(_ sound: AVAudioPCMBuffer, as format: AVAudioFormat) {
        if converter?.inputFormat != sound.format { converter = AVAudioConverter(from: sound.format, to: format) }
        let frames = Double(sound.frameLength) * format.sampleRate / sound.format.sampleRate
        guard let converter, let changed = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames) + 64) else { return }
        pending = sound
        converter.convert(to: changed, error: nil) { [self] _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        if changed.frameLength > 0 { input.yield(AnalyzerInput(buffer: changed)) }
    }

    /// Ends the sound, once what was kept has been passed on.
    func end() {
        lock.withLock {
            hasEnded = true
            if format != nil { input.finish() }
        }
    }
}

/// Listens with the system's recognizer, which works without the network.
@available(macOS 26, *)
@MainActor
final class SpeechListener: Listening {
    private var microphone: Microphone?
    private(set) var feed: SoundFeed?
    private var setup: Task<Void, any Error>?
    private var hearing: Task<String, any Error>?
    private var analyzer: SpeechAnalyzer?
    private var playing: Task<Void, any Error>?

    /// How long the microphone stays on after the shortcut is let go, for the piece it is filling.
    private static let lastPiece: Duration = .milliseconds(60)

    /// A recognizer for the language listened for; nil when the system has none.
    static func transcriber() async -> SpeechTranscriber? {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: SpeechInput.locale) else { return nil }
        return SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    }

    func start(from source: SpeechInput.Source, heard: @escaping @MainActor (String) -> Void) {
        let (sounds, input) = AsyncStream<AnalyzerInput>.makeStream()
        let feed = SoundFeed(input: input)
        self.feed = feed
        switch source {
        case .microphone(let id, let filtersNoise, let isKept):
            let keeper = isKept ? SoundKeeper() : nil
            recording = keeper?.url
            microphone = Microphone(id, filtersNoise: filtersNoise) {
                feed.take($0)
                keeper?.take($0)
            }
        case .file(let url): playing = Task.detached { try await Self.play(url) { feed.take($0) } }
        case .nothing, .handed: break
        case .cut(let url, let seconds): Task.detached { try? await Self.play(url, until: seconds) { feed.take($0) } }
        }
        setup = Task {
            guard let transcriber = await Self.transcriber(),
                  let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                throw RPCError(code: RPCErrorCode.failed, message: "This Mac has no speech to text for English.")
            }
            try Task.checkCancellation()
            feed.begin(format)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            self.analyzer = analyzer
            hearing = Task {
                var settled = ""
                for try await result in transcriber.results {
                    let words = String(result.text.characters)
                    heard(settled + words)
                    if result.isFinal { settled += words }
                }
                return settled
            }
            try await analyzer.start(inputSequence: sounds)
        }
    }

    var state: Microphone.State? { microphone?.now }
    private(set) var recording: URL?

    func finish() async throws -> String {
        if playing == nil {
            try? await Task.sleep(for: Self.lastPiece)
            microphone?.stop()
        }
        try await playing?.value
        feed?.end()
        guard feed?.hasHeard == true else {
            cancel()
            throw SpeechProblem.noSound(from: microphone?.now.device ?? "")
        }
        try await setup?.value
        let (analyzer, hearing) = (analyzer, hearing)
        return try await Self.within(Self.lastWords) {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
            return try await hearing?.value ?? ""
        }
    }

    /// How long the recognizer may take for the last words.
    private static let lastWords: Duration = .seconds(5)

    /// What `body` gives, or an error when it takes longer than `limit`.
    private nonisolated static func within(_ limit: Duration, _ body: @escaping @Sendable () async throws -> String) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask(operation: body)
            group.addTask {
                try await Task.sleep(for: limit)
                throw SpeechProblem.tooSlow
            }
            defer { group.cancelAll() }
            return try await group.next() ?? ""
        }
    }

    func cancel() {
        setup?.cancel()
        playing?.cancel()
        hearing?.cancel()
        microphone?.stop()
        feed?.end()
        let analyzer = analyzer
        Task { await analyzer?.cancelAndFinishNow() }
    }

    /// Passes on a recording a tenth of a second at a time, as it would be said.
    nonisolated static func play(_ url: URL, until end: Double = .infinity, take: (AVAudioPCMBuffer) -> Void) async throws {
        let file = try AVAudioFile(forReading: url)
        let piece = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
        while file.framePosition < file.length, Double(file.framePosition) / file.processingFormat.sampleRate < end, let sound = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: piece) {
            try file.read(into: sound, frameCount: piece)
            take(sound)
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
