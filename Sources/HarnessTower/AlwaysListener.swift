import Foundation
import HarnessClient
import Synchronization

/// Listens to one request after another until it is stopped, as on the Mac: the microphone stays on, and each
/// request gets a fresh start of the engine, which has nothing to do while nobody speaks.
@MainActor
final class AlwaysListener {
    /// How long things take before something is made of them.
    struct Times {
        /// How long no word may change before that ends a request, where it is never quiet.
        var stillness: Duration = .milliseconds(1_800)
        /// How long no word changes before the words so far are passed on, since they come in bursts.
        var settles: Duration = .milliseconds(60)
        /// How long the sound of a request waits for the names that may come up in it.
        var names: Duration = .milliseconds(250)
        /// How long the microphone may give nothing before that is said, as while the keys are held.
        var slow: Duration = .milliseconds(500)
        /// How long the last words of a request may take once the engine is loaded, and how long that may take.
        var (lastWords, loading): (Duration, Duration) = (.seconds(10), .seconds(20))
        /// How long a voice is taken for one without any words, once the engine is loaded.
        var wordless: Duration = .seconds(3)
    }

    /// What becomes of what is heard.
    struct Outlets {
        /// Asks for the names that may come up in what the user begins to say.
        var names: @MainActor () async -> [String]
        /// Is told as long as somebody speaks, before there are words.
        var speaks: @MainActor () -> Void = {}
        /// Is told once that what sounded like a voice has no words.
        var wordless: @MainActor () -> Void = {}
        /// Gets the words heard since the last pause, each time they change.
        var heard: @MainActor (String) -> Void
        /// Gets all of them at the next one.
        var paused: @MainActor (String) -> Void
        /// Is told how the microphone stands until it has given sound.
        var stands: @MainActor (TalkSound) -> Void
        /// Is told why it can't go on listening, which has then ended.
        var ended: @MainActor (any Error) -> Void
    }

    /// Something that is being said, or whose last words are still to come.
    private struct Request {
        /// Its number among those the process that listens has had.
        let number: Int
        /// The sound that waits for the names; nil once the names have been told.
        var held: Data? = Data()
        var words = ""
        /// Since when there could have been words, and whether it is taken for a noise.
        var began = ContinuousClock.now
        var isNoise = false
        var changed = ContinuousClock.now
        /// When it was ended.
        var ended: ContinuousClock.Instant?
    }

    /// The gate, which the microphone's thread takes its sound to.
    private final class Door: Sendable {
        private let gate = Mutex(SoundGate())
        func take(_ sound: Data) -> [SoundGate.Step] { gate.withLock { $0.take(sound) } }
        func cut() { gate.withLock { $0.cut() } }
    }

    private let keeper: SpeechKeeper
    private let folder: String
    private let times: Times
    private let outlets: Outlets
    private let makeMicrophone: SpeechListener.MakeMicrophone
    private let door = Door()
    private var microphone: Microphone?
    private var worker: SpeechWorker?
    /// What is being said now, and what was said before it whose last words are still to come.
    private var current: Request?
    private var ending: [Request] = []
    private var isOn = false
    private var hasSound = false
    private var (following, watching, settling): (Task<Void, Never>?, Task<Void, Never>?, Task<Void, Never>?)

    init(
        _ keeper: SpeechKeeper, folder: String, times: Times = Times(), outlets: Outlets,
        microphone: @escaping SpeechListener.MakeMicrophone = { Microphone($0, stays: true, hear: $1) }
    ) {
        (self.keeper, self.folder, self.times, self.outlets, makeMicrophone) = (keeper, folder, times, outlets, microphone)
    }

    /// Turns on the input with the id `name`, or the desktop's own when that is empty.
    func start(from name: String) {
        do {
            let worker = try keeper.worker(folder)
            worker.said = { [weak self] in self?.take($0) }
            worker.ended = { [weak self] in self?.end(because: $0) }
            (self.worker, isOn) = (worker, true)
        } catch {
            return outlets.ended(SpeechProblem.ended(error.localizedDescription))
        }
        let (steps, incoming) = AsyncStream.makeStream(of: SoundGate.Step.self)
        let door = door
        microphone = makeMicrophone(name) { sound in door.take(sound).forEach { incoming.yield($0) } }
        following = Task { [weak self] in
            for await step in steps { self?.take(step) }
        }
        watching = Task { [weak self] in await self?.watch() }
    }

    /// Stops listening and drops what was said since the last pause.
    func stop() {
        guard isOn else { return }
        isOn = false
        for task in [following, watching, settling] { task?.cancel() }
        microphone?.stop()
        if current != nil { worker?.end(.drop) }
        (current, ending) = (nil, [])
        keeper.rest()
    }

    private func end(because problem: any Error) {
        guard isOn else { return }
        stop()
        outlets.ended(problem)
    }

    private func take(_ step: SoundGate.Step) {
        guard isOn else { return }
        switch step {
        case .begins(let sound):
            outlets.speaks()
            begin(with: sound)
        case .goesOn(let sound):
            noteVoice()
            pass(sound)
        case .pauses: finish()
        }
    }

    /// Tells that somebody goes on speaking, or once that it must be a noise, when no words have come of it.
    private func noteVoice() {
        guard var request = current else { return }
        if worker?.isReady != true || !ending.isEmpty { request.began = .now }
        let isNoise = request.words.isEmpty && .now - request.began > times.wordless
        if isNoise, !request.isNoise { outlets.wordless() }
        request.isNoise = isNoise
        current = request
        if !isNoise { outlets.speaks() }
    }

    /// Has the engine start on what is being said, once it has the names for it.
    private func begin(with sound: Data) {
        guard let worker else { return }
        let request = Request(number: worker.requests + 1, held: sound)
        current = request
        Task { [weak self, outlets] in
            let names = await outlets.names()
            self?.tell(names, for: request.number)
        }
        Task { [weak self, times] in
            try? await Task.sleep(for: times.names)
            self?.tell([], for: request.number)
        }
    }

    /// Tells the engine the names and then the sound that has waited for them. Later ones are of no use.
    private func tell(_ names: [String], for number: Int) {
        guard let request = current, request.number == number, let held = request.held else { return }
        if !names.isEmpty { worker?.expect(names) }
        worker?.hear(held)
        current?.held = nil
        current?.changed = .now
    }

    private func pass(_ sound: Data) {
        guard let request = current else { return }
        if request.held == nil { worker?.hear(sound) } else { current?.held? += sound }
    }

    /// Ends what was being said, whose last words then come.
    private func finish() {
        guard var request = current else { return }
        tell([], for: request.number)
        request.ended = .now
        ending.append(request)
        current = nil
        worker?.end(.end)
    }

    /// Ends what was being said where it isn't quiet, with the words there are, which have long been all.
    private func cut(_ request: Request) {
        door.cut()
        current = nil
        worker?.end(.drop)
        settling?.cancel()
        outlets.paused(request.words)
    }

    /// Takes a line about a request. The engine does one after another, so what is said after a pause is only
    /// heard once the last words before it are there.
    private func take(_ line: SpeechLine) {
        guard isOn, let words = line.words else { return }
        if line.isFinal == true, let index = ending.firstIndex(where: { $0.number == line.request }) {
            settling?.cancel()
            ending.remove(at: index)
            outlets.paused(words)
        } else if line.isFinal != true, line.request == current?.number || ending.contains(where: { $0.number == line.request }) {
            if var request = current, request.number == line.request, request.words != words {
                (request.words, request.changed) = (words, .now)
                current = request
            }
            settle(words)
        }
    }

    /// Passes the words on once a burst of them has ended.
    private func settle(_ words: String) {
        settling?.cancel()
        settling = Task { [weak self, times] in
            try? await Task.sleep(for: times.settles)
            if !Task.isCancelled, let self, self.isOn { self.outlets.heard(words) }
        }
    }

    /// Follows the microphone and the words until it is stopped.
    private func watch() async {
        let started = ContinuousClock.now
        while isOn, !Task.isCancelled {
            if let microphone { note(microphone.now, after: .now - started) }
            guard isOn else { return }
            if let request = current, !request.words.isEmpty, ending.isEmpty, .now - request.changed > times.stillness { cut(request) }
            if let worker, let ended = ending.first?.ended, .now - max(ended, worker.isReady ? ended : worker.started + times.loading) > times.lastWords {
                keeper.end()
                return end(because: SpeechProblem.tooSlow)
            }
            try? await Task.sleep(for: .milliseconds(hasSound ? 100 : 40))
        }
    }

    /// Tells how the microphone stands until it has given sound, and ends the listening once it is lost.
    private func note(_ state: Microphone.State, after passed: Duration) {
        if let why = state.failure { return end(because: SpeechProblem.noRecorder(why)) }
        if state.isGone { return end(because: SpeechProblem.gone(state.device)) }
        if state.hasEnded || state.neverCameOn { return end(because: SpeechProblem.noSound(from: state.device)) }
        guard !hasSound else { return }
        if state.isGettingReady { return outlets.stands(.awaited(from: .headset)) }
        if state.pieces > 0 {
            hasSound = true
            outlets.stands(.arrived)
        } else if passed >= times.slow {
            outlets.stands(.awaited(from: .microphone))
        }
    }
}
