import Foundation

/// One of the computer's sound inputs.
struct MicrophoneDevice: Equatable, Sendable, Identifiable {
    /// Its lasting name for the sound server.
    var id: String
    var name: String
    /// Whether it is what PipeWire shows for a Bluetooth headset, whose microphone is off while the headset
    /// plays music. It gives silence until then.
    var isHeadset = false
    /// Whether what it stands for is on.
    var isOn = true
}

/// The sound inputs there are now, and the program that records from them: PipeWire's own, or PulseAudio's
/// where that is missing or knows of no input.
struct SoundInputs: Equatable, Sendable {
    /// What records, by where it is.
    enum Recorder: Equatable, Sendable {
        case pipeWire(String)
        case pulseAudio(String)
    }

    var devices: [MicrophoneDevice] = []
    /// The input the desktop uses unless told otherwise.
    var usual: MicrophoneDevice?
    /// Nil when neither program is on this computer.
    var recorder: Recorder?

    /// What to say when nothing can record.
    static let missing = "Speaking needs pw-record or parec. They come in the package pipewire-bin (pipewire-utils on Fedora) and in pulseaudio-utils."

    /// The input with `id`, or the usual one when that is empty or not connected.
    func wanted(_ id: String) -> MicrophoneDevice? { devices.first { $0.id == id } ?? usual }

    /// Reads which inputs there are, which takes some milliseconds.
    static func read(path: String = ProcessInfo.processInfo.environment["PATH"] ?? "") -> SoundInputs {
        var found = SoundInputs()
        if let record = Programs.find("pw-record", in: path), Programs.output(of: record, ["--help"]).contains("--raw") {
            found.recorder = .pipeWire(record)
            if let dump = Programs.find("pw-dump", in: path) { found.take(pipeWire: Data(Programs.output(of: dump, []).utf8)) }
        }
        guard found.devices.isEmpty, let record = Programs.find("parec", in: path), let list = Programs.find("pactl", in: path) else { return found }
        let usual = Programs.output(of: list, ["get-default-source"]).trimmingCharacters(in: .whitespacesAndNewlines)
        var other = SoundInputs(recorder: .pulseAudio(record))
        other.take(pulseAudio: Data(Programs.output(of: list, ["-f", "json", "list", "sources"]).utf8), usual: usual)
        return found.recorder == nil || !other.devices.isEmpty ? other : found
    }

    /// Takes the inputs from what `pw-dump` tells of everything there is.
    mutating func take(pipeWire data: Data) {
        let all = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        var (found, chosen): ([(device: MicrophoneDevice, priority: Int, owner: Int?)], String?) = ([], nil)
        var running: Set<Int> = []
        for object in all {
            if object["type"] as? String == "PipeWire:Interface:Metadata", (object["props"] as? [String: Any])?["metadata.name"] as? String == "default" {
                let entry = (object["metadata"] as? [[String: Any]])?.first { $0["key"] as? String == "default.audio.source" }
                chosen = (entry?["value"] as? [String: Any])?["name"] as? String
            }
            guard let info = object["info"] as? [String: Any], let props = info["props"] as? [String: Any], let kind = props["media.class"] as? String,
                  kind.hasPrefix("Audio/Source") || kind == "Audio/Duplex", let id = props["node.name"] as? String else { continue }
            let owner = props["device.id"] as? Int
            guard kind != "Audio/Source/Internal", !Self.isTrue(props["bluez5.loopback-target"]) else {
                if let owner, info["state"] as? String == "running" { running.insert(owner) }
                continue
            }
            let name = props["node.description"] as? String ?? props["node.nick"] as? String ?? id
            let device = MicrophoneDevice(id: id, name: name, isHeadset: Self.isTrue(props["bluez5.loopback"]))
            found.append((device, props["priority.session"] as? Int ?? 0, owner))
        }
        for index in found.indices where found[index].device.isHeadset {
            found[index].device.isOn = found[index].owner.map(running.contains) ?? false
        }
        devices = found.map(\.device)
        usual = devices.first { $0.id == chosen } ?? found.max { $0.priority < $1.priority }?.device
    }

    private static func isTrue(_ value: Any?) -> Bool { value as? Bool ?? (value as? String == "true") }

    /// Takes the inputs from what `pactl` lists, leaving out those that give what the computer plays.
    mutating func take(pulseAudio data: Data, usual chosen: String) {
        let all = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        devices = all.compactMap { source in
            guard let id = source["name"] as? String, (source["monitor_source"] as? String ?? "").isEmpty else { return nil }
            return MicrophoneDevice(id: id, name: source["description"] as? String ?? id)
        }
        usual = devices.first { $0.id == chosen } ?? devices.first
    }

    /// The command that records `device` as 16 kHz, 16 bits and one channel to its output. It ends when the
    /// input goes away: left to itself PipeWire would go on with what the computer plays.
    func command(for device: MicrophoneDevice) -> [String]? {
        switch recorder {
        case .pipeWire(let program):
            let properties = #"{ "node.name": "otto", "application.name": "Otto", "media.name": "What you say", "node.dont-fallback": true, "node.dont-reconnect": true }"#
            return [program, "--raw", "--rate", "16000", "--channels", "1", "--format", "s16", "--latency", "20ms", "--target", device.id, "-P", properties, "-"]
        case .pulseAudio(let program):
            return [program, "--raw", "--rate=16000", "--channels=1", "--format=s16le", "--latency-msec=20", "--client-name=Otto", "--stream-name=What you say", "--device=\(device.id)"]
        case nil: return nil
        }
    }
}

/// Small programs of the system's that are run for what they print.
enum Programs {
    /// Where `name` is among the folders of `path`, or in the usual ones.
    static func find(_ name: String, in path: String) -> String? {
        (path.split(separator: ":").map(String.init) + ["/usr/bin", "/bin", "/usr/local/bin"]).map { "\($0)/\(name)" }.first(where: FileManager.default.isExecutableFile)
    }

    /// What a program prints, but not for longer than `limit`; empty when it doesn't run.
    static func output(of program: String, _ arguments: [String], limit: Duration = .seconds(2)) -> String {
        guard let child = try? ChildProcess(program, arguments) else { return "" }
        let late = DispatchWorkItem { child.terminate() }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + limit / .seconds(1), execute: late)
        var all = Data()
        while case let more = child.read(), !more.isEmpty { all += more }
        late.cancel()
        child.end()
        return String(decoding: all, as: UTF8.self)
    }
}
