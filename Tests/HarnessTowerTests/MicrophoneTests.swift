import Foundation
import Glibc
import Synchronization
import Testing
@testable import HarnessTower

/// A folder of made-up programs, in place of the sound server's.
struct ToolFolder: ~Copyable {
    let path: String

    init() throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("otto-tools-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(atPath: path) }

    @discardableResult
    func add(_ name: String, _ script: String) throws -> String {
        let file = "\(path)/\(name)"
        try "#!/bin/sh\n\(script)\n".write(toFile: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file)
        return file
    }
}

/// What a microphone handed on, from any thread.
final class HeardSound: Sendable {
    private let pieces = Mutex<[Data]>([])
    func add(_ piece: Data) { pieces.withLock { $0.append(piece) } }
    var all: Data { pieces.withLock { $0.reduce(Data(), +) } }
}

struct SoundInputsTests {
    private static let pipeWire = """
        [{"id": 30, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Audio/Sink", "node.name": "speakers", "node.description": "Speakers"}}},
         {"id": 31, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Audio/Source", "node.name": "desk", "node.description": "Desk Microphone", "priority.session": 900}}},
         {"id": 32, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Audio/Source/Virtual", "node.name": "camp", "node.description": "Camp Headset", "priority.session": 2000}}},
         {"id": 33, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Stream/Input/Audio", "node.name": "recorder"}}},
         {"id": 41, "type": "PipeWire:Interface:Metadata", "props": {"metadata.name": "default"}, "metadata": [{"subject": 0, "key": "default.audio.source", "value": {"name": "NAME"}}]}]
        """

    @Test func theInputsAndTheUsualOneAreReadFromPipeWire() {
        var inputs = SoundInputs()
        inputs.take(pipeWire: Data(Self.pipeWire.replacingOccurrences(of: "NAME", with: "desk").utf8))
        #expect(inputs.devices.map(\.name) == ["Desk Microphone", "Camp Headset"])
        #expect(inputs.usual?.id == "desk")
        #expect(inputs.wanted("camp")?.name == "Camp Headset")
        #expect(inputs.wanted("gone")?.id == "desk")
        #expect(inputs.wanted("")?.id == "desk")
    }

    @Test func aHeadsetIsOnOnceItsOwnMicrophoneRuns() {
        let standIn = #"{"type": "PipeWire:Interface:Node", "info": {"state": "running", "props": {"media.class": "Audio/Source", "node.name": "camp", "node.description": "Camp Headset", "device.id": 70, "bluez5.loopback": true}}}"#
        let other = #"{"type": "PipeWire:Interface:Node", "info": {"state": "running", "props": {"media.class": "Audio/Source", "node.name": "desk", "node.description": "Desk Microphone", "device.id": 71}}}"#
        func own(_ state: String, _ device: Int, _ kind: String = "Audio/Source/Internal", _ more: String = "") -> String {
            #"{"type": "PipeWire:Interface:Node", "info": {"state": "\#(state)", "props": {"media.class": "\#(kind)", "node.name": "own", "device.id": \#(device)\#(more)}}}"#
        }
        func headset(_ nodes: String...) -> MicrophoneDevice? {
            var inputs = SoundInputs()
            inputs.take(pipeWire: Data("[\(([standIn, other] + nodes).joined(separator: ","))]".utf8))
            #expect(inputs.devices.map(\.id) == ["camp", "desk"])
            #expect(inputs.wanted("desk") == MicrophoneDevice(id: "desk", name: "Desk Microphone"))
            return inputs.wanted("camp")
        }
        #expect(headset() == MicrophoneDevice(id: "camp", name: "Camp Headset", isHeadset: true, isOn: false))
        #expect(headset(own("suspended", 70))?.isOn == false)
        #expect(headset(own("running", 72))?.isOn == false)
        #expect(headset(own("running", 70))?.isOn == true)
        #expect(headset(own("running", 70, "Audio/Source", #", "bluez5.loopback-target": true"#))?.isOn == true)
    }

    @Test func whatTheComputerPlaysIsNeverTheMicrophone() {
        var inputs = SoundInputs()
        inputs.take(pipeWire: Data(Self.pipeWire.replacingOccurrences(of: "NAME", with: "speakers").utf8))
        #expect(inputs.usual?.id == "camp")
        inputs.take(pulseAudio: Data(#"[{"name": "speakers.monitor", "description": "Monitor of Speakers", "monitor_source": "speakers"}]"#.utf8), usual: "speakers.monitor")
        #expect(inputs.devices.isEmpty)
        #expect(inputs.usual == nil)
    }

    @Test func theInputsAreReadFromPulseAudio() {
        var inputs = SoundInputs()
        let list = #"[{"name": "speakers.monitor", "monitor_source": "speakers"}, {"name": "desk", "description": "Desk Microphone", "monitor_source": ""}, {"name": "camp", "description": "Camp Headset"}]"#
        inputs.take(pulseAudio: Data(list.utf8), usual: "camp")
        #expect(inputs.devices.map(\.id) == ["desk", "camp"])
        #expect(inputs.usual?.name == "Camp Headset")
    }

    @Test func pulseAudioIsAskedWherePipeWireKnowsOfNoInput() throws {
        let tools = try ToolFolder()
        try tools.add("pw-record", "echo '  -a, --raw  RAW mode'")
        try tools.add("pw-dump", "echo '[]'")
        try tools.add("parec", "exit 0")
        try tools.add("pactl", #"case "$1" in get-default-source) echo desk;; *) echo '[{"name": "desk", "description": "Desk Microphone"}]';; esac"#)
        let inputs = SoundInputs.read(path: tools.path)
        #expect(inputs.recorder == .pulseAudio("\(tools.path)/parec"))
        #expect(inputs.usual?.name == "Desk Microphone")
        try tools.add("pw-dump", "cat <<'X'\n\(Self.pipeWire.replacingOccurrences(of: "NAME", with: "desk"))\nX")
        #expect(SoundInputs.read(path: tools.path).recorder == .pipeWire("\(tools.path)/pw-record"))
    }

    @Test func theInputIsAlwaysNamedToTheProgramThatRecords() {
        let device = MicrophoneDevice(id: "desk", name: "Desk Microphone")
        let pipeWire = SoundInputs(recorder: .pipeWire("/pw-record")).command(for: device) ?? []
        #expect(pipeWire.contains("desk"))
        #expect(pipeWire.contains { $0.contains(#""node.dont-fallback": true"#) })
        #expect(SoundInputs(recorder: .pulseAudio("/parec")).command(for: device)?.contains("--device=desk") == true)
        #expect(SoundInputs().command(for: device) == nil)
    }
}

struct MicrophoneTests {
    private static let desk = MicrophoneDevice(id: "desk", name: "Desk Microphone")

    private static func inputs(_ program: String) -> @Sendable () -> SoundInputs {
        { SoundInputs(devices: [desk], usual: desk, recorder: .pulseAudio(program)) }
    }

    private static func until(_ limit: Duration = .seconds(5), _ isTrue: () -> Bool) async {
        let end = ContinuousClock.now + limit
        while !isTrue(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private static func isAlive(_ file: String) -> Bool {
        guard let pid = try? String(contentsOfFile: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), let number = Int32(pid) else { return false }
        return kill(number, 0) == 0
    }

    @Test func soundIsHandedOnUntilItIsTurnedOffAndTheProgramEnds() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "echo $$ > \(tools.path)/pid\nwhile :; do printf 'ab'; sleep 0.02; done")
        let heard = HeardSound()
        let microphone = Microphone("", read: Self.inputs(program)) { heard.add($0) }
        await Self.until { heard.all.count >= 8 }
        #expect(Self.isAlive("\(tools.path)/pid"))
        await microphone.stopAndWait()
        let count = heard.all.count
        #expect(count >= 8 && count.isMultiple(of: 2))
        #expect(microphone.now.device == "Desk Microphone")
        #expect(microphone.now.starts == 1)
        #expect(!Self.isAlive("\(tools.path)/pid"))
        try await Task.sleep(for: .milliseconds(60))
        #expect(heard.all.count == count)
    }

    @Test func whatWasOnItsWayWhenItWasTurnedOffStillComes() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "trap 'printf end!; exit 0' TERM\nprintf begins\nwhile :; do sleep 0.01; done")
        let heard = HeardSound()
        let microphone = Microphone("", read: Self.inputs(program)) { heard.add($0) }
        await Self.until { !heard.all.isEmpty }
        await microphone.stopAndWait()
        #expect(String(decoding: heard.all, as: UTF8.self) == "beginsend!")
    }

    @Test func aMicrophoneThatGivesNothingIsStartedFourTimes() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "echo x >> \(tools.path)/starts\nexec sleep 60")
        let microphone = Microphone("", patience: .milliseconds(60), read: Self.inputs(program)) { _ in }
        await Self.until { microphone.now.starts == Microphone.mostStarts }
        try await Task.sleep(for: .milliseconds(400))
        #expect(microphone.now.starts == 4)
        #expect(microphone.now.pieces == 0)
        #expect(try String(contentsOfFile: "\(tools.path)/starts", encoding: .utf8) == "x\nx\nx\nx\n")
        await microphone.stopAndWait()
    }

    @Test func oneThatEndsIsStartedAgainAndGoesOn() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "if [ -e \(tools.path)/once ]; then while :; do printf cd; sleep 0.02; done; fi\ntouch \(tools.path)/once\nprintf ab")
        let heard = HeardSound()
        let microphone = Microphone("", read: Self.inputs(program)) { heard.add($0) }
        await Self.until { heard.all.count > 4 }
        await microphone.stopAndWait()
        #expect(String(decoding: heard.all, as: UTF8.self).hasPrefix("abcd"))
        #expect(microphone.now.starts == 2)
    }

    @Test func oneThatStaysOnEndsWhenItsInputIsGoneThoughThereIsAnother() async throws {
        let tools = try ToolFolder()
        let heard = HeardSound()
        let program = try tools.add("parec", "head -c 640 /dev/urandom")
        let (desk, camp) = (MicrophoneDevice(id: "desk", name: "Desk Microphone"), MicrophoneDevice(id: "camp", name: "Camp Headset"))
        let microphone = Microphone("desk", stays: true, patience: .milliseconds(100), read: {
            SoundInputs(devices: heard.all.isEmpty ? [desk, camp] : [camp], usual: camp, recorder: .pulseAudio(program))
        }, hear: { heard.add($0) })
        await Self.until { microphone.now.isGone }
        #expect(microphone.now.isGone)
        #expect(microphone.now.device == "Desk Microphone")
        microphone.stop()
    }

    @Test func oneThatNoLongerGivesSoundIsGivenUp() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "exit 1")
        let microphone = Microphone("", stays: true, patience: .milliseconds(20), read: Self.inputs(program), hear: { _ in })
        await Self.until { microphone.now.hasEnded }
        #expect(microphone.now.hasEnded)
        #expect(microphone.now.starts == Microphone.mostStarts)
        microphone.stop()
    }

    @Test func quietIsSoundAllTheSame() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "head -c 640 /dev/zero\nexec sleep 60")
        let microphone = Microphone("", read: Self.inputs(program)) { _ in }
        await Self.until { microphone.now.pieces > 0 }
        await microphone.stopAndWait()
        #expect(microphone.now.pieces > 0)
        #expect(microphone.now.peak == 0)
    }

    /// A headset whose own microphone runs once `file` is there.
    private static func headset(_ program: String, _ file: String = "/nowhere") -> @Sendable () -> SoundInputs {
        {
            let camp = MicrophoneDevice(id: "camp", name: "Camp Headset", isHeadset: true, isOn: FileManager.default.fileExists(atPath: file))
            return SoundInputs(devices: [camp], usual: camp, recorder: .pulseAudio(program))
        }
    }

    private static let brief = Microphone.Waiting(asks: .milliseconds(20), silence: .milliseconds(200), longest: .milliseconds(300))

    @Test func aHeadsetGetsReadyUntilItsFirstSoundWhichIsHandedOnWithTheSilence() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "head -c 640 /dev/zero\nwhile [ ! -e \(tools.path)/talks ]; do sleep 0.01; done\nprintf abcd\nexec sleep 60")
        let heard = HeardSound()
        let microphone = Microphone("", read: Self.headset(program)) { heard.add($0) }
        await Self.until { heard.all.count == 640 }
        #expect(microphone.now.isGettingReady)
        try Data().write(to: URL(fileURLWithPath: "\(tools.path)/talks"))
        await Self.until { heard.all.count > 640 }
        #expect(!microphone.now.isGettingReady)
        await microphone.stopAndWait()
        #expect(heard.all.count == 644)
    }

    @Test func aHeadsetThatIsOnAndSilentIsReadyAfterAWhile() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "head -c 640 /dev/zero\nexec sleep 60")
        let microphone = Microphone("", waiting: Self.brief, read: Self.headset(program, "\(tools.path)/on")) { _ in }
        await Self.until { microphone.now.pieces > 0 }
        #expect(microphone.now.isGettingReady)
        try Data().write(to: URL(fileURLWithPath: "\(tools.path)/on"))
        let since = ContinuousClock.now
        await Self.until { !microphone.now.isGettingReady }
        #expect(ContinuousClock.now - since >= .milliseconds(190))
        #expect(!microphone.now.neverCameOn)
        #expect(microphone.now.peak == 0)
        await microphone.stopAndWait()
    }

    @Test func aHeadsetThatNeverComesOnIsGivenUp() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "head -c 640 /dev/zero\nexec sleep 60")
        let microphone = Microphone("", waiting: Self.brief, read: Self.headset(program)) { _ in }
        await Self.until { microphone.now.neverCameOn }
        #expect(microphone.now.neverCameOn && microphone.now.isGettingReady)
        await microphone.stopAndWait()
    }

    @Test func aHeadsetThatIsOnAlreadyAndOtherMicrophonesNeverGetReady() async throws {
        let tools = try ToolFolder()
        let program = try tools.add("parec", "head -c 640 /dev/zero\nexec sleep 60")
        for read in [Self.headset(program, program), Self.inputs(program)] {
            let microphone = Microphone("", read: read) { _ in }
            while microphone.now.pieces == 0 {
                #expect(!microphone.now.isGettingReady)
                await Task.yield()
            }
            #expect(!microphone.now.isGettingReady)
            await microphone.stopAndWait()
        }
    }

    @Test func withNothingThatRecordsItSaysWhatToInstall() async throws {
        let microphone = Microphone("", read: { SoundInputs() }) { _ in }
        await Self.until { microphone.now.failure != nil }
        #expect(microphone.now.failure?.contains("pipewire-bin") == true)
        await microphone.stopAndWait()
        #expect(microphone.now.starts == 1)
    }

    @Test func theLoudestSampleIsKnown() {
        #expect(Samples.all(in: Data([0, 0, 0xFF, 0x7F, 0, 0x80])) == [0, 32_767, -32_768])
        #expect(Samples.peak(of: Data([0, 0, 0, 0xC0])) == 0.5)
        #expect(Samples.peak(of: Data()) == 0)
    }
}
