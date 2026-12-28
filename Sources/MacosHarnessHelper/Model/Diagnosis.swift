import AppKit
import AVFoundation
import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import Observation

/// What a tester's Mac does when it listens, kept in memory until they export it themselves.
@MainActor
@Observable
final class Diagnosis {
    /// One time the user held the keys: how long each part took, in seconds, and how it ended. What
    /// was said isn't in it.
    struct Press: Codable {
        var at: Date
        var barShown: Double?
        var heldFor: Double?
        var firstWord: Double?
        var ended: Double?
        var words = 0
        var failure: String?
        var microphone = ""
        var peak: Float = 0
        var events: [Microphone.Event] = []
    }

    /// A request as it was heard, with what was done for it and what the user was told.
    struct Request: Codable {
        var at = Date()
        var heard: String
        var steps: [String]
        var told: String
    }

    /// One check: what was to be said, what was heard and how the microphone behaved.
    struct Check: Codable, Identifiable {
        var id = UUID()
        var microphone: String
        var kind: String
        var filtersNoise: Bool
        var asked: String
        var heard = ""
        /// How alike what was heard and what was asked are, from 0 to 1.
        var likeness: Double?
        var failure: String?
        var firstWord: Double?
        var peak: Float = 0
        var events: [Microphone.Event] = []
        var recording: String?
    }

    private struct Report: Codable {
        var version: String
        var system: String
        var mac: String
        var shortcut: String
        var picked: String
        var microphones: [String]
        var presses: [Press]
        /// Only with the words, when the tester wants them in.
        var requests: [Request]?
        var checks: [Check]
        var notes: String
    }

    /// Whether this version has the checks.
    static var isOffered: Bool {
        ReleaseVersion(HarnessVersion.string)?.isPrerelease == true || HarnessVariant(bundleIdentifier: Bundle.main.bundleIdentifier ?? "") != .release
    }

    private(set) var presses: [Press] = []
    private(set) var checks: [Check] = []
    /// The check that runs, with how loud it is.
    private(set) var running: Check?
    private(set) var level: Float = 0
    var notes = ""
    @ObservationIgnored private var sounds: [UUID: URL] = [:]

    private static let kept = 60

    /// Keeps a request in memory until the app ends, for a report that is to have the words.
    func add(_ request: Request) {
        guard Self.isOffered else { return }
        requests = (requests + [request]).suffix(Self.keptRequests)
    }

    private(set) var requests: [Request] = []
    private static let keptRequests = 100

    func add(_ press: Press) {
        guard Self.isOffered else { return }
        presses = (presses + [press]).suffix(Self.kept)
    }

    /// Listens to `device` for a few seconds while the tester says `asked`.
    func check(_ device: MicrophoneDevice, saying asked: String, filtersNoise: Bool) async {
        guard running == nil, let speech = SpeechInput.make() else { return }
        var check = Check(microphone: device.name, kind: device.kind, filtersNoise: filtersNoise, asked: asked)
        running = check
        let begun = ContinuousClock.now
        speech.start(from: .microphone(device.id, filtersNoise: filtersNoise, isKept: true)) { [weak self] words in
            check.firstWord = check.firstWord ?? (ContinuousClock.now - begun) / .seconds(1)
            check.heard = words
            self?.running?.heard = words
        }
        while (ContinuousClock.now - begun) < .seconds(6) {
            try? await Task.sleep(for: .milliseconds(60))
            level = speech.state?.level ?? 0
        }
        do { check.heard = try await speech.finish() } catch { check.failure = error.localizedDescription }
        check.likeness = (NearLabel.likeness(check.heard, asked) * 100).rounded() / 100
        if let state = speech.state { (check.peak, check.events) = (state.peak, state.events) }
        if let sound = speech.recording {
            check.recording = "\(checks.count + 1).caf"
            sounds[check.id] = sound
        }
        checks.append(check)
        (running, level) = (nil, 0)
    }

    /// Forgets everything, the recordings included.
    func clear() {
        sounds.values.forEach { try? FileManager.default.removeItem(at: $0) }
        (presses, requests, checks, sounds, notes) = ([], [], [], [:], "")
    }

    /// Asks where to save the report and saves it, with the words and recordings of the checks only
    /// when the tester wants them in it.
    func export(settings: HelperSettings, withRecordings: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Otto checks \(Date().formatted(.iso8601.year().month().day())).zip"
        guard panel.runModal() == .OK, let place = panel.url else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Otto checks \(UUID().uuidString.prefix(6))", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(report(settings: settings, withRecordings: withRecordings)).write(to: folder.appendingPathComponent("report.json"))
            if withRecordings {
                for check in checks {
                    guard let name = check.recording, let sound = sounds[check.id] else { continue }
                    try FileManager.default.copyItem(at: sound, to: folder.appendingPathComponent(name))
                }
            }
            try? FileManager.default.removeItem(at: place)
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            zip.arguments = ["-c", "-k", folder.path, place.path]
            try zip.run()
            zip.waitUntilExit()
            NSWorkspace.shared.activateFileViewerSelecting([place])
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func report(settings: HelperSettings, withRecordings: Bool) -> Report {
        var checks = checks
        if !withRecordings { for index in checks.indices { (checks[index].heard, checks[index].recording) = (checks[index].heard.isEmpty ? "" : "(left out)", nil) } }
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return Report(
            version: HarnessVersion.string, system: ProcessInfo.processInfo.operatingSystemVersionString, mac: String(decoding: model.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self),
            shortcut: settings.talkShortcut.display, picked: MicrophoneDevice.wanted(settings.talkMicrophone)?.name ?? "none",
            microphones: MicrophoneDevice.all.map { "\($0.name), \($0.kind)" }, presses: presses, requests: withRecordings ? requests : nil, checks: checks, notes: notes
        )
    }
}
