import AVFoundation
import Foundation
import HarnessClient
import HarnessProtocol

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

    /// Whether this Mac can do it.
    static var isOffered: Bool { SpeechFiles.isOffered }

    /// Something to listen with; nil where it isn't offered, or without the speech model.
    @MainActor static func make() -> SpeechListener? { SpeechFiles.shared.isReady ? SpeechListener() : nil }

    /// Has the speech model loaded, which takes a moment the first time.
    @MainActor static func warmUp() {
        if SpeechFiles.shared.isReady { Recognizer.shared.warmUp() }
    }

    /// Listens to `source` for `seconds` and says when each word came and how it ended, for finding out
    /// what a kind of sound does.
    @MainActor static func trial(_ source: Source, for seconds: Double) async -> String {
        guard let speech = make() else { return "there is no speech model" }
        expectNames()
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
        expectNames()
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

    /// Tells the speech model which names may come up: Otto's own and those of the apps, the open ones first.
    @MainActor static func expectNames() {
        let apps = InstalledApps.shared.all
        let names = [HarnessProduct.displayName] + (apps.filter(\.isRunning) + apps.filter { !$0.isRunning }).map(\.name)
        var seen = Set<String>()
        let some = Array(names.filter { $0.count > 2 && seen.insert($0.lowercased()).inserted }.prefix(mostNames))
        Task { await Recognizer.shared.expect(some) }
    }

    private static let mostNames = 60

    /// Asks for the microphone; says what is wrong when it can't be used.
    static func getReady() async -> String? {
        guard isOffered else { return "Speaking needs a Mac with Apple silicon." }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            return "\(HarnessProduct.displayName) may not use the microphone. Allow it in System Settings, under Privacy & Security, Microphone."
        }
        return nil
    }
}

/// Listens to a recording in place of the microphone, for trying what the keys do.
@MainActor
final class PlayedSpeech: Listening {
    private let speech: SpeechListener
    private let recording: URL

    init(_ speech: SpeechListener, _ recording: URL) { (self.speech, self.recording) = (speech, recording) }

    var sound: TalkSound { .arrived }
    let (isDead, hasGivenUp) = (false, false)

    func start(from microphone: String, heard: @escaping @MainActor (String) -> Void, failed: @escaping @MainActor (any Error) -> Void) {
        speech.start(from: .file(recording), heard: heard)
    }

    /// Waits until all of it has been played.
    func played() async { await speech.played() }
    func finish() async throws -> String { try await speech.finish() }
    func cancel() { speech.cancel() }
}

/// Tells from what comes out of a microphone whether it can hear yet.
struct SoundWatch {
    private let isHeadset: Bool
    private var silentSince: ContinuousClock.Instant?

    /// How long pure silence counts as a microphone that isn't on yet; some headsets give nothing else when nobody
    /// speaks.
    private static let mostSilence: Duration = .milliseconds(2_500)

    /// For the input with this id, or the usual one.
    init(microphone id: String) { isHeadset = MicrophoneDevice.wanted(id)?.kind == "bluetooth" }

    /// How it stands by `state`, which is nil for a recording.
    mutating func sound(_ state: Microphone.State?) -> TalkSound {
        guard let state, state.peak == 0 else { return .arrived }
        if state.pieces > 0 {
            let since = silentSince ?? .now
            silentSince = since
            if .now - since > Self.mostSilence { return .arrived }
        }
        return isHeadset ? .awaited(from: .headset) : .expected
    }
}

/// Keeps the sound of a request in the form the speech model takes: one channel, 16,000 samples a second.
final class SoundFeed: @unchecked Sendable {
    private let lock = NSLock()
    private static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private var kept: [Float] = []
    private var converter: AVAudioConverter?
    /// The piece the converter hasn't taken yet.
    private var pending: AVAudioPCMBuffer?
    private var heard = false
    private var pause: PauseWatch
    /// How many samples have been dropped from the start.
    private var dropped = 0
    /// Where the last sound ends that was as loud as somebody who speaks, and how far the speech model has come, both
    /// counted from the first sample that came.
    private var voicedEnd = 0
    private var workedEnd = 0

    /// A request's sound; `pause` knows how loud it has been in between so far.
    init(after pause: PauseWatch = PauseWatch()) { self.pause = pause }

    /// Whether any sound has come.
    var hasHeard: Bool { lock.withLock { heard } }
    /// Whether anything that is kept was as loud as somebody who speaks. The speech model makes up words for silence,
    /// so it isn't asked before.
    var hasVoice: Bool { lock.withLock { voicedEnd > dropped } }
    /// Whether somebody has spoken whom the speech model hasn't worked through yet, as while it is being loaded.
    var hasUnheardVoice: Bool { lock.withLock { voicedEnd > workedEnd } }
    /// All that is kept.
    var samples: [Float] { lock.withLock { kept } }
    /// Where the sound ends, counted from the first sample that came.
    var end: Int { lock.withLock { dropped + kept.count } }

    /// All that is kept, and where it ends.
    func all() -> (samples: [Float], end: Int) { lock.withLock { (kept, dropped + kept.count) } }

    /// Notes that the speech model has worked through the sound up to `end`.
    func workedThrough(to end: Int) { lock.withLock { workedEnd = max(workedEnd, end) } }

    /// Adds one piece of sound. The pieces come one at a time.
    func take(_ sound: AVAudioPCMBuffer) {
        lock.withLock {
            heard = true
            pause.take(strength: Microphone.strength(of: sound), seconds: Double(sound.frameLength) / sound.format.sampleRate)
            let isVoice = pause.quiet == 0
            if converter?.inputFormat != sound.format { converter = AVAudioConverter(from: sound.format, to: Self.format) }
            let frames = Double(sound.frameLength) * Self.format.sampleRate / sound.format.sampleRate
            guard let converter, let changed = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(frames) + 64) else { return }
            pending = sound
            converter.convert(to: changed, error: nil) { [self] _, status in
                defer { pending = nil }
                status.pointee = pending == nil ? .noDataNow : .haveData
                return pending
            }
            if let samples = changed.floatChannelData?[0] { kept.append(contentsOf: UnsafeBufferPointer(start: samples, count: Int(changed.frameLength))) }
            if isVoice { voicedEnd = dropped + kept.count }
        }
    }

    /// Drops all but the last `seconds`, in which nobody has begun to speak.
    func keepOnly(last seconds: Double) {
        lock.withLock {
            let most = Int(seconds * Self.format.sampleRate)
            guard kept.count > most else { return }
            dropped += kept.count - most
            kept.removeFirst(kept.count - most)
        }
    }
}

/// Listens with the speech model, which works without the network. The model hears a phrase as a whole, so it
/// is run again and again over all that was said so far.
@MainActor
final class SpeechListener: Listening {
    private var microphone: Microphone?
    private(set) var feed: SoundFeed?
    private var hearing: Task<Void, Never>?
    private var playing: Task<Void, any Error>?
    private let request = Recognizer.Hearing()
    private var watch: SoundWatch?

    /// How long the microphone stays on after the shortcut is let go, for the piece it is filling.
    private static let lastPiece: Duration = .milliseconds(60)
    /// How many samples have to come before the words are worked out again.
    private static let step = 3_200
    /// How long the last words may take.
    private static let lastWords: Duration = .seconds(20)

    func start(from source: SpeechInput.Source, heard: @escaping @MainActor (String) -> Void) { start(from: source, into: SoundFeed(), heard: heard) }

    /// Starts listening, keeping the sound in `feed`.
    func start(from source: SpeechInput.Source, into feed: SoundFeed, heard: @escaping @MainActor (String) -> Void) {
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
        let request = request
        hearing = Task {
            var (last, words) = (0, "")
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard feed.end >= last + Self.step, feed.hasVoice, !Task.isCancelled else { continue }
                let sound = feed.all()
                last = sound.end
                let heardNow = try? await Recognizer.shared.words(in: sound.samples, of: request)
                feed.workedThrough(to: sound.end)
                guard let now = heardNow, !Task.isCancelled, now != words else { continue }
                words = now
                heard(now)
            }
        }
    }

    func start(from microphone: String, heard: @escaping @MainActor (String) -> Void, failed: @escaping @MainActor (any Error) -> Void) {
        start(from: .microphone(microphone), heard: heard)
        watch = SoundWatch(microphone: microphone)
    }

    /// Waits until the recording it listens to has been played.
    func played() async { try? await playing?.value }

    /// What has come from the microphone so far; nil when there is none, as for a recording.
    var state: Microphone.State? { microphone?.now }
    var sound: TalkSound { watch?.sound(state) ?? .arrived }
    var isDead: Bool { state?.pieces == 0 }
    let hasGivenUp = false
    /// The sound that was heard, as a file, where a tester's check keeps it.
    private(set) var recording: URL?

    func finish() async throws -> String {
        if playing == nil {
            try? await Task.sleep(for: Self.lastPiece)
            microphone?.stop()
        }
        try await playing?.value
        hearing?.cancel()
        guard let feed, feed.hasHeard else {
            cancel()
            throw SpeechProblem.noSound(from: microphone?.now.device ?? "")
        }
        guard feed.hasVoice else { return "" }
        let (samples, request) = (feed.samples, request)
        return try await Self.within(Self.lastWords) { try await Recognizer.shared.words(in: samples, of: request) }
    }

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
        playing?.cancel()
        hearing?.cancel()
        microphone?.stop()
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
