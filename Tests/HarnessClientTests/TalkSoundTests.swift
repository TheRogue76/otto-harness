@testable import HarnessClient
import Testing

/// Speaking to a microphone that isn't on yet when listening is asked for.
@MainActor
@Suite struct TalkSoundTests {
    private func model(_ apps: [KnownApp] = []) -> TalkModel {
        let model = TalkModel { _, _, _ in .init(succeeded: true, reply: "sent") }
        model.apps = { apps }
        model.open(app: "42", named: "Notes")
        return model
    }

    @Test func listeningIsTakenToHearAtOnce() async {
        let model = model()
        model.listen()
        #expect(model.phase == .listening(""))
        #expect(model.sound == .expected)
        #expect(model.sound.prompt == "Listening…")
        model.soundCame()
        #expect(model.sound == .expected)
        model.submit(heard: "")
        #expect(model.phase == .failed("Nothing was heard."))
        #expect(model.tooEarly == nil)
    }

    @Test func aHeadsetIsWaitedForUntilItsFirstSound() async {
        let model = model()
        model.awaitSound(from: .headset)
        #expect(model.sound == .expected)
        model.listen()
        model.awaitSound(from: .headset)
        #expect(model.phase == .listening(""))
        #expect(model.sound == .awaited(from: .headset))
        #expect(model.sound.prompt == "Getting your headset ready…")
        model.soundCame()
        #expect(model.sound == .arrived)
        #expect(model.sound.prompt == "Speak now")
        model.submit(heard: "scroll down")
        await model.finish()
        guard case .done(["scroll down"], _) = model.phase else { Issue.record("\(model.phase)"); return }
        #expect(model.sound == .expected)
    }

    @Test func wordsAreSoundToo() async {
        let model = model()
        model.listen()
        model.awaitSound(from: .microphone)
        #expect(model.sound.prompt == "Turning on the microphone…")
        model.hear("Type")
        #expect(model.sound == .arrived)
        model.awaitSound(from: .microphone)
        #expect(model.sound == .arrived)
        model.stopListening()
        #expect(model.sound == .expected)
        #expect(model.phase == .waiting)
    }

    @Test func finishingBeforeAnySoundIsTooEarlyAndNoEmptyRequest() async {
        let model = model()
        model.listen()
        model.awaitSound(from: .headset)
        model.submit(heard: " ")
        #expect(model.tooEarly == .headset)
        #expect(model.sound == .expected)
        #expect(model.phase == .failed("That was too early: a headset's microphone needs a moment to turn on. Speak once it says “Speak now”."))
        model.listen()
        #expect(model.tooEarly == nil)
        model.awaitSound(from: .headset)
        model.stopListening(because: "No sound came from Camp Headset.")
        #expect(model.tooEarly == nil)
        #expect(model.phase == .failed("No sound came from Camp Headset."))
    }

    @Test func aQuestionStaysOpenWhenTheAnswerCameTooEarly() async {
        let model = model([KnownApp(name: "Trails", id: "a.trails"), KnownApp(name: "Trails Dev", id: "a.dev")])
        model.text = "open Trails"
        model.submit()
        await model.finish()
        guard case .choosing(let apps) = model.phase else { Issue.record("\(model.phase)"); return }
        model.listen()
        model.awaitSound(from: .headset)
        #expect(model.phase == .choosing(apps))
        #expect(model.sound == .awaited(from: .headset))
        model.submit(heard: "")
        #expect(model.phase == .choosing(apps))
        #expect(model.tooEarly == .headset)
        model.listen()
        model.awaitSound(from: .headset)
        model.soundCame()
        model.submit(heard: "The dev one.")
        await model.finish()
        guard case .done = model.phase else { Issue.record("\(model.phase)"); return }
        #expect(model.tooEarly == nil)
    }
}
