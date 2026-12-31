import Foundation

/// Turns what is said into text, on this computer.
@MainActor
public protocol Listening: AnyObject {
    /// Whether the microphone can hear: arrived, or awaited from a headset; expected while that isn't known.
    var sound: TalkSound { get }
    /// Whether no sound at all has come, not even silence, and none is on its way.
    var isDead: Bool { get }
    /// Whether it can't record, and never will.
    var hasGivenUp: Bool { get }
    /// Starts listening with the input called `microphone`, or the system's own when that is empty, passing on
    /// all the words heard so far each time they change, and why listening ended when it does so by itself.
    func start(from microphone: String, heard: @escaping @MainActor (String) -> Void, failed: @escaping @MainActor (any Error) -> Void)
    /// Ends listening and gives all that was said, which is nothing when the microphone wasn't on yet.
    func finish() async throws -> String
    /// Ends listening and drops what was said.
    func cancel()
}

/// Passes on the words heard so far once a burst of them has ended: they come a few letters at a time.
@MainActor
public final class WordBursts {
    private let settles: Duration
    private var settling: Task<Void, Never>?

    /// `settles` is how long no word changes before the words so far are taken.
    public init(settles: Duration = .milliseconds(60)) { self.settles = settles }

    public func take(_ words: String, then pass: @escaping @MainActor (String) -> Void) {
        settling?.cancel()
        settling = Task { [settles] in
            try? await Task.sleep(for: settles)
            if !Task.isCancelled { pass(words) }
        }
    }

    /// Drops the words that were to be passed on.
    public func cancel() { settling?.cancel() }
}

/// Turns the keys that are held into a request: it listens from the moment they go down, takes them for speaking
/// once they have been down for a while, and hands the words on as they come.
@MainActor
public final class HoldToSpeak {
    /// How long things take before something is made of them.
    public struct Times: Sendable {
        /// How long the keys are held before it means speaking and not a press.
        public var hold: Duration = .milliseconds(250)
        /// How long no word changes before the words so far are taken, since they come in bursts.
        public var settles: Duration = .milliseconds(60)
        /// How long a microphone may give nothing while the user speaks.
        public var silence: Duration = .seconds(5)
        /// How long the microphone may give nothing before the user is told that it is being turned on, longer
        /// than one takes that is on at once.
        public var slow: Duration = .milliseconds(500)
        /// How long the microphone is on at most, in case the system never says that the keys came up.
        public var longest: Duration = .seconds(120)

        public init(
            hold: Duration = .milliseconds(250), settles: Duration = .milliseconds(60), silence: Duration = .seconds(5), slow: Duration = .milliseconds(500),
            longest: Duration = .seconds(120)
        ) {
            (self.hold, self.settles, self.silence, self.slow, self.longest) = (hold, settles, silence, slow, longest)
        }
    }

    /// What happens while the keys are held, for a tester's report.
    public enum Moment: Equatable, Sendable {
        case firstWord
        case letGo
        /// All that was said has come, so many words of it.
        case ended(words: Int)
        case failed(String)
    }

    /// Is told what happens, with what listens.
    public var noted: (Moment, any Listening) -> Void = { _, _ in }

    /// Whether a key such as Control is held; nil when that can't be told. A desktop may not say that a
    /// shortcut's keys came up, as Sway doesn't once another key was pressed meanwhile.
    public var isModifierHeld: () -> Bool? = { nil }

    private let model: TalkModel
    private let times: Times
    private var speech: (any Listening)?
    private let bursts: WordBursts
    private var holding: Task<Void, Never>?
    /// Whether the keys have been down long enough to be speaking.
    private var isHeld = false
    private var isFinishing = false
    private var words = ""
    private var failure: (any Error)?

    public init(_ model: TalkModel, times: Times = Times()) {
        (self.model, self.times, bursts) = (model, times, WordBursts(settles: times.settles))
    }

    /// Whether the keys are down, as far as is known.
    public var isDown: Bool { speech != nil }

    /// Whether the user speaks, or their last words are still to come.
    public var isBusy: Bool { isDown || isFinishing }

    /// Starts listening, now that the keys are down, which they have been for `already`. Nothing happens
    /// while the last words of a request are still to come.
    public func press(_ speech: any Listening, from microphone: String, already: Duration = .zero) {
        guard self.speech == nil, !isFinishing else { return }
        self.speech = speech
        (isHeld, words, failure) = (false, "", nil)
        speech.start(from: microphone, heard: { [weak self] in self?.heard($0) }, failed: { [weak self, weak speech] in
            if let self, let speech, self.speech === speech { self.broke($0) }
        })
        holding = Task { [weak self, times] in
            try? await Task.sleep(for: max(.zero, times.hold - already))
            guard !Task.isCancelled, let self, self.speech === speech else { return }
            self.isHeld = true
            self.model.listen()
            if let failure = self.failure { return self.broke(failure) }
            if !self.words.isEmpty { self.heard(self.words) }
            await self.watch(speech)
        }
    }

    /// Takes the words heard so far, which count once the keys have been held for long enough.
    private func heard(_ words: String) {
        if self.words.isEmpty, !words.isEmpty, let speech { noted(.firstWord, speech) }
        self.words = words
        guard isHeld else { return }
        bursts.take(words) { [weak self] in self?.model.hear($0) }
    }

    /// Takes in that no more words will come, which is said once the keys have been held for long enough.
    private func broke(_ error: any Error) {
        guard isHeld else { return failure = error }
        if let speech { noted(.failed(error.localizedDescription), speech) }
        end()
        model.stopListening(because: error.localizedDescription)
    }

    /// Tells the model whether there is sound to be heard yet, `passed` after it began to listen.
    private func note(_ sound: TalkSound, after passed: Duration = .zero) {
        switch sound {
        case .awaited(let source): model.awaitSound(from: source)
        case .arrived: model.soundCame()
        case .expected: if passed >= times.slow { model.awaitSound(from: .microphone) }
        }
    }

    /// Follows the microphone, and ends the listening when it still gives nothing after all its starts, can't
    /// be started or never comes on, and when the keys are down for too long.
    private func watch(_ speech: any Listening) async {
        let started = ContinuousClock.now
        var (hadModifier, without) = (false, 0)
        while !Task.isCancelled, self.speech === speech {
            let passed = ContinuousClock.now - started
            note(speech.sound, after: passed)
            switch isModifierHeld() {
            case true?: (hadModifier, without) = (true, 0)
            case false? where hadModifier: without += 1
            default: without = 0
            }
            if without > 2 || speech.hasGivenUp || (speech.isDead && passed >= times.silence) || passed >= times.longest {
                finish(speech, gaveUp: speech.hasGivenUp || speech.isDead)
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Ends what was said, now that the keys have come up; true when it was only a short press, after which
    /// nothing is listened to.
    public func letGo() -> Bool {
        guard let speech else { return false }
        guard isHeld else {
            end()
            speech.cancel()
            return true
        }
        note(speech.sound)
        finish(speech)
        return false
    }

    /// Has the rest of what was said turned into words and takes it. A microphone that wasn't on by then was let go of
    /// too early, unless Otto `gaveUp` on it.
    private func finish(_ speech: any Listening, gaveUp: Bool = false) {
        noted(.letGo, speech)
        end()
        (isFinishing, finishing) = (true, speech)
        Task { [weak self] in
            let said: Result<String, any Error>
            do { said = .success(try await speech.finish()) } catch { said = .failure(error) }
            guard let self else { return }
            self.isFinishing = false
            switch said {
            case .success(let all):
                self.model.submit(heard: all)
                self.noted(.ended(words: all.split(whereSeparator: \.isWhitespace).count), speech)
            case .failure(is CancellationError): break
            case .failure(let error):
                if !gaveUp, case .awaited = self.model.sound {
                    self.model.submit(heard: "")
                } else {
                    let isUnanswered = self.isAnswering && !speech.isDead && Self.isSilence(error)
                    self.model.stopListening(because: isUnanswered ? nil : error.localizedDescription)
                }
                self.noted(.failed(error.localizedDescription), speech)
            }
        }
    }

    private static func isSilence(_ error: any Error) -> Bool { if case SpeechProblem.noSound = error { true } else { false } }

    /// Whether the user speaks to answer which app was meant.
    private var isAnswering: Bool { if case .choosing = model.phase { true } else { false } }

    /// What was said last, whose words may still be to come.
    private weak var finishing: (any Listening)?

    private func end() {
        holding?.cancel()
        bursts.cancel()
        speech = nil
    }

    /// Drops what was said, now that the bar goes.
    public func cancel() {
        let speech = speech
        end()
        speech?.cancel()
        if isFinishing { finishing?.cancel() }
        model.stopListening()
    }
}
