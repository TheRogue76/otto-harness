import Foundation
import HarnessClient
import Testing
@testable import HarnessTower

/// Speech that a test makes up.
@MainActor
private final class MadeUpSpeech: Listening {
    var state = Microphone.State(device: "Desk Microphone", pieces: 1)
    var last: Result<String, any Error> = .success("")
    private(set) var (startedFrom, isCancelled, isFinished): (String?, Bool, Bool) = (nil, false, false)
    private var heard: (String) -> Void = { _ in }
    private var failed: (any Error) -> Void = { _ in }

    func start(from microphone: String, heard: @escaping @MainActor (String) -> Void, failed: @escaping @MainActor (any Error) -> Void) {
        (startedFrom, self.heard, self.failed) = (microphone, heard, failed)
    }

    func finish() async throws -> String {
        isFinished = true
        return try last.get()
    }

    func cancel() { isCancelled = true }

    func say(_ words: String) { heard(words) }
    func fail(_ error: any Error) { failed(error) }
}

@MainActor
struct HoldToSpeakTests {
    /// The lines that were run, and in which app.
    private final class Ran: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var lines: [String] { lock.withLock { all } }
        func add(_ request: SpokenRequest) { lock.withLock { all += request.lines } }
    }

    private let ran = Ran()
    private let model: TalkModel
    private let hold: HoldToSpeak
    private let speech = MadeUpSpeech()

    init() {
        let ran = ran
        model = TalkModel { request, _, _ in
            ran.add(request)
            return TalkSession.Outcome(succeeded: true, reply: "ok")
        }
        model.open(app: "1", named: "Trail Maps")
        hold = HoldToSpeak(model, times: .init(hold: .milliseconds(40), settles: .milliseconds(10), silence: .milliseconds(200), slow: .milliseconds(80), longest: .seconds(2)))
    }

    private func until(_ isTrue: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(4)
        while !isTrue(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func aShortPressListensToNothing() async throws {
        hold.press(speech, from: "desk")
        #expect(speech.startedFrom == "desk")
        speech.say("open notes")
        #expect(hold.letGo())
        #expect(speech.isCancelled && !speech.isFinished)
        try await Task.sleep(for: .milliseconds(80))
        #expect(model.phase == .waiting)
        #expect(ran.lines.isEmpty)
    }

    @Test func theUserIsBusyUntilTheirLastWordsHaveCome() async {
        #expect(!hold.isBusy)
        hold.press(speech, from: "")
        #expect(hold.isBusy)
        await until { model.phase == .listening("") }
        speech.last = .success("go back")
        #expect(!hold.letGo())
        #expect(!hold.isDown && hold.isBusy)
        await until { !hold.isBusy }
        #expect(!hold.isBusy)
    }

    @Test func partsAreDoneWhileTheKeysAreStillDown() async {
        hold.press(speech, from: "")
        await until { model.phase == .listening("") }
        speech.say("scroll down and then")
        await until { !ran.lines.isEmpty }
        #expect(ran.lines == ["scroll down"])
        #expect(hold.isDown)
        #expect(model.phase == .listening("scroll down and then"))
        speech.last = .success("scroll down and then go back")
        #expect(!hold.letGo())
        await until { if case .done = model.phase { true } else { false } }
        #expect(ran.lines.count == 2)
        #expect(speech.isFinished && !speech.isCancelled)
    }

    @Test func whatIsSaidWhileItWorksGoesToWhatWorks() async {
        model.thinking = ("Trail AI", { _, _, isCancelled in
            while !isCancelled() { try? await Task.sleep(for: .milliseconds(5)) }
            return .init(succeeded: false, reply: "Stopped.")
        }, {})
        model.text = "find the hut"
        model.submit()
        #expect(model.isWorking)
        hold.press(speech, from: "")
        await until { model.phase == .listening("") }
        #expect(model.isWorking)
        speech.last = .success("the nearest one")
        #expect(!hold.letGo())
        await until { model.phase == .thinking("Trail AI") }
        #expect(model.phase == .thinking("Trail AI"))
        model.stop()
    }

    @Test func quittingWaitsForTheNameOfTheApp() async throws {
        hold.press(speech, from: "")
        await until { model.phase == .listening("") }
        speech.say("Quit.")
        try await Task.sleep(for: .milliseconds(80))
        #expect(ran.lines.isEmpty)
        speech.last = .success("quit")
        #expect(!hold.letGo())
        await until { !ran.lines.isEmpty }
        #expect(ran.lines == ["quit"])
    }

    @Test func wordsFromBeforeItWasSpeakingCount() async {
        hold.press(speech, from: "")
        speech.say("scroll down")
        #expect(model.phase == .waiting)
        await until { model.phase == .listening("scroll down") }
        #expect(model.phase == .listening("scroll down"))
        hold.cancel()
    }

    @Test func theTimeTheBarTookToShowCountsAsHeld() async {
        hold.press(speech, from: "", already: .seconds(1))
        await until { model.phase == .listening("") }
        #expect(!hold.letGo())
        await until { model.phase == .failed("Nothing was heard.") }
        #expect(model.phase == .failed("Nothing was heard."))
    }

    @Test func aMicrophoneWithNoSoundIsNamedWhileTheKeysAreDown() async {
        speech.state = Microphone.State(device: "Desk Microphone")
        speech.last = .failure(SpeechProblem.noSound(from: "Desk Microphone"))
        hold.press(speech, from: "")
        await until { if case .failed = model.phase { true } else { false } }
        #expect(model.phase == .failed("No sound came from Desk Microphone. Pick another microphone under Talk in Otto."))
        #expect(!hold.isDown)
        #expect(!hold.letGo())
    }

    @Test func aHeadsetIsWaitedForAndThenSpokenTo() async {
        speech.state = Microphone.State(device: "Camp Headset", pieces: 1, isGettingReady: true)
        hold.press(speech, from: "")
        await until { model.phase == .listening("") }
        await until { model.sound != .expected }
        #expect(model.sound == .awaited(from: .headset))
        speech.state.isGettingReady = false
        await until { model.sound == .arrived }
        #expect(model.sound == .arrived)
        speech.last = .success("scroll down")
        #expect(!hold.letGo())
        await until { !ran.lines.isEmpty }
        #expect(ran.lines == ["scroll down"])
    }

    @Test func keysThatComeUpBeforeAHeadsetIsOnAreTooEarly() async {
        speech.state = Microphone.State(device: "Camp Headset", pieces: 1, isGettingReady: true)
        hold.press(speech, from: "")
        await until { model.phase == .listening("") }
        #expect(!hold.letGo())
        await until { model.tooEarly != nil }
        #expect(model.tooEarly == .headset)
        #expect(model.phase == .failed(TalkSound.Source.headset.tooEarly))
    }

    @Test func aHeadsetIsWaitedForLongerThanAMicrophoneThatGivesNothing() async throws {
        speech.state = Microphone.State(device: "Camp Headset", isGettingReady: true)
        hold.press(speech, from: "")
        try await Task.sleep(for: .milliseconds(400))
        #expect(hold.isDown)
        #expect(model.sound == .awaited(from: .headset))
        hold.cancel()
    }

    @Test func aHeadsetThatNeverComesOnIsNamed() async {
        speech.state = Microphone.State(device: "Camp Headset", pieces: 1, isGettingReady: true, neverCameOn: true)
        speech.last = .failure(SpeechProblem.noSound(from: "Camp Headset"))
        hold.press(speech, from: "")
        await until { if case .failed = model.phase { true } else { false } }
        #expect(model.phase == .failed("No sound came from Camp Headset. Pick another microphone under Talk in Otto."))
        #expect(model.tooEarly == nil)
        #expect(!hold.isDown)
    }

    @Test func aMicrophoneThatIsOnAtOnceNeverSaysOtherwise() async throws {
        hold.press(speech, from: "")
        let end = ContinuousClock.now + .milliseconds(250)
        while ContinuousClock.now < end {
            #expect(model.sound == .expected)
            try await Task.sleep(for: .milliseconds(2))
        }
        hold.cancel()
    }

    @Test func aSlowMicrophoneIsSaidToBeTurnedOn() async {
        speech.state = Microphone.State(device: "Desk Microphone")
        hold.press(speech, from: "")
        await until { model.sound == .awaited(from: .microphone) }
        #expect(model.sound == .awaited(from: .microphone))
        speech.state.pieces = 1
        await until { model.sound == .arrived }
        #expect(model.sound == .arrived)
        hold.cancel()
    }

    @Test func whyNothingCanRecordIsSaidAtOnce() async {
        speech.state = Microphone.State(failure: SoundInputs.missing)
        speech.last = .failure(SpeechProblem.noRecorder(SoundInputs.missing))
        let hold = HoldToSpeak(model, times: .init(hold: .milliseconds(40), silence: .seconds(3)))
        let started = ContinuousClock.now
        hold.press(speech, from: "")
        await until { model.phase == .failed(SoundInputs.missing) }
        #expect(model.phase == .failed(SoundInputs.missing))
        #expect(ContinuousClock.now - started < .seconds(2))
    }

    @Test func aProcessThatStopsIsSaid() async {
        hold.press(speech, from: "")
        await until { model.phase == .listening("") }
        speech.fail(SpeechProblem.ended(nil))
        #expect(model.phase == .failed("What turns speech into text stopped working. Try again."))
        #expect(!hold.isDown)
    }

    @Test func aProcessThatStopsDuringAShortPressIsntSaid() async throws {
        hold.press(speech, from: "")
        speech.fail(SpeechProblem.ended(nil))
        #expect(model.phase == .waiting)
        #expect(hold.letGo())
        try await Task.sleep(for: .milliseconds(80))
        #expect(model.phase == .waiting)
    }

    @Test func closingTheBarDropsWhatWasSaid() async throws {
        hold.press(speech, from: "")
        await until { model.phase == .listening("") }
        speech.say("scroll down")
        hold.cancel()
        #expect(speech.isCancelled)
        #expect(model.phase == .waiting)
        try await Task.sleep(for: .milliseconds(50))
        #expect(ran.lines.isEmpty)
    }

    @Test func keysTheDesktopDoesntTellOfAreSeenToBeUp() async throws {
        var held: Bool? = nil
        hold.isModifierHeld = { held }
        speech.last = .success("scroll down")
        hold.press(speech, from: "")
        try await Task.sleep(for: .milliseconds(250))
        held = false
        try await Task.sleep(for: .milliseconds(250))
        #expect(hold.isDown)
        held = true
        try await Task.sleep(for: .milliseconds(120))
        held = nil
        try await Task.sleep(for: .milliseconds(250))
        #expect(hold.isDown)
        held = false
        await until { !ran.lines.isEmpty }
        #expect(ran.lines == ["scroll down"])
    }

    @Test func keysThatNeverComeUpEndByThemselves() async {
        let hold = HoldToSpeak(model, times: .init(hold: .milliseconds(10), settles: .zero, silence: .seconds(5), longest: .milliseconds(120)))
        speech.last = .success("scroll down")
        hold.press(speech, from: "")
        await until { !ran.lines.isEmpty }
        #expect(ran.lines == ["scroll down"])
        #expect(!hold.isDown)
    }
}
