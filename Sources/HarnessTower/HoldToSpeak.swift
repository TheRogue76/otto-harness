import Foundation
import HarnessClient

/// Turns the keys that are held into a request, as on the Mac: it listens from the moment they go down,
/// takes them for speaking once they have been down for a while, and hands the words on as they come.
@MainActor
final class HoldToSpeak {
    /// How long things take before something is made of them.
    struct Times {
        /// How long the keys are held before it means speaking and not a press.
        var hold: Duration = .milliseconds(250)
        /// How long no word changes before the words so far are taken, since they come in bursts.
        var settles: Duration = .milliseconds(60)
        /// How long a microphone may give nothing while the user speaks.
        var silence: Duration = .seconds(5)
        /// How long the microphone is on at most, in case the desktop never says that the keys came up.
        var longest: Duration = .seconds(120)
    }

    /// Whether a key such as Control is held; nil when that can't be told. A desktop may not say that a
    /// shortcut's keys came up, as Sway doesn't once another key was pressed meanwhile.
    var isModifierHeld: () -> Bool? = { nil }

    private let model: TalkModel
    private let times: Times
    private var speech: (any Listening)?
    private var (holding, settling): (Task<Void, Never>?, Task<Void, Never>?)
    /// Whether the keys have been down long enough to be speaking.
    private var isHeld = false
    private var isFinishing = false
    private var words = ""
    private var failure: (any Error)?

    init(_ model: TalkModel, times: Times = Times()) { (self.model, self.times) = (model, times) }

    /// Whether the keys are down, as far as is known.
    var isDown: Bool { speech != nil }

    /// Starts listening, now that the keys are down, which they have been for `already`. Nothing happens
    /// while a request is being done or its last words are still to come.
    func press(_ speech: any Listening, from microphone: String, already: Duration = .zero) {
        guard self.speech == nil, !isFinishing, !model.isWorking else { return }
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

    /// Takes the words heard so far once a burst of them has ended.
    private func heard(_ words: String) {
        self.words = words
        settling?.cancel()
        guard isHeld, !Self.isCutOff(words) else { return }
        settling = Task { [weak self, times] in
            try? await Task.sleep(for: times.settles)
            if !Task.isCancelled { self?.model.hear(words) }
        }
    }

    /// Whether the words end before the app to quit has been named, which alone would quit the one in front.
    static func isCutOff(_ words: String) -> Bool {
        words.split(whereSeparator: \.isWhitespace).last?.trimmingCharacters(in: .punctuationCharacters).lowercased() == "quit"
    }

    /// Takes in that no more words will come, which is said once the keys have been held for long enough.
    private func broke(_ error: any Error) {
        guard isHeld else { return failure = error }
        end()
        model.stopListening(because: error.localizedDescription)
    }

    /// Ends the listening when the microphone still gives nothing after all its starts or can't be started,
    /// and when the keys are down for too long.
    private func watch(_ speech: any Listening) async {
        let started = ContinuousClock.now
        var (hadModifier, without) = (false, 0)
        while !Task.isCancelled, self.speech === speech {
            let (state, passed) = (speech.state, ContinuousClock.now - started)
            switch isModifierHeld() {
            case true?: (hadModifier, without) = (true, 0)
            case false? where hadModifier: without += 1
            default: without = 0
            }
            if without > 2 || state.failure != nil || (state.pieces == 0 && passed >= times.silence) || passed >= times.longest {
                _ = letGo()
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Ends what was said, now that the keys have come up; true when it was only a short press, after which
    /// nothing is listened to.
    func letGo() -> Bool {
        guard let speech else { return false }
        let wasHeld = isHeld
        end()
        guard wasHeld else {
            speech.cancel()
            return true
        }
        isFinishing = true
        Task { [weak self] in
            let said: Result<String, any Error>
            do { said = .success(try await speech.finish()) } catch { said = .failure(error) }
            guard let self else { return }
            self.isFinishing = false
            switch said {
            case .success(let all): self.model.submit(heard: all)
            case .failure(is CancellationError): break
            case .failure(let error): self.model.stopListening(because: error.localizedDescription)
            }
        }
        finishing = speech
        return false
    }

    /// What was said last, whose words may still be to come.
    private weak var finishing: (any Listening)?

    private func end() {
        holding?.cancel()
        settling?.cancel()
        speech = nil
    }

    /// Drops what was said, now that the bar goes.
    func cancel() {
        let speech = speech
        end()
        speech?.cancel()
        if isFinishing { finishing?.cancel() }
        model.stopListening()
    }
}
