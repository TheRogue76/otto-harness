import HarnessClient
import HarnessProtocol
import Testing
@testable import HarnessTower

struct PracticeTests {
    @Test func theListScrollsAndNothingElse() {
        var practice = Practice()
        #expect(practice.run(["scroll down 300"]).succeeded)
        #expect(practice.top == 3 && practice.hasMoved)
        #expect(practice.run(["scroll up"]).succeeded)
        #expect(practice.top == 0)
        for _ in 0..<9 { _ = practice.run(["scroll down 900"]) }
        #expect(practice.top == Practice.trails.count - 8)
        #expect(!practice.run(["open files"]).succeeded)
        #expect(!practice.run(["scroll left"]).succeeded)
    }
}

struct TalkSetupTests {
    @Test func theStepsFollowEachOther() {
        #expect(TalkSetupStep.voice.previous == nil && TalkSetupStep.tryIt.next == nil)
        #expect(TalkSetupStep.allCases.map { $0.title(speaks: true) } == ["Voice", "Your AI", "Shortcut", "Try it"])
    }

    @Test func nothingMentionsSpeakingWhereItIsntOffered() {
        #expect(TalkSetupStep.voice.title(speaks: false) == "The bar")
        #expect(!TalkTexts.offer(speaks: false).contains("say"))
        #expect(!SpeechTexts.swayLines(command: "otto", speaks: false).contains("pressed"))
    }

    @Test func swayGetsBothLinesForHolding() {
        #expect(SpeechTexts.swayLines(command: "otto", speaks: true).split(separator: "\n") == [
            "bindsym --no-repeat Ctrl+Alt+space exec otto ask --pressed", "bindsym --release Ctrl+Alt+space exec otto ask --released",
        ])
    }

    @Test func requestsToTryAreForAppsThatAreThere() {
        #expect(TryRequests.all(browser: "Firefox", files: "Files", maps: nil, thinks: false).map(\.said) == ["Open Firefox", "Open Firefox and go to example.com"])
        #expect(TryRequests.all(browser: "Web", files: "Files", maps: "Maps", thinks: true).map(\.said) == ["Open Web", "Open Files", "Open Maps and find a coffee place in Cupertino"])
        #expect(TryRequests.all(browser: nil, files: nil, maps: nil, thinks: true).isEmpty)
    }
}

struct SpeechTextsTests {
    private let speech = TowerState.Talk.Speech(download: 498_301_114, room: 706_092_048)

    @Test func theQuestionSaysWhatItTakes() {
        let question = SpeechTexts.question(speech)
        for part in ["GitHub", "sherpa-onnx", "Parakeet Ultra", "about 480 MB", "about 680 MB", "about 1.2 GB of memory", "Your voice never leaves"] { #expect(question.contains(part), "\(part)") }
        #expect(SpeechTexts.credit.hasPrefix("Speech model: Parakeet Ultra by Moondream, from NVIDIA's Parakeet, CC BY 4.0"))
        #expect(!question.contains("used before"))
        #expect(SpeechTexts.older(speech) == nil)
    }

    @Test func whoSpokeToItBeforeIsToldWhatIsNewAndWhatGoes() {
        var speech = speech
        speech.older = 696_245_905
        let question = SpeechTexts.question(speech)
        for part in ["To speak to it again", "removed then", "about 480 MB"] { #expect(question.contains(part), "\(part)") }
        #expect(SpeechTexts.older(speech) == "Remove the old files (about 660 MB)")
    }

    @Test func theBarSaysWhatSpeakingStillNeeds() {
        #expect(SpeechTexts.lacks(.absent).contains("go to Talk and press Download"))
        for standing in [TowerState.Talk.Speech.Standing.getting, .checking, .unpacking] { #expect(SpeechTexts.lacks(standing).contains("still being downloaded")) }
    }

    @Test func progressIsSaidWhileItIsUnderWay() {
        var speech = speech
        #expect(SpeechTexts.progress(speech) == nil)
        (speech.standing, speech.progress) = (.getting, 0.419)
        #expect(SpeechTexts.progress(speech) == "Downloading, 41% of about 480 MB")
        speech.standing = .ready
        #expect(SpeechTexts.progress(speech) == nil)
        #expect(TowerState.Talk.Speech.about(1_300_000_000, up: true) == "about 1.3 GB")
    }

    @Test func aMicrophoneThatIsGoneIsSaidAndStaysInTheList() {
        let desk = MicrophoneDevice(id: "desk", name: "Desk Microphone")
        let inputs = SoundInputs(devices: [desk], usual: desk, recorder: .pipeWire("/usr/bin/pw-record"))
        #expect(SpeechTexts.problem(inputs, picked: "desk") == nil)
        #expect(SpeechTexts.problem(inputs, picked: "trail")?.contains("isn't connected") == true)
        #expect(SpeechTexts.choices(inputs, picked: "trail").map(\.name) == ["The one your desktop uses", "Desk Microphone", "Not connected"])
        #expect(SpeechTexts.problem(SoundInputs(recorder: .pipeWire("")), picked: "") == "No microphone is connected.")
        #expect(SpeechTexts.problem(SoundInputs(), picked: "") == SoundInputs.missing)
        let camp = SoundInputs(devices: inputs.devices + [MicrophoneDevice(id: "camp", name: "Camp Headset", isHeadset: true)], usual: inputs.usual, recorder: inputs.recorder)
        #expect(SpeechTexts.note(camp, picked: "") == nil)
        #expect(SpeechTexts.note(camp, picked: "camp")?.contains("“Speak now”") == true)
    }
}
