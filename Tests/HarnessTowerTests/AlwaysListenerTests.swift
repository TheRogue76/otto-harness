import Foundation
import HarnessClient
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessTower

/// The process that listens, as this build has it, with words from a script and sound from a made-up program.
@MainActor
struct AlwaysListenerTests {
    private final class Told {
        var heard: [String] = []
        var paused: [String] = []
        var sounds: [TalkSound] = []
        var asked = 0
        var (spoke, noises) = (0, 0)
        var failure: String?
    }

    private static let program = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("otto-tower").path
    nonisolated private static let desk = MicrophoneDevice(id: "desk", name: "Desk Microphone")
    private static let three = #"{"loads": 0.05, "requests": [{"heard": [{"at": 0.1, "words": "open"}, {"at": 0.2, "words": "open notes"}], "final": "Open Notes."}, {"heard": [{"at": 0.1, "words": "go back"}], "final": "Go back."}, {"heard": [{"at": 0.1, "words": "stop"}]}]}"#

    private func keeper(_ tools: borrowing ToolFolder, _ script: String, warm: Duration = .seconds(60)) throws -> SpeechKeeper {
        let file = "\(tools.path)/script.json"
        try script.write(toFile: file, atomically: true, encoding: .utf8)
        let environment = [HarnessProduct.environmentVariable(SpeechProcess.variable): "1", HarnessProduct.environmentVariable("SPEECH_SCRIPT"): file]
        return SpeechKeeper(warm: warm) { _ in try SpeechWorker(program: Self.program, environment: environment) }
    }

    /// A program that records: noise all the time, with a voice as long as the file `voice` is there.
    private func recorder(_ tools: borrowing ToolFolder) throws -> String {
        let loud = "\(tools.path)/loud", quiet = "\(tools.path)/quiet"
        func write(_ size: Int, _ path: String) {
            let samples = (0..<320).map { Int16((Double.random(in: -20...20) + Double(size) * sin(Double($0) * 0.25)).rounded()) }
            _ = FileManager.default.createFile(atPath: path, contents: samples.withUnsafeBufferPointer { unsafe Data(buffer: $0) })
        }
        write(4_000, loud)
        write(0, quiet)
        return try tools.add("parec", "while :; do if [ -e '\(tools.path)/voice' ]; then cat '\(loud)'; else cat '\(quiet)'; fi; sleep 0.018; done")
    }

    private func speak(_ tools: borrowing ToolFolder, _ isSpeaking: Bool) {
        let file = "\(tools.path)/voice"
        if isSpeaking { _ = FileManager.default.createFile(atPath: file, contents: nil) } else { try? FileManager.default.removeItem(atPath: file) }
    }

    private func listener(_ keeper: SpeechKeeper, _ program: String, _ told: Told, times: AlwaysListener.Times = .init(), devices: @escaping @Sendable () -> [MicrophoneDevice] = { [Self.desk] }) -> AlwaysListener {
        AlwaysListener(keeper, folder: "", times: times, outlets: .init(
            names: { told.asked += 1; return [] }, speaks: { told.spoke += 1 }, wordless: { told.noises += 1 }, heard: { told.heard.append($0) }, paused: { told.paused.append($0) },
            stands: { told.sounds.append($0) }, ended: { told.failure = $0.localizedDescription }
        )) { wanted, hear in
            Microphone(wanted, stays: true, read: { SoundInputs(devices: devices(), usual: devices().first, recorder: .pulseAudio(program)) }, hear: hear)
        }
    }

    private func until(_ limit: Duration = .seconds(8), _ isTrue: () -> Bool) async {
        let end = ContinuousClock.now + limit
        while !isTrue(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func oneRequestAfterAnotherIsHeardUpToItsPause() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.three)
        let listener = listener(keeper, try recorder(tools), told)
        listener.start(from: "")
        await until { told.sounds.last == .arrived }
        try await Task.sleep(for: .milliseconds(1_200))
        for wanted in [["Open Notes."], ["Open Notes.", "Go back."]] {
            speak(tools, true)
            try await Task.sleep(for: .milliseconds(900))
            speak(tools, false)
            await until { told.paused.count >= wanted.count }
            #expect(told.paused == wanted)
        }
        #expect(told.heard.contains("open notes"))
        #expect(told.asked == 2)
        #expect(told.sounds.filter { $0 == .arrived }.count == 1)
        listener.stop()
        #expect(keeper.isWarm)
        #expect(told.failure == nil)
        keeper.end()
    }

    @Test func wordsThatNoLongerChangeEndARequestWhereItIsNeverQuiet() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.three)
        var times = AlwaysListener.Times()
        times.stillness = .milliseconds(500)
        let listener = listener(keeper, try recorder(tools), told, times: times)
        listener.start(from: "")
        await until { told.sounds.last == .arrived }
        try await Task.sleep(for: .milliseconds(1_200))
        speak(tools, true)
        await until { !told.paused.isEmpty }
        #expect(told.paused.first == "open notes")
        speak(tools, false)
        listener.stop()
        keeper.end()
    }

    @Test func aNoiseWithoutWordsIsNoLongerTakenForAVoice() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, #"{"loads": 0.05, "requests": [{"heard": [], "final": ""}, {"heard": [{"at": 0.1, "words": "go back"}], "final": "Go back."}]}"#)
        var times = AlwaysListener.Times()
        times.wordless = .milliseconds(500)
        let listener = listener(keeper, try recorder(tools), told, times: times)
        listener.start(from: "")
        await until { told.sounds.last == .arrived }
        try await Task.sleep(for: .milliseconds(1_200))
        speak(tools, true)
        await until { told.noises > 0 }
        let spoke = told.spoke
        #expect(spoke > 3)
        try await Task.sleep(for: .milliseconds(400))
        #expect(told.spoke == spoke)
        #expect(told.noises == 1)
        speak(tools, false)
        await until { !told.paused.isEmpty }
        speak(tools, true)
        try await Task.sleep(for: .milliseconds(900))
        speak(tools, false)
        await until { told.paused.count > 1 }
        #expect(told.paused == ["", "Go back."])
        #expect(told.spoke > spoke + 3 && told.noises == 1)
        listener.stop()
        keeper.end()
    }

    @Test func whatIsBeingSaidWhenItIsStoppedIsDropped() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.three)
        let listener = listener(keeper, try recorder(tools), told)
        listener.start(from: "")
        await until { told.sounds.last == .arrived }
        try await Task.sleep(for: .milliseconds(1_200))
        speak(tools, true)
        await until { !told.heard.isEmpty }
        listener.stop()
        speak(tools, false)
        try await Task.sleep(for: .milliseconds(300))
        #expect(told.paused.isEmpty)
        keeper.end()
    }

    @Test func aMicrophoneThatIsUnpluggedEndsItWithItsName() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.three)
        let isThere = Mutex(true)
        let program = try tools.add("parec", "for i in 1 2 3 4 5 6 7 8 9 10; do head -c 640 /dev/urandom; sleep 0.02; done")
        let other = MicrophoneDevice(id: "camp", name: "Camp Headset")
        let listener = listener(keeper, program, told) { isThere.withLock { $0 } ? [Self.desk] : [other] }
        listener.start(from: "")
        await until { told.sounds.last == .arrived }
        isThere.withLock { $0 = false }
        await until { told.failure != nil }
        #expect(told.failure == "Desk Microphone isn't connected any more, so nobody is listening.")
        keeper.end()
    }

    @Test func theProcessIsKeptAsLongAsItListens() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.three, warm: .milliseconds(200))
        let listener = listener(keeper, try recorder(tools), told)
        listener.start(from: "")
        try await Task.sleep(for: .milliseconds(900))
        #expect(keeper.isWarm)
        listener.stop()
        await until { !keeper.isWarm }
        #expect(!keeper.isWarm)
    }
}
