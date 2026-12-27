import Foundation
import Glibc
import HarnessProtocol
import Testing
@testable import HarnessTower

struct SoundFrameTests {
    @Test func framesAreReadHoweverTheyArrive() throws {
        let sent: [SoundFrame] = [.sound(Data([1, 2, 3, 4])), .end, .drop, .names(["Text Editor", "Trail"]), .names([]), .sound(Data([5, 6]))]
        let all = sent.reduce(Data()) { $0 + $1.data }
        for size in 1...all.count {
            var (bytes, read) = (Data(), [SoundFrame]())
            for start in stride(from: 0, to: all.count, by: size) {
                bytes += all[start..<min(start + size, all.count)]
                while let frame = try SoundFrame.next(in: &bytes) { read.append(frame) }
            }
            #expect(read == sent)
            #expect(bytes.isEmpty)
        }
    }

    @Test func aLengthThatCantBeIsRefused() {
        var bytes = Data([0, 0, 0, 0x7F, 1])
        #expect(throws: POSIXError.self) { try SoundFrame.next(in: &bytes) }
    }
}

struct SpeechServingTests {
    /// Counts the samples, or fails.
    private final class Counting: SpeechEngine {
        struct Broken: Error {}
        var (count, resets) = (0, 0)
        var silence = SpeechSilence()
        /// Every piece it was given: how many samples, and whether they were silent.
        var pieces: [String] = []
        func expect(_ names: [String]) { pieces.append(names.joined(separator: ", ")) }
        func hear(_ samples: [Int16]) throws -> String {
            pieces.append("\(samples.count) \(samples.first == 0 ? "silent" : "loud") to \(samples.last == 0 ? "silent" : "loud")")
            count += samples.count
            if count > 1_000 { throw Broken() }
            return count < 4 ? "" : "\(count / 4)"
        }
        func finish() throws -> String {
            defer { count = 0 }
            return "all \(count)"
        }
        func reset() { (count, resets) = (0, resets + 1) }
    }

    private func served(_ frames: [SoundFrame], by engine: Counting = Counting()) throws -> [SpeechLine] {
        let inbox = SpeechProcess.Inbox()
        var lines: [SpeechLine] = []
        for frame in frames { inbox.add(frame) }
        inbox.end()
        try SpeechProcess.serve(engine, inbox) { lines.append($0) }
        return lines
    }

    @Test func eachRequestIsCountedAndEndsWithItsLastWords() throws {
        let lines = try served([.sound(Data(count: 8)), .end, .sound(Data(count: 16)), .end])
        #expect(lines == [
            SpeechLine(isReady: true), SpeechLine(request: 1, words: "1"), SpeechLine(request: 1, words: "all 4", isFinal: true),
            SpeechLine(request: 2, words: "2"), SpeechLine(request: 2, words: "all 8", isFinal: true),
        ])
    }

    @Test func soundThatCameWhileTheEngineLoadedIsHeardAtOnce() throws {
        let lines = try served([.sound(Data(count: 2)), .sound(Data(count: 2)), .sound(Data(count: 4)), .end])
        #expect(lines.dropFirst().map(\.words) == ["1", "all 4"])
    }

    @Test func whatIsDroppedSaysNothingMore() throws {
        let engine = Counting()
        let lines = try served([.sound(Data(count: 8)), .drop, .sound(Data(count: 8)), .end], by: engine)
        #expect(engine.resets == 1)
        #expect(lines.map(\.request) == [0, 1, 2, 2])
    }

    @Test func eachRequestHasTheSilenceTheEngineNeedsAroundIt() throws {
        let engine = Counting()
        engine.silence = SpeechSilence(before: 0.001, after: 0.002)
        let sound = Data([1, 1, 1, 1])
        let inbox = SpeechProcess.Inbox()
        for frame in [SoundFrame.sound(sound), .drop, .end, .sound(sound), .end] { inbox.add(frame) }
        inbox.end()
        try SpeechProcess.serve(engine, inbox) { _ in }
        #expect(engine.pieces == ["18 silent to loud", "18 silent to loud", "32 silent to silent"])
        #expect(SpeechSilence.samples(0.6).count == 9_600)
    }

    @Test func anEngineThatFailsEndsIt() {
        #expect(throws: Counting.Broken.self) { try served([.sound(Data(count: 4_000))]) }
    }

    @Test func namesAreToldBeforeTheSoundOfTheirRequest() throws {
        let engine = Counting()
        let sound = SoundFrame.sound(Data([1, 1]))
        _ = try served([.names(["Files"]), sound, .names(["Files", "Trail"]), sound, .end, .names(["Maps"]), sound, .end], by: engine)
        #expect(engine.pieces == ["Files, Trail", "2 loud to loud", "Maps", "1 loud to loud"])
    }

    @Test func anEngineThatIsntThereIsSaid() {
        #expect(throws: SpeechEngines.Missing.self) { try SpeechEngines.load(from: "/nowhere", environment: [:]) }
        #expect(throws: SpeechEngines.Missing.self) { try SpeechEngines.load(from: nil, environment: [:]) }
        #expect(throws: SherpaEngine.Problem.self) { try SpeechEngines.load(from: "/", environment: [:]) }
    }

    @Test func itTakesHalfTheCores() { #expect([1, 2, 4, 6, 8, 32].map(SherpaEngine.threads) == [1, 1, 2, 3, 4, 4]) }
}

#if DEBUG
/// The process that listens, as this build has it, with words from a script.
@MainActor
struct SpeechListenerTests {
    /// What the bar is told.
    private final class Told {
        var words: [String] = []
        var failure: String?
    }

    private static let program = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("otto-tower").path

    private func keeper(_ tools: borrowing ToolFolder, _ script: String, warm: Duration = .seconds(60)) throws -> SpeechKeeper {
        let file = "\(tools.path)/script.json"
        try script.write(toFile: file, atomically: true, encoding: .utf8)
        let environment = [HarnessProduct.environmentVariable(SpeechProcess.variable): "1", HarnessProduct.environmentVariable("SPEECH_SCRIPT"): file]
        return SpeechKeeper(warm: warm) { _ in try SpeechWorker(program: Self.program, environment: environment) }
    }

    private func listener(_ keeper: SpeechKeeper, _ tools: borrowing ToolFolder, records: String = "while :; do head -c 640 /dev/zero; sleep 0.02; done", lastWords: Duration = .seconds(5)) throws -> SpeechListener {
        let program = try tools.add("parec", records)
        let desk = MicrophoneDevice(id: "desk", name: "Desk Microphone")
        return SpeechListener(keeper, folder: "", lastWords: lastWords) { wanted, hear in
            Microphone(wanted, read: { SoundInputs(devices: [desk], usual: desk, recorder: .pulseAudio(program)) }, hear: hear)
        }
    }

    private func until(_ limit: Duration = .seconds(5), _ isTrue: () -> Bool) async {
        let end = ContinuousClock.now + limit
        while !isTrue(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private static let twice = #"{"loads": 0.2, "requests": [{"heard": [{"at": 0.05, "words": "open"}, {"at": 0.1, "words": "open notes"}], "final": "Open Notes."}, {"heard": [{"at": 0.05, "words": "stop"}]}]}"#

    @Test func wordsComeAsTheyAreSaidAndTheProcessIsKept() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.twice)
        let first = try listener(keeper, tools)
        first.start(from: "", heard: { told.words.append($0) }, failed: { told.failure = $0.localizedDescription })
        await until { told.words.last == "open notes" }
        #expect(try await first.finish() == "Open Notes.")
        #expect(told.words.first == "open" || told.words == ["open notes"])
        #expect(keeper.isWarm)
        let kept = try keeper.worker("")
        let second = try listener(keeper, tools)
        second.start(from: "", heard: { told.words.append($0) }, failed: { _ in })
        await until { told.words.last == "stop" }
        #expect(try await second.finish() == "stop")
        #expect(try keeper.worker("") === kept)
        #expect(told.failure == nil)
        keeper.end()
    }

    @Test func whatWasCancelledIsntTheNextRequestsWords() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.twice)
        let first = try listener(keeper, tools)
        first.start(from: "", heard: { _ in }, failed: { _ in })
        first.cancel()
        let second = try listener(keeper, tools)
        second.start(from: "", heard: { told.words.append($0) }, failed: { _ in })
        await until { !told.words.isEmpty }
        #expect(try await second.finish() == "stop")
        #expect(told.words == ["stop"])
        keeper.end()
    }

    @Test func aSilentMicrophoneIsNamedWithoutWaitingForWords() async throws {
        let tools = try ToolFolder()
        let keeper = try keeper(tools, #"{"loads": 3, "requests": []}"#)
        let listener = try listener(keeper, tools, records: "exec sleep 60")
        listener.start(from: "", heard: { _ in }, failed: { _ in })
        try await Task.sleep(for: .milliseconds(100))
        let started = ContinuousClock.now
        await #expect(throws: SpeechProblem.noSound(from: "Desk Microphone")) { try await listener.finish() }
        #expect(ContinuousClock.now - started < .seconds(1))
        keeper.end()
    }

    @Test func aMicrophoneThatGivesOnlySilenceIsNamedWhenNoWordsCome() async throws {
        let tools = try ToolFolder()
        let keeper = try keeper(tools, #"{"requests": []}"#)
        let silent = try listener(keeper, tools)
        silent.start(from: "", heard: { _ in }, failed: { _ in })
        await until { silent.state.pieces > 0 }
        await #expect(throws: SpeechProblem.noSound(from: "Desk Microphone")) { try await silent.finish() }
        let noisy = try listener(keeper, tools, records: "while :; do printf abcd; sleep 0.02; done")
        noisy.start(from: "", heard: { _ in }, failed: { _ in })
        await until { noisy.state.pieces > 0 }
        #expect(try await noisy.finish() == "")
        keeper.end()
    }

    @Test func aHeadsetThatIsntOnYetGivesNoWordsAndIsntAskedForThem() async throws {
        let tools = try ToolFolder()
        let keeper = try keeper(tools, #"{"loads": 3, "requests": [{"heard": [], "final": "scroll down"}]}"#)
        let program = try tools.add("parec", "while :; do head -c 640 /dev/zero; sleep 0.02; done")
        for longest in [Duration.seconds(6), .milliseconds(100)] {
            let camp = MicrophoneDevice(id: "camp", name: "Camp Headset", isHeadset: true, isOn: false)
            let listener = SpeechListener(keeper, folder: "") { wanted, hear in
                Microphone(wanted, waiting: .init(asks: .milliseconds(20), longest: longest), read: { SoundInputs(devices: [camp], usual: camp, recorder: .pulseAudio(program)) }, hear: hear)
            }
            listener.start(from: "", heard: { _ in }, failed: { _ in })
            await until { listener.state.pieces > 0 && (longest > .seconds(1) || listener.state.neverCameOn) }
            let started = ContinuousClock.now
            if longest > .seconds(1) {
                #expect(try await listener.finish() == "")
            } else {
                await #expect(throws: SpeechProblem.noSound(from: "Camp Headset")) { try await listener.finish() }
            }
            #expect(ContinuousClock.now - started < .seconds(1))
        }
        keeper.end()
    }

    @Test func aProcessThatEndsIsSaidAndAnotherIsStartedNextTime() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, #"{"requests": [{"heard": [{"at": 0.02, "words": "open"}], "endsAt": 0.1}]}"#)
        let first = try listener(keeper, tools)
        first.start(from: "", heard: { told.words.append($0) }, failed: { told.failure = $0.localizedDescription })
        await until { told.failure != nil }
        #expect(told.failure == "What turns speech into text stopped working. Try again.")
        await until { !first.state.device.isEmpty }
        let pieces = first.state.pieces
        try await Task.sleep(for: .milliseconds(150))
        #expect(first.state.pieces <= pieces + 1)
        #expect(!keeper.isWarm)
        #expect(try !keeper.worker("").hasEnded)
        keeper.end()
    }

    @Test func whyItCantStartIsPassedOn() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, #"{"problem": "A file is missing.", "requests": []}"#)
        let listener = try listener(keeper, tools)
        listener.start(from: "", heard: { _ in }, failed: { told.failure = $0.localizedDescription })
        await until { told.failure != nil }
        #expect(told.failure?.contains("A file is missing.") == true)
        keeper.end()
    }

    @Test func lastWordsThatDontComeAreGivenUp() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, #"{"requests": [{"heard": [{"at": 0.02, "words": "open"}], "lasts": 4}]}"#)
        let listener = try listener(keeper, tools, lastWords: .milliseconds(200))
        listener.start(from: "", heard: { told.words.append($0) }, failed: { _ in })
        await until { !told.words.isEmpty }
        await #expect(throws: SpeechProblem.tooSlow) { try await listener.finish() }
        #expect(!keeper.isWarm)
    }

    @Test func theProcessEndsWhenNobodySpeaksForAWhile() async throws {
        let tools = try ToolFolder()
        let told = Told()
        let keeper = try keeper(tools, Self.twice, warm: .milliseconds(300))
        let listener = try listener(keeper, tools)
        listener.start(from: "", heard: { told.words.append($0) }, failed: { _ in })
        await until { !told.words.isEmpty }
        let worker = try keeper.worker("")
        _ = try await listener.finish()
        #expect(keeper.isWarm)
        await until { worker.hasEnded }
        #expect(worker.hasEnded)
        #expect(!keeper.isWarm)
    }
}
#endif
