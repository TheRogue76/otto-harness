import AVFoundation
import Foundation
import HarnessProtocol
import Speech

/// Turns what is said into text, on this Mac.
@MainActor
protocol Listening: AnyObject {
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
        case microphone
        /// A recording, played at the speed it was made.
        case file(URL)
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

/// Changes sound into the form the recognizer takes and passes it on.
@available(macOS 26, *)
private final class SoundFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var format: AVAudioFormat?
    private let input: AsyncStream<AnalyzerInput>.Continuation
    /// The sound that came before the recognizer said which form it takes.
    private var waiting: [AVAudioPCMBuffer] = []
    private var hasEnded = false
    private var converter: AVAudioConverter?
    /// The piece the converter hasn't taken yet.
    private var pending: AVAudioPCMBuffer?

    init(input: AsyncStream<AnalyzerInput>.Continuation) {
        self.input = input
    }

    /// Passes on one piece of sound, or keeps it until the form is known. The pieces come one at a
    /// time.
    func take(_ sound: AVAudioPCMBuffer) {
        lock.withLock {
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
private final class SpeechListener: Listening {
    private var engine: AVAudioEngine?
    private var feed: SoundFeed?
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
        let started = Result {
            switch source {
            case .microphone: try listen(with: feed)
            case .file(let url): playing = Task.detached { try await Self.play(url, to: feed) }
            }
        }
        setup = Task {
            try started.get()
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

    func finish() async throws -> String {
        if playing == nil {
            try? await Task.sleep(for: Self.lastPiece)
            stopEngine()
        }
        try await playing?.value
        feed?.end()
        try await setup?.value
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        return try await hearing?.value ?? ""
    }

    func cancel() {
        setup?.cancel()
        playing?.cancel()
        hearing?.cancel()
        stopEngine()
        feed?.end()
        let analyzer = analyzer
        Task { await analyzer?.cancelAndFinishNow() }
    }

    private func listen(with feed: SoundFeed) throws {
        let engine = AVAudioEngine()
        self.engine = engine
        let microphone = engine.inputNode
        microphone.installTap(onBus: 0, bufferSize: 2_048, format: microphone.inputFormat(forBus: 0), block: Self.tap(feed))
        try engine.start()
    }

    /// What the microphone calls, on its own thread, with each piece of sound.
    private nonisolated static func tap(_ feed: SoundFeed) -> AVAudioNodeTapBlock {
        { sound, _ in feed.take(sound) }
    }

    private func stopEngine() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
    }

    /// Passes on a recording a tenth of a second at a time, as it would be said.
    private nonisolated static func play(_ url: URL, to feed: SoundFeed) async throws {
        let file = try AVAudioFile(forReading: url)
        let piece = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
        while file.framePosition < file.length, let sound = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: piece) {
            try file.read(into: sound, frameCount: piece)
            feed.take(sound)
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
