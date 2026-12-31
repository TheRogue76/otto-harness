import AVFoundation
import Foundation
import Synchronization

/// Tells when somebody who spoke has paused, by how loud it is.
struct PauseWatch: Sendable {
    /// How loud it is when nobody speaks, as far as that is known, from 0 to 1.
    private var floor: Float = 0.01
    /// For how many seconds nobody has been as loud as somebody who speaks.
    private(set) var quiet = 0.0

    /// One for the next request, which knows how loud it is in between.
    var anew: PauseWatch {
        var next = self
        next.quiet = 1
        return next
    }

    /// Takes in a piece of sound by its strength and its length in seconds.
    mutating func take(strength: Float, seconds: Double) {
        floor = strength < floor ? max(strength, 0.0005) : min(floor * 1.02, 0.05)
        quiet = strength > max(floor * 4, 0.004) ? 0 : quiet + seconds
    }
}

/// Listens to one request after another until it is stopped. The microphone stays on, and each request
/// gets a recognizer of its own, since one that goes on after a pause misses short requests.
@MainActor
final class AlwaysListener {
    /// What the sound goes to now.
    private let feed = Mutex<SoundFeed?>(nil)
    private let pause = Mutex(PauseWatch())
    private var microphone: Microphone?
    private var current: SpeechListener?
    private var words = ""
    private var changed = ContinuousClock.now
    private var watching: Task<Void, Never>?
    private var playing: Task<Void, Never>?
    /// The last words of a request that are still to come, and how many requests have ended. What is said after
    /// them is only passed on once they have come.
    private var ending: Task<Void, Never>?
    private var endings = 0

    /// For how many looks in a row somebody has been speaking, and whether that was told.
    private var loud = 0
    private var isVoiceTold = false
    /// Since when there could have been words for what sounds like a voice.
    private var voiced = ContinuousClock.now

    private let voice: @MainActor (Bool) -> Void
    private let heard: @MainActor (String) -> Void
    private let paused: @MainActor (String) -> Void

    /// How many seconds of quiet end a request.
    private static let quiet = 0.8
    /// How long no word may change before that ends one too, as where it is never quiet.
    private static let stillness: Duration = .milliseconds(1_800)

    /// Passes on the words heard since the last pause to `heard` each time they change, and all of them to
    /// `paused` at the next one. `voice` is told that somebody speaks before there are words, and when it was quiet
    /// again without any.
    init(voice: @escaping @MainActor (Bool) -> Void = { _ in }, heard: @escaping @MainActor (String) -> Void, paused: @escaping @MainActor (String) -> Void) {
        (self.voice, self.heard, self.paused) = (voice, heard, paused)
    }

    /// What has come from the microphone so far; nil for a recording.
    var state: Microphone.State? { microphone?.now }

    /// Starts with the microphone of this id, or the usual one.
    func start(microphone id: String) {
        begin()
        microphone = Microphone(id) { [weak self] in self?.take($0) }
    }

    /// Starts with a recording, played at the speed it was made.
    func start(playing url: URL) {
        begin()
        playing = Task.detached { [weak self] in try? await SpeechListener.play(url) { self?.take($0) } }
    }

    /// Stops listening, and drops what was said since the last pause.
    func stop() {
        watching?.cancel()
        playing?.cancel()
        microphone?.stop()
        feed.withLock { $0 = nil }
        current?.cancel()
        current = nil
    }

    private func begin() {
        listenAnew()
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self else { return }
                self.tellVoice()
                self.dropSilence()
                if self.hasPaused { self.endRequest() }
            }
        }
    }

    /// How many looks in a row have to find somebody speaking, so that a click isn't taken for it.
    private static let looks = 3
    /// How long a voice is taken for one without any words, before it must be a noise.
    private static let wordless: Duration = .seconds(3)

    /// Tells that somebody speaks as long as they do, and once when that came to nothing or must be a noise.
    private func tellVoice() {
        let quiet = pause.withLock { $0.quiet }
        loud = quiet < 0.1 ? loud + 1 : 0
        if quiet > Self.quiet || !words.isEmpty || ending != nil || current?.feed?.isBeingHeard != true { voiced = .now }
        if ContinuousClock.now - voiced > Self.wordless {
            if isVoiceTold { voice(false) }
            isVoiceTold = false
        } else if loud >= Self.looks {
            isVoiceTold = true
            voice(true)
        } else if isVoiceTold, quiet > Self.quiet, current?.feed?.hasUnheardVoice == false {
            isVoiceTold = false
            if words.isEmpty, ending == nil { voice(false) }
        }
    }

    private nonisolated func take(_ sound: AVAudioPCMBuffer) {
        let (strength, seconds) = (Microphone.strength(of: sound), Double(sound.frameLength) / sound.format.sampleRate)
        pause.withLock { $0.take(strength: strength, seconds: seconds) }
        feed.withLock { $0 }?.take(sound)
    }

    private func listenAnew() {
        let next = SpeechListener()
        next.start(from: .handed, into: SoundFeed(after: pause.withLock { $0.anew })) { [weak self, weak next] in
            guard let self, self.current === next else { return }
            self.take($0)
        }
        (current, words) = (next, "")
        feed.withLock { $0 = next.feed }
    }

    private func take(_ said: String) {
        guard said != words else { return }
        (words, changed) = (said, .now)
        if ending == nil { heard(said) }
    }

    /// Keeps only the last moment of sound while nobody speaks, or it would be worked through for as long as it listens.
    /// What was said while the speech model was still being loaded stays until it has been heard.
    private func dropSilence() {
        guard words.isEmpty, current?.feed?.hasUnheardVoice == false, pause.withLock({ $0.quiet }) > Self.quiet else { return }
        current?.feed?.keepOnly(last: Self.lead)
    }

    /// How many seconds before a loud sound belong to a request, whose first letters are often soft.
    private static let lead = 0.5

    private var hasPaused: Bool {
        guard !words.isEmpty else { return false }
        return pause.withLock { $0.quiet } > Self.quiet || ContinuousClock.now - changed > Self.stillness
    }

    /// Hands the sound on to a new recognizer, and has the old one say its last words, after those before it.
    private func endRequest() {
        guard let done = current else { return }
        let (said, before) = (words, ending)
        listenAnew()
        endings += 1
        let turn = endings
        ending = Task { [weak self] in
            let all = try? await done.finish()
            await before?.value
            guard let self else { return }
            self.paused(all.flatMap { $0.isEmpty ? nil : $0 } ?? said)
            guard self.endings == turn else { return }
            self.ending = nil
            if !self.words.isEmpty { self.heard(self.words) }
        }
    }
}
