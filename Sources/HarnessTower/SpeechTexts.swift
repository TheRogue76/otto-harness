import Foundation
import HarnessClient
import HarnessProtocol

/// What the window says about speaking to the bar.
enum SpeechTexts {
    static let license = "https://creativecommons.org/licenses/by/4.0/"
    static let model = "https://huggingface.co/moondream/parakeet-ultra"
    static let engineLicense = "https://github.com/k2-fsa/sherpa-onnx/blob/v2.0.4/LICENSE"
    static let source = "https://github.com/k2-fsa/sherpa-onnx/releases"

    /// What is fetched, from where, and what it takes, before the user says yes.
    static func question(_ speech: TowerState.Talk.Speech) -> String {
        (speech.older == nil ? "To hear you, \(name) needs a speech engine and the speech model Parakeet Ultra once." : "\(name) hears much better with a new speech model, Parakeet Ultra. To speak to it again, download that once; the files used before are removed then.")
            + " The engine and the model come from the sherpa-onnx project on GitHub: \(size(speech.download)) to download and \(size(speech.room, up: true)) on the disk. "
            + "They use about 1.2 GB of memory while \(name) listens. Your voice never leaves this computer."
    }

    private static let name = HarnessProduct.displayName

    /// What the bar says to a user who wants to speak to it when the files for that aren't there.
    static func lacks(_ standing: TowerState.Talk.Speech.Standing) -> String {
        standing == .absent
            ? "To hear you, \(name) needs its speech model once: open \(name), go to Talk and press Download. You can type until then."
            : "The speech model is still being downloaded. You can type until then."
    }

    /// What removing the files of an earlier version frees; nil without any.
    static func older(_ speech: TowerState.Talk.Speech) -> String? {
        speech.older.map { "Remove the old files (\(size($0)))" }
    }

    static let licenseName = "CC BY 4.0"
    static let modelName = "Parakeet Ultra"
    static let engineLicenseName = "Apache License 2.0"

    /// Whose work it is, once it is there.
    static let credit = "Speech model: Parakeet Ultra by Moondream, from NVIDIA's Parakeet, \(licenseName), converted by the sherpa-onnx project. "
        + "Speech engine: sherpa-onnx, \(engineLicenseName)."

    static func size(_ bytes: Int, up: Bool = false) -> String { TowerState.Talk.Speech.about(bytes, up: up) }

    /// How far it is; nil while nothing is under way.
    static func progress(_ speech: TowerState.Talk.Speech) -> String? {
        let percent = Int(speech.progress * 100)
        return switch speech.standing {
        case .getting: "Downloading, \(percent)% of \(size(speech.download))"
        case .checking: "Checking that it is what it should be"
        case .unpacking: "Unpacking, \(percent)%"
        case .absent, .ready: nil
        }
    }

    /// What is wrong with the microphones, and what to do about it.
    static func problem(_ inputs: SoundInputs, picked: String) -> String? {
        if inputs.recorder == nil { return SoundInputs.missing }
        if inputs.devices.isEmpty { return "No microphone is connected." }
        if !picked.isEmpty, !inputs.devices.contains(where: { $0.id == picked }) { return "The microphone you picked isn't connected. Until it is, the one your desktop uses listens." }
        return nil
    }

    /// What to know about the microphone that listens; nil unless it is a Bluetooth headset's.
    static func note(_ inputs: SoundInputs, picked: String, isAlways: Bool = false) -> String? {
        guard inputs.wanted(picked)?.isHeadset == true else { return nil }
        if isAlways { return "A Bluetooth headset takes a few seconds to turn its microphone on. Talk once the bar says “Always listening”." }
        return "A Bluetooth headset takes a few seconds to turn its microphone on. Hold the keys, and talk when it says “\(TalkSound.arrived.prompt)”. Until you let go, what it plays sounds worse."
    }

    /// What to do while a request waits for the keys, which would get into what it sends.
    static let letGo = "Let go of the keys to go on."

    /// What to tell a user who let the keys go before the microphone was on.
    static func tooEarly(_ source: TalkSound.Source) -> String { "\(source.tooEarly) Keep holding the keys until then." }

    /// What the switch for speaking does, under its name.
    static func hears(isAlways: Bool) -> String {
        "What you say becomes text on this computer." + (isAlways ? "" : " The microphone is on only while you hold the keys.")
    }

    /// What the switch for listening all the time does, under its name. The keys are the bar's, where they are known.
    static func always(isOn: Bool, keys: String?, isHeadset: Bool, escapeWaits: Bool = false) -> String {
        let keys = keys ?? "the shortcut"
        guard isOn else { return "Off, the microphone is on only while you hold \(keys)." }
        return "Press \(keys) to start and again to stop. The microphone stays on in between, and all you say that isn’t a simple request goes to your AI."
            + (isHeadset ? " Your Bluetooth headset plays music in call quality meanwhile." : " With a Bluetooth headset, music plays in call quality meanwhile.")
            + (escapeWaits ? " Escape stops it too once you have logged out and back in." : "")
    }

    /// What stops the listening while the bar always listens, by its keys where they are known.
    static func stops(_ keys: String?) -> String { keys.map { "\($0) to stop" } ?? "" }

    /// How to ask more, on the card with a longer answer.
    static func asksMore(isAlways: Bool, keys: String?) -> String {
        if isAlways { return "Go on talking to ask more" }
        return keys.map { "\($0) to ask more" } ?? ""
    }

    /// The microphones to pick from, by id and name, the desktop's own first.
    static func choices(_ inputs: SoundInputs, picked: String) -> [MicrophoneDevice] {
        let missing = picked.isEmpty || inputs.devices.contains { $0.id == picked } ? [] : [MicrophoneDevice(id: picked, name: "Not connected")]
        return [MicrophoneDevice(id: "", name: "The one your desktop uses")] + inputs.devices.map { MicrophoneDevice(id: $0.id, name: $0.name) } + missing
    }

    /// The lines that give the bar its keys in Sway's settings.
    static func swayLines(command: String, speaks: Bool) -> String {
        guard speaks else { return "bindsym Ctrl+Alt+space exec \(command) ask" }
        return "bindsym --no-repeat Ctrl+Alt+space exec \(command) ask --pressed\nbindsym --release Ctrl+Alt+space exec \(command) ask --released"
    }
}

/// Requests to try at the end of the setup, for the apps that are there.
enum TryRequests {
    /// The browsers whose tabs Otto can send to an address, by a word of their names.
    private static let known = ["firefox", "librewolf", "waterfox", "chrome", "chromium", "brave", "edge", "vivaldi", "opera"]

    /// What to say and what it takes. `browser`, `files` and `maps` are the names of the user's apps.
    static func all(browser: String?, files: String?, maps: String?, thinks: Bool) -> [(said: String, what: String)] {
        let plain = "No AI"
        var requests: [(String, String)] = []
        if let browser {
            requests.append(("Open \(browser)", plain))
            if known.contains(where: { browser.lowercased().contains($0) }) { requests.append(("Open \(browser) and go to example.com", plain)) }
        }
        if requests.count < 2, let files { requests.append(("Open \(files)", plain)) }
        if thinks {
            if let maps { requests.append(("Open \(maps) and find a coffee place in Cupertino", "Your AI works this one out")) }
            else if let browser { requests.append(("Open \(browser) and find the weather in Cupertino", "Your AI works this one out")) }
        }
        return requests
    }
}
