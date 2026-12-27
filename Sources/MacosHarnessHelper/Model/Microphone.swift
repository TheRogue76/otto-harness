import AudioToolbox
import AVFoundation
import CoreAudio
import HarnessProtocol
import Synchronization

/// One of the Mac's sound inputs.
struct MicrophoneDevice: Identifiable, Equatable, Sendable {
    /// Its lasting name for the system.
    var id: String
    var name: String
    var number: AudioDeviceID
    /// How it is connected: built in, bluetooth, usb, continuity or other.
    var kind: String

    /// Every input there is now.
    static var all: [MicrophoneDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var numbers = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &numbers) == noErr else { return [] }
        return numbers.filter(hasInput).compactMap(device).filter { !$0.id.hasPrefix("CADefaultDeviceAggregate") && !$0.name.hasPrefix("CADefaultDeviceAggregate") }
    }

    /// The input the system uses unless told otherwise.
    static var usual: MicrophoneDevice? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var number = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &number) == noErr, number != 0 else { return nil }
        return device(number)
    }

    /// The input with `id`, or the usual one when that is empty or not connected.
    static func wanted(_ id: String) -> MicrophoneDevice? {
        all.first { $0.id == id } ?? usual
    }

    private static func device(_ number: AudioDeviceID) -> MicrophoneDevice? {
        guard let id = text(kAudioDevicePropertyDeviceUID, of: number), let name = text(kAudioObjectPropertyName, of: number) else { return nil }
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(number, &address, 0, nil, &size, &transport)
        let kind = switch transport {
        case kAudioDeviceTransportTypeBuiltIn: "built in"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "bluetooth"
        case kAudioDeviceTransportTypeUSB: "usb"
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless: "continuity"
        default: "other"
        }
        return MicrophoneDevice(id: id, name: name, number: number, kind: kind)
    }

    private static func hasInput(_ number: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(number, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func text(_ selector: AudioObjectPropertySelector, of number: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(number, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

/// The microphone while it is on. It starts apart from the interface, since a headset can take
/// seconds, and starts again when the system changes how the device is connected.
final class Microphone: @unchecked Sendable {
    /// What happened to it, for a diagnosis: when, in seconds from the start, and what.
    struct Event: Codable, Sendable {
        var time: Double
        var what: String
    }

    /// What has come from it so far.
    struct State: Sendable {
        var device = ""
        var pieces = 0
        /// The loudest sample so far, from 0 to 1.
        var peak: Float = 0
        /// How loud the last piece was, from 0 to 1.
        var level: Float = 0
        var events: [Event] = []
        var failure: String?
    }

    private let queue = DispatchQueue(label: "otto.microphone", qos: .userInitiated)
    private let state = Mutex(State())
    private let begun = ContinuousClock.now
    private let wanted: String
    private let filtersNoise: Bool
    private let hear: @Sendable (AVAudioPCMBuffer) -> Void
    private var engine: AVAudioEngine?
    private var watching: (any NSObjectProtocol)?
    private var isOn = true
    private var starts = 0

    /// How many of its starts may use the filter, since not every device works with it.
    private static let filteredStarts = 2
    /// How often it is started again before it is given up.
    private static let mostStarts = 4
    /// How long it may give no sound before it is started again.
    private static let patience: DispatchTimeInterval = .milliseconds(1_500)

    /// Turns on the input with the id `wanted`, or the usual one, and hands on each piece of sound.
    /// With `filtersNoise`, through the system's filter for voices.
    init(_ wanted: String, filtersNoise: Bool = false, hear: @escaping @Sendable (AVAudioPCMBuffer) -> Void) {
        (self.wanted, self.filtersNoise, self.hear) = (wanted, filtersNoise, hear)
        queue.async { self.start() }
    }

    var now: State { state.withLock { $0 } }

    /// Turns it off, once the piece it is filling is full.
    func stop() {
        queue.async {
            self.isOn = false
            self.tearDown()
        }
    }

    private func note(_ what: String) {
        let time = (ContinuousClock.now - begun) / .seconds(1)
        state.withLock { $0.events.append(Event(time: (time * 1_000).rounded() / 1_000, what: what)) }
    }

    private func start() {
        guard isOn else { return }
        starts += 1
        guard starts <= Self.mostStarts else { return }
        let device = MicrophoneDevice.wanted(wanted)
        state.withLock { $0.device = device?.name ?? "" }
        note("start \(starts): \(device.map { "\($0.name), \($0.kind)" } ?? "no input")")
        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        if let device, device.id != MicrophoneDevice.usual?.id, let unit = input.audioUnit {
            var number = device.number
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &number, UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr { note("choosing it failed: \(status)") }
        }
        if filtersNoise, starts <= Self.filteredStarts {
            do {
                try input.setVoiceProcessingEnabled(true)
                input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
                note("with the noise filter")
            } catch {
                note("the noise filter failed: \(error.localizedDescription)")
            }
        }
        let format = input.outputFormat(forBus: 0)
        note("format: \(Int(format.sampleRate)) Hz, \(format.channelCount) channels")
        guard format.sampleRate > 0, format.channelCount > 0 else { return startAgain("it has no format yet") }
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.startAgain("the system changed how it is connected") }
        }
        input.installTap(onBus: 0, bufferSize: 2_048, format: format) { [weak self] sound, _ in self?.take(sound) }
        do {
            try engine.start()
            note("on")
        } catch {
            state.withLock { $0.failure = error.localizedDescription }
            return startAgain("it didn't start: \(error.localizedDescription)")
        }
        let (count, turn) = (now.pieces, starts)
        queue.asyncAfter(deadline: .now() + Self.patience) {
            guard self.isOn, self.starts == turn, self.now.pieces == count else { return }
            self.startAgain("it gave no sound")
        }
    }

    private func startAgain(_ reason: String) {
        guard isOn else { return }
        note(reason)
        tearDown()
        queue.asyncAfter(deadline: .now() + .milliseconds(150)) { self.start() }
    }

    private func tearDown() {
        if let watching { NotificationCenter.default.removeObserver(watching) }
        watching = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func take(_ sound: AVAudioPCMBuffer) {
        let peak = Self.peak(of: sound)
        let isFirst = state.withLock {
            $0.pieces += 1
            $0.level = peak
            $0.peak = max($0.peak, peak)
            return $0.pieces == 1
        }
        if isFirst { note("first sound") }
        if let own = Self.first(of: sound) { hear(own) }
    }

    /// The first channel of a piece, which is the speaker's voice where the system's filter adds channels
    /// of its own.
    static func first(of sound: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard sound.format.channelCount > 1 else { return sound }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sound.format.sampleRate, channels: 1), let samples = sound.floatChannelData,
              let single = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: sound.frameLength), let place = single.floatChannelData?[0] else { return nil }
        single.frameLength = sound.frameLength
        for index in 0..<Int(sound.frameLength) { place[index] = samples[0][index * sound.stride] }
        return single
    }

    /// The loudest sample of a piece, from 0 to 1.
    static func peak(of sound: AVAudioPCMBuffer) -> Float {
        guard let samples = sound.floatChannelData?[0] else { return 0 }
        return (0..<Int(sound.frameLength)).reduce(0) { max($0, abs(samples[$1])) }
    }
}

/// Writes the pieces of sound it is handed to a file of its own.
final class SoundKeeper: @unchecked Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("otto-\(UUID().uuidString).caf")
    private var file: AVAudioFile?

    /// Adds a piece; the pieces come one at a time, and those in another form than the first are left
    /// out.
    func take(_ sound: AVAudioPCMBuffer) {
        if file == nil { file = try? AVAudioFile(forWriting: url, settings: sound.format.settings) }
        guard file?.processingFormat == sound.format else { return }
        try? file?.write(from: sound)
    }
}
