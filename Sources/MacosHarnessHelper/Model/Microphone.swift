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
    /// What has come from it so far.
    struct State: Sendable {
        var device = ""
        var pieces = 0
        /// The loudest sample so far, from 0 to 1.
        var peak: Float = 0
        /// How loud the last piece was, from 0 to 1.
        var level: Float = 0
    }

    private let queue = DispatchQueue(label: "otto.microphone", qos: .userInitiated)
    private let state = Mutex(State())
    private let wanted: String
    private let hear: @Sendable (AVAudioPCMBuffer) -> Void
    private var engine: AVAudioEngine?
    private var watching: (any NSObjectProtocol)?
    private var isOn = true
    private var starts = 0

    /// How often it is started again before it is given up.
    private static let mostStarts = 4
    /// How long it may give no sound before it is started again.
    private static let patience: DispatchTimeInterval = .milliseconds(1_500)

    /// Turns on the input with the id `wanted`, or the usual one, and hands on each piece of sound.
    init(_ wanted: String, hear: @escaping @Sendable (AVAudioPCMBuffer) -> Void) {
        (self.wanted, self.hear) = (wanted, hear)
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

    private func start() {
        guard isOn else { return }
        starts += 1
        guard starts <= Self.mostStarts else { return }
        let device = MicrophoneDevice.wanted(wanted)
        state.withLock { $0.device = device?.name ?? "" }
        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        if let device, device.id != MicrophoneDevice.usual?.id, let unit = input.audioUnit {
            var number = device.number
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &number, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return startAgain() }
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.startAgain() }
        }
        input.installTap(onBus: 0, bufferSize: 2_048, format: format) { [weak self] sound, _ in self?.take(sound) }
        do {
            try engine.start()
        } catch {
            return startAgain()
        }
        let (count, turn) = (now.pieces, starts)
        queue.asyncAfter(deadline: .now() + Self.patience) {
            guard self.isOn, self.starts == turn, self.now.pieces == count else { return }
            self.startAgain()
        }
    }

    private func startAgain() {
        guard isOn else { return }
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
        state.withLock {
            $0.pieces += 1
            $0.level = peak
            $0.peak = max($0.peak, peak)
        }
        if let own = Self.first(of: sound) { hear(own) }
    }

    /// The first channel of a piece, of an input that has several.
    static func first(of sound: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard sound.format.channelCount > 1 else { return sound }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sound.format.sampleRate, channels: 1), let samples = sound.floatChannelData,
              let single = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: sound.frameLength), let place = single.floatChannelData?[0] else { return nil }
        single.frameLength = sound.frameLength
        for index in 0..<Int(sound.frameLength) { place[index] = samples[0][index * sound.stride] }
        return single
    }

    /// How strong a piece of sound is as a whole, from 0 to 1.
    static func strength(of sound: AVAudioPCMBuffer) -> Float {
        guard let samples = sound.floatChannelData?[0], sound.frameLength > 0 else { return 0 }
        return ((0..<Int(sound.frameLength)).reduce(Float(0)) { $0 + samples[$1] * samples[$1] } / Float(sound.frameLength)).squareRoot()
    }

    /// The loudest sample of a piece, from 0 to 1.
    static func peak(of sound: AVAudioPCMBuffer) -> Float {
        guard let samples = sound.floatChannelData?[0] else { return 0 }
        return (0..<Int(sound.frameLength)).reduce(0) { max($0, abs(samples[$1])) }
    }
}
